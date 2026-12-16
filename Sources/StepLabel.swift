import Cocoa

/// A caption belongs to its badge. Relative geometry keeps them together when
/// moving the annotation, panning a long image, undoing or exporting.
struct StepLabel {
    let text: String
    let offset: CGRect
    func frame(at center: CGPoint) -> CGRect { offset.offsetBy(dx: center.x, dy: center.y) }
}

extension Mark {
    var badge: CGRect {
        let size = font.pointSize + 9
        return CGRect(x:a.x-size/2, y:a.y-size/2, width:size, height:size)
    }
    var captionFont: NSFont { .systemFont(ofSize:max(13, font.pointSize * 0.81), weight:.medium) }
    private var captionPadding: CGFloat { max(8, badge.width * 0.3) }

    mutating func keepBadgeInside(_ rect: CGRect) {
        let radius = badge.width / 2
        a.x = rect.width < 2*radius ? rect.midX : limit(a.x, rect.minX+radius, rect.maxX-radius)
        a.y = rect.height < 2*radius ? rect.midY : limit(a.y, rect.minY+radius, rect.maxY-radius)
        b = a
    }

    // Prefer the right side, then left. Stack vertically on narrow captures.
    func labelFrame(_ value: String, in rect: CGRect, editing: Bool) -> CGRect {
        let gap: CGFloat = 4
        let right = rect.maxX - badge.maxX - gap
        let left = badge.minX - rect.minX - gap
        let attr: [NSAttributedString.Key:Any] = [.font:captionFont]
        let size = (value as NSString).size(withAttributes:attr)
        let padding = captionPadding * 2
        let preferred = max(editing ? 170 : badge.width, ceil(size.width)+padding+2)
        let toLeft = right < preferred && left > right
        let stacked = max(left,right) < min(preferred, 90)
        let available = stacked ? rect.width : (toLeft ? left : right)
        let width = min(preferred, max(1, available))
        let measured = (value as NSString).boundingRect(
            with:NSSize(width:max(1,width-padding), height:.greatestFiniteMagnitude),
            options:[.usesLineFragmentOrigin,.usesFontLeading], attributes:attr)
        let height = editing ? ceil(captionFont.pointSize*1.3)+8 : max(badge.height,ceil(measured.height)+8)
        let x = stacked ? a.x-width/2 : toLeft ? badge.minX-gap-width : badge.maxX+gap
        let y = stacked ? (badge.minY-rect.minY > rect.maxY-badge.maxY ? badge.minY-gap-height : badge.maxY+gap) : a.y-height/2
        return CGRect(x:limit(x,rect.minX,rect.maxX-width), y:limit(y,rect.minY,rect.maxY-height),
                      width:width,height:min(height,rect.height))
    }

    mutating func setCaption(_ value: String, in rect: CGRect) {
        let trimmed = value.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !trimmed.isEmpty else { stepLabel = nil; return }
        let frame = labelFrame(trimmed, in:rect, editing:false)
        stepLabel = StepLabel(text:trimmed, offset:frame.offsetBy(dx:-a.x,dy:-a.y))
    }

    func paintStep() {
        let tint = color.withAlphaComponent(opacity)
        if let caption = stepLabel {
            let frame = caption.frame(at:a)
            let anchor = CGPoint(x:limit(a.x,frame.minX,frame.maxX), y:limit(a.y,frame.minY,frame.maxY))
            let dx = anchor.x-a.x, dy = anchor.y-a.y
            let distance = hypot(dx,dy)
            if distance > badge.width/2 {
                let t = badge.width/(2*distance)
                line(CGPoint(x:a.x+dx*t,y:a.y+dy*t),anchor,2,tint)
            }
            let shape = NSBezierPath(roundedRect:frame.insetBy(dx:0.75,dy:0.75), xRadius:7, yRadius:7)
            NSColor.white.withAlphaComponent(opacity).setFill()
            shape.fill()
            shape.lineWidth = 1.5
            tint.setStroke()
            shape.stroke()
            let attributes: [NSAttributedString.Key:Any] = [
                .font:captionFont, .foregroundColor:NSColor(white:0.1,alpha:opacity)
            ]
            let options: NSString.DrawingOptions = [.usesLineFragmentOrigin,.usesFontLeading]
            let text = caption.text as NSString
            let inner = frame.insetBy(dx:min(captionPadding,frame.width/3),dy:0)
            let height = text.boundingRect(with:inner.size,options:options,attributes:attributes).height
            text.draw(with:inner.insetBy(dx:0,dy:max(0,(inner.height-ceil(height))/2)),
                      options:options,attributes:attributes)
        }
        tint.setFill()
        NSBezierPath(ovalIn:badge).fill()
        let f = NSFont.boldSystemFont(ofSize:badge.width * 0.55)
        let size = (text as NSString).size(withAttributes:[.font:f])
        let ink = color == .white || color == .systemYellow ? NSColor.black : .white
        (text as NSString).draw(at:CGPoint(x:a.x-size.width/2,y:a.y-size.height/2),
                                 withAttributes:[.font:f,.foregroundColor:ink.withAlphaComponent(opacity)])
    }
}
