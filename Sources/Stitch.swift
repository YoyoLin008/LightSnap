import Cocoa

let srgb = CGColorSpace(name: CGColorSpace.sRGB)!
func bitmap(_ w: Int, _ h: Int) -> CGContext {
    CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:0,space:srgb,
              bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
}
func raster(_ w:Int, _ h:Int, _ draw:(CGContext)->Void) -> CGImage {
    let c = bitmap(w,h)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext:c,flipped:false)
    draw(c)
    NSGraphicsContext.restoreGraphicsState()
    return c.makeImage()!
}
extension CGImage {
    var size: CGSize { CGSize(width:width,height:height) }
    var box: CGRect { CGRect(origin:.zero,size:size) }
    var ns: NSImage { NSImage(cgImage:self,size:size) }
    func scaled(_ w:Int,_ h:Int) -> CGImage {
        raster(w,h) { $0.draw(self,in:CGRect(x:0,y:0,width:w,height:h)) }
    }
    func rows(_ first:Int,_ count:Int) -> CGImage {
        let part = cropping(to:CGRect(x:0,y:first,width:width,height:count))!
        return part.scaled(width,count) // Detach narrow strips from the original surface.
    }
}

// Preserve each scanline's vertical position while reducing the cost of a displacement search.
struct Fingerprint {
    static let n = 40
    let h: Int
    let values: [Int16]
    init(_ image:CGImage) {
        h=image.height
        let n=Self.n
        let ctx=bitmap(n,h)
        ctx.interpolationQuality = .low
        ctx.draw(image,in:CGRect(x:0,y:0,width:n,height:h))
        let bytes=ctx.data!.assumingMemoryBound(to:UInt8.self)
        var a=[Int16](repeating:0,count:n*h)
        for y in 0..<h {
            for x in 0..<n {
                let k=y*ctx.bytesPerRow+4*x
                a[y*n+x]=(Int16(bytes[k])+2*Int16(bytes[k+1])+Int16(bytes[k+2]))/4
            }
        }
        values=a
    }
    func displacement(to next:Self) -> Int? {
        let n=Self.n
        let a=values,b=next.values
        // Both directions. Ignore the edges, scrollbar and stationary rows. Score against
        // zero motion so blank backgrounds don't generate false positive matches.
        func score(_ d:Int, _ strideY:Int) -> Double? {
            let margin=h/10
            let start=max(0,-d)+margin, end=min(h,h-d)-margin
            var changed=0, residual=0, good=0, lines=0, total=0
            for y in stride(from:start,to:end,by:strideY) {
                var base=0,err=0
                for x in 1..<(n-1) {
                    let i=y*n+x
                    base += min(55,abs(Int(a[i]-b[i])))
                    err += min(55,abs(Int(a[i+d*n]-b[i])))
                }
                total+=1
                if base < 16 && err < 16 { continue }
                lines+=1
                changed+=base
                residual+=err
                if err*3 < base || (base>20 && err<16) { good+=1 }
            }
            guard changed > 60, good >= min(4,max(2,total/12)), good*2 >= lines else {return nil}
            return Double(residual)/Double(changed) + 0.022*Double(abs(d))/Double(h) - 0.03*Double(good)/Double(max(1,total))
        }
        if a == b {return 0}
        var best=0.44, delta=0
        let limit=h*2/3
        for distance in 1...limit {
            for d in [distance,-distance] {
                if let s=score(d,max(1,(h-abs(d))/52)), s < best {
                    delta=d
                    best=s
                }
            }
            if best < -0.015 {break}
        }
        if delta != 0, let s=score(delta,max(1,h/450)),s < 0.47 {return delta}
        return nil
    }
}

// Keep matching decisions independent from UI language and text.
enum ScrollStatus: Equatable {
    case ready, unchanged, resized, needsOverlap, limitReached, appended(Int), covered
    case interrupted, needsAccessibility
}

final class Mosaic {
    var last: Fingerprint
    private(set) var top=0, bottom=0, position=0
    private var upper=[CGImage](), lower=[CGImage]()
    private var head:CGImage, tail:CGImage
    private let cut:Int
    var height:Int { bottom-top+last.h }
    var width:Int { head.width }
    var parts:[CGImage] { [head] + upper.reversed() + lower + [tail] }
    init(_ image:CGImage) {
        last=Fingerprint(image)
        cut=image.height/2
        head=image.rows(0,cut)
        tail=image.rows(cut,image.height-cut)
    }
    // Retain the top and bottom halves at the two extremes, splicing in the
    // overlap region instead of repeatedly appending sticky headers and footers.
    func add(_ frame:CGImage) -> ScrollStatus {
        guard frame.width==width, frame.height==last.h else {return .resized}
        let fingerprint=Fingerprint(frame)
        guard let d=last.displacement(to:fingerprint) else {return .needsOverlap}
        if d==0 {return .unchanged}
        let p=position+d
        let extra=max(0,p-bottom,top-p)
        guard (height+extra)*width <= 110_000_000, height+extra <= 63000 else {return .limitReached}
        if p>bottom {
            let n=p-bottom, seam=(last.h-n)/2
            if seam+n-cut > 0 { lower.append(tail.rows(0,seam+n-cut)) }
            if cut-seam > 0 { lower.append(frame.rows(seam,cut-seam)) }
            tail=frame.rows(cut,last.h-cut)
            bottom=p
        } else if p<top {
            let n=top-p, seam=(last.h-n)/2
            if cut-seam > 0 { upper.append(head.rows(seam,cut-seam)) }
            if seam+n-cut > 0 { upper.append(frame.rows(cut,seam+n-cut)) }
            head=frame.rows(0,cut)
            top=p
        }
        position=p
        last=fingerprint
        return extra>0 ? .appended(extra) : .covered
    }
    func render(_ maxWidth:Int?=nil) -> CGImage {
        let w=min(width,maxWidth ?? width)
        let h=max(1,height*w/width)
        return raster(w,h) { ctx in
            var y=height
            for part in parts {
                let end=y*h/height
                y-=part.height
                let start=y*h/height
                if end>start {ctx.draw(part,in:CGRect(x:0,y:start,width:w,height:end-start))}
            }
        }
    }
}
