import Cocoa

let aqua=NSColor(srgbRed:0.10,green:0.80,blue:0.98,alpha:1)
let coal=NSColor(srgbRed:0.075,green:0.086,blue:0.115,alpha:0.96)
let palette:[NSColor] = [.systemRed,.systemOrange,.systemYellow,.systemGreen,aqua,.systemBlue,.systemPurple,.white,.black]
func roundBox(_ r:CGRect,_ radius:CGFloat,_ color:NSColor) {
    color.setFill()
    NSBezierPath(roundedRect:r,xRadius:radius,yRadius:radius).fill()
}
// Draw a consistent single line in the overlays' unflipped coordinates.
// The hover hint can be reused without re-running AppKit text layout for
// every mouse move or rebuilding its fallback fonts for mixed scripts.
struct OverlayLine {
    let text: String
    private let line: CTLine
    let width: CGFloat
    private let baseline: CGFloat

    init(_ text: String, size: CGFloat = 12, color: NSColor = .white, mono: Bool = false) {
        self.text = text
        let font = mono ? NSFont.monospacedSystemFont(ofSize: size, weight: .medium)
                        : NSFont.systemFont(ofSize: size, weight: .medium)
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font, NSAttributedString.Key(kCTForegroundColorAttributeName as String): color.cgColor
        ]
        line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes))
        width = ceil(CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil)))
        baseline = ceil(-font.descender)
    }

    func draw(_ x: CGFloat, _ y: CGFloat) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let matrix = ctx.textMatrix
        ctx.saveGState()
        ctx.textMatrix = .identity
        ctx.textPosition = CGPoint(x: x, y: y + baseline)
        CTLineDraw(line, ctx)
        ctx.restoreGState()
        ctx.textMatrix = matrix
    }
}

func label(_ text:String,_ x:CGFloat,_ y:CGFloat,_ size:CGFloat=12,_ color:NSColor = .white,_ mono:Bool=false) {
    OverlayLine(text, size: size, color: color, mono: mono).draw(x, y)
}
func box(_ p:CGPoint,_ q:CGPoint)->CGRect {
    CGRect(x:min(p.x,q.x),y:min(p.y,q.y),width:abs(p.x-q.x),height:abs(p.y-q.y))
}
func limit(_ x:CGFloat,_ a:CGFloat,_ b:CGFloat)->CGFloat { max(a,min(x,b)) }
func line(_ a:CGPoint,_ b:CGPoint,_ width:CGFloat,_ color:NSColor) {
    color.setStroke()
    let path=NSBezierPath()
    path.lineWidth=width
    path.lineCapStyle = .round
    path.move(to:a)
    path.line(to:b)
    path.stroke()
}
func drawImage(_ img:CGImage,_ rect:CGRect) {
    NSGraphicsContext.current?.cgContext.draw(img,in:rect)
}
// Center the check and localized title as one unit. NSButton's .imageLeft
// puts the symbol at the outer edge when a borderless button has extra room.
struct CopyButtonLayout {
    let icon: CGRect
    let text: CGRect
    init(bounds: CGRect, titleSize: CGSize) {
        let side: CGFloat = 14, gap: CGFloat = 6
        let x = (bounds.midX - (side + gap + titleSize.width) / 2).rounded()
        icon = CGRect(x:x, y:bounds.midY - side/2, width:side, height:side)
        text = CGRect(origin: CGPoint(x:icon.maxX + gap, y:(bounds.midY - titleSize.height/2).rounded()), size:titleSize)
    }
}

final class Button:NSButton {
    private let drawsCheck: Bool
    var run:(()->Void)?
    init(_ title:String,_ symbol:String="",_ tip:String="",_ action:@escaping ()->Void) {
        drawsCheck = symbol == "checkmark" && !title.isEmpty
        super.init(frame:.zero)
        self.title=title
        if drawsCheck {
            setAccessibilityLabel(title)
        } else if !symbol.isEmpty {
            image=NSImage(systemSymbolName:symbol,accessibilityDescription:tip)
            imagePosition=title.isEmpty ? .imageOnly : .imageLeft
        }
        toolTip=tip.isEmpty ? title : tip
        isBordered=false
        font = .systemFont(ofSize:13,weight:.medium)
        contentTintColor = .white
        wantsLayer=true
        layer?.cornerRadius=6
        target=self
        self.action=#selector(clicked)
        self.run=action
    }
    override func draw(_ dirtyRect: NSRect) {
        guard drawsCheck else { super.draw(dirtyRect); return }
        let color = NSColor.white.withAlphaComponent(isHighlighted ? 0.7 : 1)
        let caption = NSAttributedString(string:title, attributes:[
            .font:NSFont.systemFont(ofSize:13,weight:.semibold), .foregroundColor:color
        ])
        let layout = CopyButtonLayout(bounds:bounds, titleSize:caption.size())
        let mid = layout.icon.midY, left = layout.icon.minX
        let down: CGFloat = isFlipped ? 1 : -1
        let tick = NSBezierPath()
        tick.lineWidth = 2
        tick.lineCapStyle = .round
        tick.lineJoinStyle = .round
        tick.move(to:CGPoint(x:left+1.5,y:mid))
        tick.line(to:CGPoint(x:left+5.5,y:mid+4*down))
        tick.line(to:CGPoint(x:left+13,y:mid-4.5*down))
        color.setStroke()
        tick.stroke()
        caption.draw(at:layout.text.origin)
    }
    override var acceptsFirstResponder:Bool {false}
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect:bounds,options:[.activeAlways,.mouseEnteredAndExited],owner:self,userInfo:nil))
    }
    override func mouseEntered(with event:NSEvent) {alphaValue=0.68; NSCursor.arrow.set()}
    override func mouseExited(with event:NSEvent) {alphaValue=1}
    required init?(coder:NSCoder) {fatalError()}
    @objc func clicked(){run?()}
}
class Bar:NSView {
    var x:CGFloat=6
    init() {
        super.init(frame:CGRect(x:0,y:0,width:12,height:42))
        wantsLayer=true
        layer?.backgroundColor=coal.cgColor
        layer?.cornerRadius=11
        layer?.borderWidth=1
        layer?.borderColor=NSColor.white.withAlphaComponent(0.21).cgColor
        appearance=NSAppearance(named:.darkAqua)
    }
    required init?(coder:NSCoder) {fatalError()}
    func split(){
        let v=NSView(frame:CGRect(x:x+4,y:11,width:1,height:20))
        v.wantsLayer=true
        v.layer?.backgroundColor=NSColor.white.withAlphaComponent(0.25).cgColor
        addSubview(v)
        x+=10
    }
    @discardableResult func add(_ b:Button,_ w:CGFloat=31,_ selected:Bool=false)->Button {
        b.frame=CGRect(x:x,y:5,width:w,height:32)
        if selected {b.layer?.backgroundColor=NSColor.systemBlue.cgColor}
        addSubview(b)
        x+=w+1
        setFrameSize(CGSize(width:x+5,height:42))
        return b
    }
}
enum Tool:Int,CaseIterable {
    case move,rectangle,oval,arrow,stroke,brush,marker,mosaic,text,step,focus
    var key:String {prefs.string(forKey:"tool."+info.2) ?? info.2}
    var info:(String,String,String) {
        switch self {
        case .move:return ("cursorarrow",tr("移动选区或标注","Move"),"V")
        case .rectangle:return ("rectangle",tr("矩形","Rectangle"),"R")
        case .oval:return ("circle",tr("椭圆","Oval"),"C")
        case .arrow:return ("arrow.up.right",tr("箭头","Arrow"),"A")
        case .stroke:return ("line.diagonal",tr("直线","Line"),"L")
        case .brush:return ("pencil",tr("画笔","Brush"),"B")
        case .marker:return ("highlighter",tr("荧光笔","Highlighter"),"H")
        case .mosaic:return ("checkerboard.rectangle",tr("马赛克","Pixelate"),"M")
        case .text:return ("textformat",tr("文字","Text"),"T")
        case .step:return ("1.circle",tr("序号","Step"),"N")
        case .focus:return ("viewfinder",tr("局部高亮","Spotlight"),"F")
        }
    }
}
struct Mark {
    var tool:Tool
    var a:CGPoint
    var b:CGPoint
    var color:NSColor
    var width:CGFloat
    var opacity:CGFloat=1
    var points=[CGPoint]()
    var text=""
    var stepLabel: StepLabel?
    var font:NSFont { .systemFont(ofSize:12+width*3,weight:.semibold) }
    var area:CGRect {
        if tool == .text {
            return CGRect(origin:a,size:(text as NSString).size(withAttributes:[.font:font]))
        }
        if tool == .brush || tool == .marker {
            return points.reduce(box(a,b)) {$0.union(CGRect(origin:$1,size:CGSize(width:1,height:1)))}
        }
        if tool == .step {
            guard let stepLabel else { return badge }
            return badge.union(stepLabel.frame(at:a))
        }
        return box(a,b)
    }
    mutating func move(_ x:CGFloat,_ y:CGFloat) {
        a.x+=x; a.y+=y; b.x+=x; b.y+=y
        for i in points.indices {points[i].x+=x; points[i].y+=y}
    }
    func paint(_ source:CGImage,_ surface:CGRect){
        let r=area, col=color.withAlphaComponent(opacity)
        col.set()
        switch tool {
        case .rectangle,.oval:
            let p=tool == .oval ? NSBezierPath(ovalIn:r) : NSBezierPath(rect:r)
            p.lineWidth=width
            p.stroke()
        case .focus:
            let mask=NSBezierPath(rect:surface)
            mask.appendRect(r)
            mask.windingRule = .evenOdd
            NSColor.black.withAlphaComponent(0.52*opacity).setFill()
            mask.fill()
        case .arrow,.stroke:
            line(a,b,width,col)
            if tool == .arrow {
                let angle=atan2(b.y-a.y,b.x-a.x)
                for sign:CGFloat in [-1,1] {
                    let t=angle+sign*0.47, len=width*3+6
                    line(b,CGPoint(x:b.x-len*cos(t),y:b.y-len*sin(t)),width,col)
                }
            }
        case .marker,.brush:
            let p=NSBezierPath()
            p.lineWidth=tool == .brush ? width : (width*4+6)
            p.lineCapStyle = .round
            p.lineJoinStyle = .round
            if tool == .marker {color.withAlphaComponent(opacity*0.38).setStroke()}
            p.move(to:a)
            for pt in points {p.line(to:pt)}
            p.line(to:b)
            p.stroke()
        case .text:
            (text as NSString).draw(at:a,withAttributes:[.font:font,.foregroundColor:col])
        case .step:
            paintStep()
        case .mosaic:
            let crop=r.intersection(surface)
            if crop.isEmpty {return}
            let scale=CGFloat(source.width)/surface.width
            let region=CGRect(x:(crop.minX-surface.minX)*scale,y:(surface.maxY-crop.maxY)*scale,width:crop.width*scale,height:crop.height*scale)
            if let part=source.cropping(to:region) {
                let small=part.scaled(max(1,Int(crop.width/(width*3))),max(1,Int(crop.height/(width*3))))
                let ctx=NSGraphicsContext.current!.cgContext
                ctx.saveGState()
                ctx.interpolationQuality = .none
                ctx.draw(small,in:crop)
                ctx.restoreGState()
            }
        default:break
        }
    }
}
