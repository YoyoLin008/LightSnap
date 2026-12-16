import Cocoa
let bitmap = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:1024,pixelsHigh:1024,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep:bitmap)
let shape = NSBezierPath(roundedRect:CGRect(x:85,y:85,width:854,height:854),xRadius:193,yRadius:193)
NSGradient(colors:[NSColor(srgbRed:0.04,green:0.82,blue:0.84,alpha:1),.systemBlue,NSColor(srgbRed:0.21,green:0.15,blue:0.76,alpha:1)])!.draw(in:shape,angle:-68)
NSColor.white.set()
let ctx = NSGraphicsContext.current!.cgContext
ctx.translateBy(x:512,y:512)
for _ in 0..<4 {
 let path=NSBezierPath()
 path.lineWidth=55
 path.lineCapStyle = .round
 path.move(to:CGPoint(x:128,y:255))
 path.line(to:CGPoint(x:190,y:255))
 path.curve(to:CGPoint(x:255,y:190),controlPoint1:CGPoint(x:231,y:255),controlPoint2:CGPoint(x:255,y:231))
 path.line(to:CGPoint(x:255,y:128))
 path.stroke()
 ctx.rotate(by:.pi/2)
}
let bolt=NSBezierPath()
for (i,p) in [(73,210),(-143,-21),(-25,-21),(-71,-210),(148,37),(28,37)].enumerated() {
 let pt=CGPoint(x:p.0,y:p.1)
 if i==0 {bolt.move(to:pt)} else {bolt.line(to:pt)}
}
bolt.close()
bolt.fill()
try bitmap.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:CommandLine.arguments[1]))
