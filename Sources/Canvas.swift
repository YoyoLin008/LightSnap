import Cocoa
import ScreenCaptureKit

final class KeyPanel:NSPanel {
    var keyEnabled=true
    override var canBecomeKey:Bool {keyEnabled}
    override var canBecomeMain:Bool {false}
    override func cancelOperation(_ sender:Any?) {
        if hub.inCapture {hub.cancel()}
    }
    override func constrainFrameRect(_ frameRect:NSRect,to screen:NSScreen?) -> NSRect {
        // Borderless overlays cover the menu bar and Dock, even on a secondary screen.
        frameRect
    }
}
func makePanel(_ rect:CGRect, _ clickThrough:Bool=false)->KeyPanel {
    let p=KeyPanel(contentRect:rect,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
    p.animationBehavior = .none
    p.isReleasedWhenClosed=false
    p.hidesOnDeactivate=false;p.becomesKeyOnlyIfNeeded=false
    p.isOpaque=false
    p.backgroundColor = .clear
    p.hasShadow=false
    p.level = .screenSaver
    p.collectionBehavior=[.canJoinAllSpaces,.fullScreenAuxiliary,.stationary,.ignoresCycle]
    p.acceptsMouseMovedEvents=true
    p.ignoresMouseEvents=clickThrough
    p.setFrame(rect,display:false,animate:false)
    return p
}

private extension DesktopTargets.Kind {
    var clickHint: String {
        let target: String
        switch self {
        case .menu: target = "menu bar"
        case .dock: target = "Dock"
        case .window: target = "window"
        case .screen: target = "full screen"
        }
        return tr("单击选取" + rawValue, "Click for \(target)")
    }
}

final class Canvas:NSView,NSTextFieldDelegate {
    var image:CGImage!
    var screen:NSScreen!
    var display:SCDisplay?
    var candidates=[(CGRect,SCWindow)]()
    var group=[SCWindow]()
    var surface:CGRect = .zero
    var selection:CGRect = .zero {
        didSet { if selection != oldValue { discardWindow() } }
    }
    var windowTask: Task<Void, Never>?
    var isolated: CGImage?
    var pendingOutput: String?
    var editing=false
    var active=true
    private var hoverArea:NSTrackingArea?
    private var hintLine: OverlayLine?
    var pointer=CGPoint.zero, start=CGPoint.zero, initial=CGRect.zero
    var action="", edge=0, index:Int?
    var marks=[Mark](), undo=[[Mark]](), redo=[[Mark]]()
    var tool=Tool.move, tone=0
    var width:CGFloat=3
    var bar=Bar(), colors=Bar(), field:NSTextField?
    private var stepEditing:(index:Int, isNew:Bool)?
    private var stepDismissal:Int?
    var optionTime:TimeInterval=0
    var fit=CGRect.zero
    var zoomed:Bool {editing && surface.height>fit.height+1}
    func scaleEditor(_ factor:CGFloat) {
        commit()
        if !marks.isEmpty {
            image=output()
            undo=[];redo=[];marks=[]
        }
        let z=limit(factor,1,max(1,CGFloat(image.width)/fit.width))
        let frame=CGRect(x:fit.midX-fit.width*z/2,y:fit.midY-fit.height*z/2,width:fit.width*z,height:fit.height*z)
        surface=frame
        selection=frame
        refresh()
    }
    func pan(_ dx:CGFloat,_ dy:CGFloat) {
        let x=surface.width>safe.width ? limit(surface.minX+dx,safe.maxX-surface.width-8,safe.minX+8) : surface.minX
        let y=limit(surface.minY+dy,safe.maxY-surface.height-10,safe.minY+110)
        let ox=x-surface.minX,oy=y-surface.minY
        surface.origin=CGPoint(x:x,y:y);selection=surface
        for i in marks.indices {marks[i].move(ox,oy)}
        for i in undo.indices {for j in undo[i].indices {undo[i][j].move(ox,oy)}}
        for i in redo.indices {for j in redo[i].indices {redo[i][j].move(ox,oy)}}
        needsDisplay=true
    }
    var scale:CGFloat {CGFloat(image.width)/surface.width}
    override var acceptsFirstResponder:Bool {true}
    override func acceptsFirstMouse(for event:NSEvent?)->Bool {true}
    var desktop = DesktopTargets()
    private var dockTask: Task<Void, Never>?
    private var earlyInput: [(event: NSEvent, point: CGPoint)] = []
    var hasPendingPress: Bool { earlyInput.contains { $0.event.type == .leftMouseDown } }

    // Dock isolation can take longer than both display snapshots. Normal
    // region selection and the loupe do not need its alpha mask.
    func beginSelecting(windows: [SCWindow]) {
        needsDisplay = true
        if let display, !DesktopTargets.dockWindows(windows, on: display).isEmpty {
            dockTask = Task { @MainActor [weak self] in
                let docks = await DesktopTargets.dockRects(windows, displays: [display])
                guard !Task.isCancelled, let self else { return }
                self.dockTask = nil
                self.desktop.dock = docks[display.displayID]
                if self.active && self.selection.isEmpty && self.desktop.dock?.contains(self.pointer) == true {
                    self.needsDisplay = true
                }
                self.resumeInput()
            }
        }
        resumeInput()
    }

    func stopSelecting() {
        dockTask?.cancel()
        dockTask = nil
        earlyInput.removeAll()
    }

    // Keep only input directed to this overlay. Coalesce a fast drag so
    // its original press and latest endpoint survive the first frame.
    private func waitForFrame(_ event: NSEvent) -> Bool {
        let key = event.type == .keyDown
        let enter = key && (event.keyCode == 36 || event.keyCode == 76)
        let point = key ? pointer : location(event)
        if image != nil && earlyInput.isEmpty {
            guard dockTask != nil, selection.isEmpty, event.type == .leftMouseDown || enter else { return false }
            let visible = screen.visibleFrame.offsetBy(dx: -screen.frame.minX, dy: -screen.frame.minY)
            guard DesktopTargets.nearDock(point, bounds: bounds, visible: visible) else { return false }
        }
        if key && (event.isARepeat || earlyInput.count >= 16) { return true }
        if event.type == .leftMouseDragged, earlyInput.last?.event.type == .leftMouseDragged {
            earlyInput.removeLast()
        }
        earlyInput.append((event, point))
        return true
    }

    private func resumeInput() {
        let events = earlyInput
        earlyInput.removeAll()
        for (event, point) in events {
            guard window?.isVisible == true else { break }
            if event.type == .keyDown { pointer = point }
            switch event.type {
            case .leftMouseDown: mouseDown(with: event)
            case .leftMouseDragged: mouseDragged(with: event)
            case .leftMouseUp: mouseUp(with: event)
            case .keyDown: keyDown(with: event)
            default: break
            }
        }
    }

    private var clickTarget: DesktopTargets.Target?
    private var clickWindow: SCWindow?
    private var probePoint: CGPoint {
        CGPoint(x: limit(pointer.x, 0, bounds.maxX.nextDown), y: limit(pointer.y, 0, bounds.maxY.nextDown))
    }
    private var frontWindow: (CGRect, SCWindow)? { candidates.first { $0.0.contains(probePoint) } }
    var automatic: DesktopTargets.Target {
        desktop.target(at: probePoint, window: frontWindow?.0, bounds: bounds)
    }
    var hit: (CGRect, SCWindow)? { automatic.kind == .window ? frontWindow : nil }
    var safe:CGRect {
        let f=screen.visibleFrame
        return f.offsetBy(dx:-screen.frame.minX,dy:-screen.frame.minY).insetBy(dx:6,dy:6)
    }
    var handles:[CGPoint] {
        let r=selection
        return [CGPoint(x:r.minX,y:r.minY),CGPoint(x:r.midX,y:r.minY),CGPoint(x:r.maxX,y:r.minY),
                CGPoint(x:r.minX,y:r.midY),CGPoint(x:r.maxX,y:r.midY),
                CGPoint(x:r.minX,y:r.maxY),CGPoint(x:r.midX,y:r.maxY),CGPoint(x:r.maxX,y:r.maxY)]
    }
    func grip(_ p:CGPoint)->Int? {
        guard !selection.isEmpty else {return nil}
        return handles.firstIndex{hypot($0.x-p.x,$0.y-p.y)<7}
    }
    func location(_ event:NSEvent)->CGPoint {
        let p=convert(event.locationInWindow,from:nil)
        return CGPoint(x:limit(p.x,0,bounds.width).rounded(),y:limit(p.y,0,bounds.height).rounded())
    }
    func region(_ r:CGRect)->CGRect {
        CGRect(x:((r.minX-surface.minX)*scale).rounded(),y:((surface.maxY-r.maxY)*scale).rounded(),
               width:(r.width*scale).rounded(),height:(r.height*scale).rounded())
    }
    var pixel:CGPoint {
        CGPoint(x:limit(floor((pointer.x-surface.minX)*scale),0,CGFloat(image.width-1)),
                y:limit(floor((surface.maxY-pointer.y)*scale),0,CGFloat(image.height-1)))
    }
    func sample()->(NSColor,String,String,String) {
        let ctx=bitmap(1,1)
        ctx.draw(image.cropping(to:CGRect(origin:pixel,size:CGSize(width:1,height:1)))!,in:CGRect(x:0,y:0,width:1,height:1))
        let p=ctx.data!.assumingMemoryBound(to:UInt8.self)
        let c=NSColor(srgbRed:CGFloat(p[0])/255,green:CGFloat(p[1])/255,blue:CGFloat(p[2])/255,alpha:1)
        let name: String
        if c.saturationComponent < 0.09 {
            name = c.brightnessComponent < 0.12 ? tr("黑","Black")
                : c.brightnessComponent > 0.92 ? tr("白","White") : tr("灰","Gray")
        } else {
            let names = AppLanguage.isEnglish
                ? ["Red","Orange","Yellow","Lime","Green","Mint","Cyan","Azure","Blue","Violet","Magenta","Rose","Red"]
                : ["红","橙","黄","黄绿","绿","青绿","青","天蓝","蓝","紫","品红","玫红","红"]
            name = names[Int((c.hueComponent*12).rounded())]
        }
        return (c,String(format:"#%02X%02X%02X",Int(p[0]),Int(p[1]),Int(p[2])),"\(p[0]), \(p[1]), \(p[2])",name)
    }
    func loupe(){
        let w:CGFloat=166,h:CGFloat=158
        let x=limit(pointer.x+w+22>bounds.maxX ? pointer.x-w-18 : pointer.x+18,5,bounds.width-w-5)
        let y=limit(pointer.y<h+22 ? pointer.y+22 : pointer.y-h-19,6,bounds.height-h-6)
        let card=CGRect(x:x,y:y,width:w,height:h)
        roundBox(card,12,coal)
        let (c,hex,rgb,name)=sample()
        let ctx=NSGraphicsContext.current!.cgContext
        ctx.saveGState()
        let area=CGRect(x:x+8,y:y+60,width:150,height:90)
        ctx.clip(to:area)
        ctx.interpolationQuality = .none
        let q=CGRect(x:pixel.x-7,y:pixel.y-4,width:15,height:9)
        let slice=q.intersection(image.box)
        if let cut=image.cropping(to:slice) {
            ctx.draw(cut,in:CGRect(x:area.minX+(slice.minX-q.minX)*10,y:area.minY+(q.maxY-slice.maxY)*10,width:slice.width*10,height:slice.height*10))
        }
        ctx.setStrokeColor(NSColor.black.withAlphaComponent(0.2).cgColor)
        ctx.setLineWidth(0.5)
        for i in 0..<15 {ctx.stroke(CGRect(x:x+8+CGFloat(i)*10,y:y+60,width:10,height:90))}
        for i in 0..<9 {ctx.stroke(CGRect(x:x+8,y:y+60+CGFloat(i)*10,width:150,height:10))}
        let dot=CGRect(x:x+78,y:y+100,width:10,height:10)
        ctx.setStrokeColor(NSColor.black.cgColor); ctx.setLineWidth(3); ctx.stroke(dot)
        ctx.setStrokeColor(NSColor.white.cgColor); ctx.setLineWidth(1.5); ctx.stroke(dot)
        ctx.restoreGState()
        roundBox(CGRect(x:x+10,y:y+32,width:18,height:18),4,c)
        label("H  "+hex,x+35,y+33,12,.white,true)
        let nameLine = OverlayLine(name, size: 11, color: aqua)
        nameLine.draw(area.maxX - nameLine.width, y + 33)
        label("R  "+rgb,x+11,y+10,12,.white,true)
    }
    override func draw(_ dirtyRect:NSRect) {
        guard image != nil else { return }
        let ctx=NSGraphicsContext.current!.cgContext
        if editing {NSColor(white:0.105,alpha:1).setFill(); bounds.fill()}
        ctx.saveGState()
        if !editing {ctx.interpolationQuality = .none}
        drawImage(image,surface)
        ctx.restoreGState()
        let hover = automatic
        let r = selection.isEmpty ? (active ? hover.rect : .zero) : selection
        let shade=NSBezierPath(rect:bounds)
        shade.appendRect(r)
        shade.windingRule = .evenOdd
        NSColor.black.withAlphaComponent(0.43).setFill()
        shade.fill()
        if !r.isEmpty {
            ctx.saveGState()
            ctx.clip(to:r)
            if let isolated {
                NSColor(white:0.82,alpha:1).setFill()
                r.fill()
                ctx.draw(isolated,in:r)
            }
            for (i,var mark) in marks.enumerated() {
                if stepEditing?.index == i {mark.stepLabel=nil}
                mark.paint(isolated ?? image,isolated == nil ? surface : r)
            }
            ctx.restoreGState()
            ctx.setStrokeColor(aqua.cgColor)
            // Inset the outline at the screen edges so all four sides remain visible.
            let border: CGFloat = r == bounds ? 2 : 1.5
            ctx.setLineWidth(border)
            ctx.stroke(r.insetBy(dx: -border / 2, dy: -border / 2)
                .intersection(bounds.insetBy(dx: border / 2, dy: border / 2)))
            if !selection.isEmpty && !editing {
                for p in handles {
                    roundBox(CGRect(x:p.x-4,y:p.y-4,width:8,height:8),3,aqua)
                    roundBox(CGRect(x:p.x-2.5,y:p.y-2.5,width:5,height:5),2,.white)
                }
            }
            let s=region(r)
            let txt="\(Int(s.width)) × \(Int(s.height))"
            let x=limit(r.minX,6,bounds.width-140)
            let y = r.maxY+30 <= bounds.height ? r.maxY+6 : (r.height <= 96 ? r.minY-30 : min(r.maxY-29, safe.maxY-25))
            if !editing {
                roundBox(CGRect(x:x,y:y,width:CGFloat(txt.count*8+15),height:23),6,coal)
                label(txt,x+8,y+4,12,.white,true)
            }
        }
        for pair in candidates where group.contains(where:{$0.windowID==pair.1.windowID}) {
            ctx.setStrokeColor(NSColor.systemYellow.cgColor); ctx.stroke(pair.0.insetBy(dx:3,dy:3),width:4)
        }
        if active && (selection.isEmpty || action=="new" || action=="resize") {
            loupe()
            let hint = action.isEmpty ? hover.kind.clickHint : tr("松开确认","Release to select")
            let help = group.isEmpty
                ? tr("拖动框选   ·   \(hint)   ·   ⇧ 多选   ·   D 上次区域   ·   Esc 退出",
                     "Drag to select   ·   \(hint)   ·   ⇧ Multi-select   ·   D Last area   ·   Esc Cancel")
                : tr("已选 \(group.count) 个窗口   ·   ⇧ 继续选择   ·   回车合成",
                     "Selected windows: \(group.count)   ·   ⇧ Select more   ·   Return to combine")
            let y=pointer.y<max(100, safe.minY+76) ? safe.maxY-48 : safe.minY+23
            if hintLine?.text != help { hintLine = OverlayLine(help) }
            if let line = hintLine {
                let x = (bounds.midX - line.width / 2).rounded()
                roundBox(CGRect(x:x-16,y:y,width:line.width+32,height:33),16,coal)
                line.draw(x, y+9)
            }
        }
    }
    func refresh(){
        needsDisplay=true
        bar.removeFromSuperview()
        colors.removeFromSuperview()
        guard !selection.isEmpty,action.isEmpty else {return}
        bar=Bar()
        for t in Tool.allCases {
            let (icon,name,_)=t.info
            let key=t.key
            bar.add(Button("",icon,name+"  "+key){[weak self] in self?.choose(t)},30,tool==t)
        }
        bar.split()
        bar.add(Button("","arrow.uturn.backward",tr("撤销  ⌘Z","Undo  ⌘Z")){[weak self] in self?.history(false)}).isEnabled = !undo.isEmpty
        if !editing {
            bar.add(Button(tr(" 长截图"," Scroll"),"scroll",tr("长截图  S","Scrolling Capture  S")){[weak self] in self?.finish("scroll")},77).contentTintColor=aqua
            bar.add(Button("","video",tr("录制选区","Record Selection")){[weak self] in self?.finish("movie")})
        }
        bar.add(Button("","text.viewfinder",tr("识别 / 翻译  O","Recognize & Translate Text  O")){[weak self] in self?.finish("ocr")})
        bar.add(Button("","pin",tr("贴图  P","Pin  P")){[weak self] in self?.finish("pin")})
        bar.add(Button("","square.and.arrow.down",tr("保存  空格  /  另存为  ⌘S","Save  Space  /  Save As  ⌘S")){[weak self] in self?.finish("save")})
        bar.split()
        bar.add(Button("","xmark",tr("取消  Esc","Cancel  Esc")){hub.cancel()})
        bar.add(Button(tr("复制","Copy"),"checkmark",tr("复制  ↩","Copy  ↩")){[weak self] in self?.finish("copy")},78,true)
        if editing {
            bar.add(Button("",zoomed ? "minus.magnifyingglass" : "plus.magnifyingglass",tr("切换原始比例 / 适应屏幕（会合并标注）","Toggle Actual Size / Fit to Screen (flattens annotations)")){[weak self] in
                guard let self else {return}
                self.scaleEditor(self.zoomed ? 1 : CGFloat(self.image.width)/self.fit.width)
            })
        }
        let x=limit(editing ? safe.midX-bar.frame.width/2 : selection.maxX-bar.frame.width,safe.minX,safe.maxX-bar.frame.width)
        let space:CGFloat=tool == .move ? 53 : 101
        let below=selection.minY>safe.minY+space
        let above=selection.maxY+space<safe.maxY
        let y=editing ? safe.minY+53 : below ? selection.minY-53 : above ? selection.maxY+11 : safe.minY+space-48
        bar.setFrameOrigin(CGPoint(x:x,y:y))
        addSubview(bar)
        if tool != .move {
            colors=Bar()
            for i in palette.indices {
                let b=colors.add(Button("","circle.fill",tr("颜色","Color")){[weak self] in self?.tone=i;self?.refresh()},25)
                b.contentTintColor=palette[i]
                if i==tone {b.layer?.borderWidth=1;b.layer?.borderColor=NSColor.white.cgColor}
            }
            colors.split()
            for n:CGFloat in [2,4,7,11] {
                let b=colors.add(Button("","circle.fill",tr("线宽 \(Int(n))","Line Width \(Int(n))")){[weak self] in self?.width=n;self?.refresh()},27,n==width)
                b.image=b.image?.withSymbolConfiguration(.init(pointSize:4+n,weight:.regular))
            }
            colors.setFrameOrigin(CGPoint(x:x+4,y:y+(!editing && above && !below ? 47 : -47)))
            addSubview(colors)
        }
        window?.makeFirstResponder(self)
    }
    func choose(_ t:Tool){commit(); tool = t==tool ? .move : t; refresh()}
    func snapshot(){undo.append(marks); if undo.count>80 {undo.removeFirst()}; redo=[]}
    func history(_ forward:Bool){
        commit()
        if forward,let m=redo.popLast() {undo.append(marks);marks=m}
        if !forward,let m=undo.popLast() {redo.append(marks);marks=m}
        refresh()
    }
    private func editStep(_ i:Int, isNew:Bool) {
        let mark=marks[i]
        let value=mark.stepLabel?.text ?? ""
        let f=NSTextField(frame:mark.labelFrame(value,in:selection.intersection(bounds),editing:true))
        f.stringValue=value
        f.font=mark.captionFont
        f.bezelStyle = .roundedBezel
        f.usesSingleLineMode=true
        f.placeholderString=tr("添加说明（可选）","Optional caption")
        f.setAccessibilityLabel(tr("序号 \(mark.text) 的说明","Caption for step \(mark.text)"))
        f.target=self; f.action=#selector(entered); f.delegate=self
        stepEditing=(i,isNew)
        field=f
        addSubview(f)
        window?.makeFirstResponder(f)
        needsDisplay=true
    }
    func controlTextDidChange(_ obj:Notification) {
        guard let edit=stepEditing, let f=field, obj.object as? NSTextField === f else {return}
        f.frame=marks[edit.index].labelFrame(f.stringValue,in:selection.intersection(bounds),editing:true)
    }
    func commit(){
        guard let f=field else {return}
        let value=(f.currentEditor() as? NSTextView)?.string ?? f.stringValue
        field=nil
        if let edit=stepEditing {
            stepEditing=nil
            let i=edit.index
            let caption=value.trimmingCharacters(in:.whitespacesAndNewlines)
            if caption != (marks[i].stepLabel?.text ?? "") {
                // New badges already took their snapshot before placement.
                if !edit.isNew {snapshot()}
                marks[i].setCaption(caption,in:selection)
            }
            needsDisplay=true
        } else if !value.isEmpty {
            snapshot()
            marks.append(Mark(tool:.text,a:f.frame.origin,b:f.frame.origin,color:palette[tone],width:width,text:value))
        }
        f.delegate=nil; f.target=nil
        f.removeFromSuperview()
    }
    @objc func entered(){commit();refresh()}
    func controlTextDidEndEditing(_ obj:Notification){
        guard let f=field, obj.object as? NSTextField === f else {return}
        // AppKit can end editing before NSView.mouseDown receives the same click.
        if stepEditing != nil, let event=NSApp.currentEvent, event.type == .leftMouseDown {
            stepDismissal=event.eventNumber
        }
        entered()
    }
    override func updateTrackingAreas(){
        super.updateTrackingAreas()
        if let area=hoverArea {removeTrackingArea(area)}
        let area=NSTrackingArea(rect:.zero,options:[.inVisibleRect,.activeAlways,.mouseEnteredAndExited,.mouseMoved],
                                owner:self,userInfo:nil)
        hoverArea=area
        addTrackingArea(area)
    }
    override func mouseEntered(with event:NSEvent){
        if !editing {hub.followPointer()}
    }
    override func mouseMoved(with event:NSEvent){
        if !editing && selection.isEmpty {
            hub.followPointer()
            guard active else {return}
            if !group.isEmpty {
                pointer=convert(event.locationInWindow,from:nil)
                needsDisplay=true
            }
        } else {
            pointer=convert(event.locationInWindow,from:nil)
        }
        if bar.frame.contains(pointer) && bar.superview != nil || colors.frame.contains(pointer) && colors.superview != nil {NSCursor.arrow.set()}
        else if grip(pointer) != nil || (tool == .move && selection.contains(pointer)) {NSCursor.openHand.set()}
        else {NSCursor.crosshair.set()}
    }
    override func mouseDown(with event:NSEvent){
        guard active || hub.focus(self,clicked:true) else {return}
        if waitForFrame(event) { return }
        let dismissStep=stepEditing != nil || stepDismissal == event.eventNumber
        stepDismissal=nil
        if dismissStep {commit();refresh();return}
        commit()
        window?.makeFirstResponder(self)
        start=location(event); pointer=convert(event.locationInWindow,from:nil); initial=selection
        clickTarget = automatic
        clickWindow = hit?.1
        if event.modifierFlags.contains(.shift), selection.isEmpty,let w=hit?.1 {
            if group.contains(where:{$0.windowID==w.windowID}) {group.removeAll{$0.windowID==w.windowID}} else {group.append(w)}
            needsDisplay=true;return
        }
        if let i=grip(start),!editing {edge=i;action="resize"}
        else if selection.contains(start) {
            if event.clickCount==2 && tool == .move {finish("copy");return}
            if tool == .move {
                index=marks.lastIndex{$0.area.insetBy(dx:-5,dy:-5).contains(start)}
                if index != nil {snapshot();action="markMove"}
                else if zoomed {action="pan"} else if !editing {action="move"}
            } else if tool == .step, let i=marks.lastIndex(where:{$0.tool == .step && $0.area.contains(start)}) {
                editStep(i,isNew:false)
                return
            } else if tool == .text {
                let f=NSTextField(frame:CGRect(x:start.x,y:start.y,width:max(70,min(390,bounds.maxX-start.x)),height:24+width*3))
                f.font = .systemFont(ofSize:12+width*3,weight:.semibold)
                f.textColor=palette[tone]
                f.placeholderString=tr("输入文字，回车确认","Type, then press Return")
                f.target=self;f.action=#selector(entered);f.delegate=self
                field=f;addSubview(f);window?.makeFirstResponder(f);return
            } else {
                snapshot()
                let n=marks.filter{$0.tool == .step}.count+1
                marks.append(Mark(tool:tool,a:start,b:start,color:palette[tone],width:width,text:"\(n)"))
                if tool == .step {marks[marks.count-1].keepBadgeInside(selection)}
                action="paint"
            }
        } else if !editing {
            action="new"; selection = .zero;marks=[];undo=[];redo=[];group=[];tool = .move
        }
        if !action.isEmpty {refresh()}
    }
    override func mouseDragged(with event:NSEvent){
        if waitForFrame(event) { return }
        let p=location(event)
        switch action {
        case "new":selection=box(start,p)
        case "resize":
            var x=initial.minX,y=initial.minY,X=initial.maxX,Y=initial.maxY
            if [0,3,5].contains(edge){x=p.x}
            if [2,4,7].contains(edge){X=p.x}
            if edge<3 {y=p.y}
            if edge>4 {Y=p.y}
            selection=box(CGPoint(x:x,y:y),CGPoint(x:X,y:Y))
        case "move":
            let x=limit(initial.minX+p.x-start.x,0,bounds.width-initial.width)
            let y=limit(initial.minY+p.y-start.y,0,bounds.height-initial.height)
            for i in marks.indices {marks[i].move(x-selection.minX,y-selection.minY)}
            selection.origin=CGPoint(x:x,y:y)
        case "pan":pan(p.x-pointer.x,p.y-pointer.y)
        case "markMove":
            if let i=index {marks[i].move(p.x-pointer.x,p.y-pointer.y)}
        case "paint":
            let i=marks.count-1
            marks[i].b=p
            if [.brush,.marker].contains(tool){marks[i].points.append(p)}
        default:break
        }
        pointer=p; needsDisplay=true
    }
    override func mouseUp(with event:NSEvent){
        if waitForFrame(event) { return }
        guard !action.isEmpty else {return}
        if action=="new", selection.width<4, selection.height<4, let target=clickTarget {
            selectAutomatic(target, clickWindow)
        }
        clickTarget=nil;clickWindow=nil
        if selection.width<2 || selection.height<2 {selection = .zero}
        let placedStep=action=="paint" && tool == .step
        action="";index=nil
        refresh()
        if placedStep {editStep(marks.count-1,isNew:true)}
    }
    override func rightMouseDown(with event:NSEvent){
        if !active {hub.cancel();return}
        if !editing && !selection.isEmpty {commit();selection = .zero;marks=[];undo=[];redo=[];tool = .move;refresh()}
        else {hub.cancel()}
    }
    override func scrollWheel(with event:NSEvent){
        if zoomed && !event.modifierFlags.contains(.option) {
            if stepEditing != nil {commit();refresh()}
            pan(event.scrollingDeltaX,event.scrollingDeltaY);return
        }
        if let i=marks.lastIndex(where:{$0.area.insetBy(dx:-6,dy:-6).contains(location(event))}) {
            marks[i].opacity=limit(marks[i].opacity+event.scrollingDeltaY*0.02,0.12,1)
        } else {width=limit(width+(event.scrollingDeltaY>0 ? 1 : -1),1,18)}
        needsDisplay=true
    }
    override func flagsChanged(with event:NSEvent) {
        if event.keyCode==58 && event.modifierFlags.contains(.option) && !selection.isEmpty {
            if event.timestamp-optionTime<0.38 {finish("open")}
            optionTime=event.timestamp
        }
    }
    override func keyDown(with e:NSEvent){
        if e.keyCode==53 {hub.cancel();return}
        if waitForFrame(e) { return }
        if !action.isEmpty {return}
        let key=e.charactersIgnoringModifiers?.uppercased() ?? ""
        if editing && e.modifierFlags.contains(.command) && ["+","=","-","0"].contains(key) {
            scaleEditor(key=="0" ? 1 : surface.width/fit.width*(key=="-" ? 0.67 : 1.5));return
        }
        if !group.isEmpty && e.keyCode==36 {hub.combine(group,screen);return}
        if selection.isEmpty {
            if ["H","R","G","Z"].contains(key) {
                let (_,raw,rgb,_)=sample()
                let hex=prefs.bool(forKey:"noHash") ? String(raw.dropFirst()) : raw
                let css=formattedColor(prefs.string(forKey:"colorTemplate") ?? "", hex:hex, rgb:rgb)
                copyText(key=="R" ? rgb : key=="Z" ? css : hex)
                hub.cancel();return
            }
            if key=="D",let s=prefs.string(forKey:"lastRect") { selection=NSRectFromString(s).intersection(bounds);if selection.isNull {selection = .zero};refresh();return }
            if key=="A" {selection=bounds;refresh();return}
            if let n=Int(key), (1...4).contains(n) {
                let aspect:[CGFloat]=[1,4/3,16/9,9/16]
                let w=min(bounds.width*0.55,bounds.height*0.65*aspect[n-1])
                let h=w/aspect[n-1]
                selection=CGRect(x:limit(pointer.x-w/2,0,bounds.width-w),y:limit(pointer.y-h/2,0,bounds.height-h),width:w,height:h).integral
                refresh();return
            }
            if e.keyCode==36 || e.keyCode==76 {selectAutomatic(automatic, hit?.1);refresh()}
            return
        }
        if e.modifierFlags.contains(.command) {
            if key=="Z" {history(e.modifierFlags.contains(.shift))}
            if key=="S" {finish("as")}
            if key=="C" {finish("copy")}
            return
        }
        switch e.keyCode {
        case 36,76:finish("copy")
        case 49:finish("save")
        case 51:history(false)
        case 123...126:
            if editing {return}
            let dx:CGFloat=e.keyCode==123 ? -1 : e.keyCode==124 ? 1 : 0
            let dy:CGFloat=e.keyCode==125 ? -1 : e.keyCode==126 ? 1 : 0
            if bounds.contains(selection.offsetBy(dx:dx,dy:dy)) {
                selection=selection.offsetBy(dx:dx,dy:dy)
                for i in marks.indices {marks[i].move(dx,dy)}
                refresh()
            }
        default:
            if key=="S" && !editing {finish("scroll")}
            else if key=="O" {finish("ocr")}
            else if key=="P" {finish("pin")}
            else if let t=Tool.allCases.first(where:{$0.key==key}) {choose(t)}
        }
    }
    func output()->CGImage {
        let sub=isolated ?? (editing ? image! : image.cropping(to:region(selection))!)
        // A rect capture can carry a monitor profile. Match the sRGB picker
        // and previous exports by converting only the selected pixels.
        if marks.isEmpty && (editing || isolated != nil || sub.colorSpace == srgb) {return sub}
        return raster(sub.width,sub.height) {ctx in
            ctx.draw(sub,in:sub.box)
            if marks.isEmpty { return }
            if isolated != nil {ctx.clip(to:sub.box,mask:sub)}
            ctx.scaleBy(x:scale,y:scale)
            ctx.translateBy(x:-selection.minX,y:-selection.minY)
            for m in marks {m.paint(isolated ?? image,isolated == nil ? surface : selection)}
        }
    }
    func finish(_ mode:String){
        commit()
        guard !selection.isEmpty else {return}
        if windowTask != nil && mode != "scroll" && mode != "movie" {
            pendingOutput=mode
            return
        }
        if !editing {prefs.set(NSStringFromRect(selection),forKey:"lastRect")}
        if mode=="scroll" || mode=="movie" {
            guard selection.height>=80 && selection.width>=60 else {NSSound.beep();return}
            if mode=="scroll" {
                hub.pendingMarks=marks
                hub.markRect=selection
                hub.markScale=scale
            }
            hub.live(self,mode)
        } else if mode == "pin" {
            // Preserve the actual selection in global AppKit points before
            // deliver() dismisses the capture panel. Never infer it from pixels.
            let rect = editing && !bounds.contains(selection) ? fit : selection
            let global = window?.convertToScreen(convert(rect, to:nil))
                ?? rect.offsetBy(dx:screen.frame.minX, dy:screen.frame.minY)
            hub.deliver(output(), mode, screen, pinRect:global)
        } else {hub.deliver(output(),mode,screen)}
    }
}

func formattedColor(_ pattern:String, hex:String, rgb:String) -> String {
    let template = pattern.isEmpty ? "rgb({rgb})" : pattern
    return template.replacingOccurrences(of:"{rgb}",with:rgb).replacingOccurrences(of:"{hex}",with:hex)
}
