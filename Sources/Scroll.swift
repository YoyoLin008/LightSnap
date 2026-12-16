import Cocoa
import ScreenCaptureKit
import CoreImage

func liveFilter(_ display:SCDisplay) async throws->SCContentFilter {
    let list=try await SCShareableContent.excludingDesktopWindows(false,onScreenWindowsOnly:false)
    let apps=list.applications.filter{$0.processID==getpid()}
    if apps.isEmpty {
        let own=list.windows.filter{$0.owningApplication?.processID==getpid()}
        return SCContentFilter(display:display,excludingWindows:own)
    }
    return SCContentFilter(display:display,excludingApplications:apps,exceptingWindows:[])
}
func configuration(_ display:SCDisplay,_ r:CGRect,_ ratio:CGFloat)->SCStreamConfiguration {
    let conf=SCStreamConfiguration()
    conf.sourceRect=CGRect(x:r.minX,y:CGFloat(display.height)-r.maxY,width:r.width,height:r.height)
    conf.width=Int((r.width*ratio).rounded())
    conf.height=Int((r.height*ratio).rounded())
    conf.showsCursor=false
    conf.colorSpaceName=CGColorSpace.sRGB
    conf.captureResolution = .best
    return conf
}

final class Preview:NSView {
    var image:CGImage?, height=0
    var status="请在选区内滚动"
    var rect=CGRect.zero, side=CGRect.zero
    override var acceptsFirstResponder:Bool {true}
    override func keyDown(with event:NSEvent) {
        switch event.keyCode {
        case 53:hub.cancel()
        case 36,76:hub.scroll?.finish("copy")
        case 49:hub.scroll?.finish("save")
        case 31:hub.scroll?.finish("ocr")
        case 14:hub.scroll?.finish("edit")
        case 1:hub.scroll?.toggle()
        default:break
        }
    }
    override func draw(_ dirtyRect:NSRect){
        let mask=NSBezierPath(rect:bounds)
        mask.appendRect(rect)
        mask.windingRule = .evenOdd
        NSColor.black.withAlphaComponent(0.37).setFill()
        mask.fill()
        let border=NSBezierPath(rect:rect.insetBy(dx:-1,dy:-1))
        border.lineWidth=2;aqua.setStroke();border.stroke()
        let x=side.minX,y=side.minY
        roundBox(side,12,coal)
        label("长截图",x+12,side.maxY-28,13)
        label("\(height) px",x+84,side.maxY-28,12,aqua,true)
        label(status,x+9,y+10,11,status.hasPrefix("请慢") ? .systemOrange : .white)
        guard let img=image else {return}
        let f=min((side.width-16)/CGFloat(img.width),(side.height-77)/CGFloat(img.height))
        let w=CGFloat(img.width)*f,h=CGFloat(img.height)*f
        drawImage(img,CGRect(x:side.midX-w/2,y:side.maxY-39-h,width:w,height:h))
    }
}

final class Scroll:NSObject,SCStreamOutput,SCStreamDelegate {
    let screen:NSScreen, display:SCDisplay, rect:CGRect, ratio:CGFloat
    let overlay:KeyPanel, tools:KeyPanel, preview:Preview, auto:Button
    var stream:SCStream?
    let queue=DispatchQueue(label:"LightSnap.scroll",qos:.userInitiated)
    let ci=CIContext(options:[.cacheIntermediates:false])
    var mosaic:Mosaic?
    var clock:Timer?, running=true, ticks=0
    var previousHeight=0
    init(_ canvas:Canvas) {
        screen=canvas.screen;display=canvas.display!;rect=canvas.selection;ratio=canvas.scale
        overlay=makePanel(screen.frame,true)
        preview=Preview(frame:canvas.bounds)
        preview.rect=rect
        let safe=canvas.safe,w:CGFloat=178,h=min(520,safe.height-95,max(245,rect.height))
        let right=safe.maxX-rect.maxX, left=rect.minX-safe.minX
        let x=right>=w+10 ? rect.maxX+10 : left>=w+10 ? rect.minX-w-10 : right>=left ? safe.maxX-w : safe.minX
        let y=limit(rect.maxY-h,safe.minY+48,safe.maxY-h)
        preview.side=CGRect(x:x,y:y,width:w,height:h)
        overlay.contentView=preview
        auto=Button(" 自动滚动","play.fill","自动滚动  S") {hub.scroll?.toggle()}
        let bar=Bar()
        bar.add(auto,95)
        bar.split()
        for (name,mode,key) in [("编辑","edit","E"),("识字","ocr","O"),("保存","save","空格"),("复制","copy","回车")] {
            bar.add(Button(name,"",name+"  "+key){hub.scroll?.finish(mode)},51,mode=="copy")
        }
        bar.add(Button("","xmark","取消  Esc"){hub.cancel()})
        let bx=limit(rect.midX-bar.frame.width/2,safe.minX,safe.maxX-bar.frame.width)
        let by=rect.minY>safe.minY+54 ? rect.minY-52 : rect.maxY+53<safe.maxY ? rect.maxY+10 : safe.minY
        tools=makePanel(CGRect(x:screen.frame.minX+bx,y:screen.frame.minY+by,width:bar.frame.width,height:42))
        tools.keyEnabled=false;tools.contentView=bar
        super.init()
        let first=canvas.image.cropping(to:canvas.region(rect))!
        mosaic=Mosaic(first)
        preview.image=mosaic!.render(320)
        preview.height=first.height
    }
    func begin(){
        overlay.makeKeyAndOrderFront(nil)
        overlay.makeFirstResponder(preview)
        tools.orderFrontRegardless()
        Task { @MainActor in
            do {
                let filter=try await liveFilter(display)
                guard running else {return}
                let c=configuration(display,rect,ratio)
                c.queueDepth=4
                c.minimumFrameInterval=CMTime(value:1,timescale:16)
                let s=SCStream(filter:filter,configuration:c,delegate:self)
                stream=s
                try s.addStreamOutput(self,type:.screen,sampleHandlerQueue:queue)
                try await s.startCapture()
                if !running {try? await s.stopCapture()}
            } catch {if running {hub.cancel();alert(error.localizedDescription)}}
        }
    }
    func stream(_ stream:SCStream,didStopWithError error:Error) {
        DispatchQueue.main.async {if self.running {self.preview.status="捕获中止，请先保存";self.preview.needsDisplay=true;self.stopAuto()}}
    }
    func stream(_ stream:SCStream,didOutputSampleBuffer sample:CMSampleBuffer,of type:SCStreamOutputType) {
        guard let buf=sample.imageBuffer,
              let info=(CMSampleBufferGetSampleAttachmentsArray(sample,createIfNecessary:false) as? [[SCStreamFrameInfo:Any]])?.first,
              info[.status] as? Int == SCFrameStatus.complete.rawValue else {return}
        let ciFrame=CIImage(cvPixelBuffer:buf)
        guard let frame=ci.createCGImage(ciFrame,from:ciFrame.extent,format:.RGBA8,colorSpace:srgb) else {return}
        if frame.height != mosaic?.last.h || frame.width != mosaic?.width {mosaic=Mosaic(frame)}
        guard let model=mosaic else {return}
        let old=model.height
        let message=model.add(frame)
        let height=model.height
        let small=old != height || height != previousHeight ? model.render(320) : nil
        previousHeight=height
        DispatchQueue.main.async { [weak self] in
            guard let self,self.running else {return}
            if let small {self.preview.image=small;self.ticks=0}
            self.preview.height=height
            if !message.isEmpty {self.preview.status=message}
            self.preview.needsDisplay=true
        }
    }
    func stopAuto(){
        clock?.invalidate();clock=nil;auto.title=" 自动滚动"
    }
    func toggle(){
        if clock != nil {stopAuto();return}
        guard CGPreflightPostEventAccess() else {
            _=CGRequestPostEventAccess()
            preview.status="自动滚动需辅助功能权限";preview.needsDisplay=true
            return
        }
        ticks=0
        auto.title=" 暂停"
        let interval: TimeInterval
        switch prefs.string(forKey: "scrollPace") {
        case "slow": interval = 0.46
        case "fast": interval = 0.20
        default: interval = 0.28
        }
        clock=Timer.scheduledTimer(withTimeInterval:interval,repeats:true){[weak self] _ in
            guard let self else{return}
            self.ticks+=1
            if self.ticks>7 {self.stopAuto();return}
            let event=CGEvent(scrollWheelEvent2Source:nil,units:.pixel,wheelCount:1,wheel1:-Int32(min(105,self.rect.height/5)),wheel2:0,wheel3:0)
            event?.location=CGPoint(x:self.screen.frame.minX+self.rect.midX,y:NSScreen.screens[0].frame.maxY-self.screen.frame.minY-self.rect.midY)
            event?.post(tap:.cghidEventTap)
        }
    }
    func close(){
        running=false
        stopAuto()
        stream?.stopCapture(completionHandler:{_ in})
        stream=nil
        tools.orderOut(nil);overlay.orderOut(nil)
    }
    func finish(_ mode:String){
        guard running else {return}
        close()
        var result=queue.sync{mosaic!.render()}
        if !hub.pendingMarks.isEmpty {
            let base=result, r=hub.markRect, s=hub.markScale
            let offset=queue.sync{-mosaic!.top}
            result=raster(base.width,base.height){c in
                c.draw(base,in:base.box)
                c.translateBy(x:0,y:CGFloat(base.height-offset)-r.height*s)
                c.scaleBy(x:s,y:s)
                c.translateBy(x:-r.minX,y:-r.minY)
                c.clip(to:r)
                let first=base.rows(offset,min(Int(r.height*s),base.height-offset))
                for m in hub.pendingMarks {m.paint(first,r)}
            }
            hub.pendingMarks=[]
        }
        hub.scroll=nil
        hub.deliver(result,mode,screen)
    }
}
