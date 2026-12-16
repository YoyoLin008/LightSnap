import Cocoa

let aqua=NSColor(srgbRed:0.10,green:0.80,blue:0.98,alpha:1)
let coal=NSColor(srgbRed:0.075,green:0.086,blue:0.115,alpha:0.96)
let palette:[NSColor] = [.systemRed,.systemOrange,.systemYellow,.systemGreen,aqua,.systemBlue,.systemPurple,.white,.black]
func roundBox(_ r:CGRect,_ radius:CGFloat,_ color:NSColor) {
    color.setFill()
    NSBezierPath(roundedRect:r,xRadius:radius,yRadius:radius).fill()
}
func label(_ text:String,_ x:CGFloat,_ y:CGFloat,_ size:CGFloat=12,_ color:NSColor = .white,_ mono:Bool=false) {
    let font=mono ? NSFont.monospacedSystemFont(ofSize:size,weight:.medium) : NSFont.systemFont(ofSize:size,weight:.medium)
    (text as NSString).draw(at:NSPoint(x:x,y:y),withAttributes:[.font:font,.foregroundColor:color])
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
final class Button:NSButton {
    var run:(()->Void)?
    init(_ title:String,_ symbol:String="",_ tip:String="",_ action:@escaping ()->Void) {
        super.init(frame:.zero)
        self.title=title
        if !symbol.isEmpty {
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
        case .move:return ("cursorarrow","移动选区或标注","V")
        case .rectangle:return ("rectangle","矩形","R")
        case .oval:return ("circle","椭圆","C")
        case .arrow:return ("arrow.up.right","箭头","A")
        case .stroke:return ("line.diagonal","直线","L")
        case .brush:return ("pencil","画笔","B")
        case .marker:return ("highlighter","荧光笔","H")
        case .mosaic:return ("checkerboard.rectangle","马赛克","M")
        case .text:return ("textformat","文字","T")
        case .step:return ("1.circle","序号","N")
        case .focus:return ("viewfinder","局部高亮","F")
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
