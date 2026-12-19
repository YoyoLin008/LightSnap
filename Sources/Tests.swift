import Cocoa
import Carbon
func runTests() {
    startupTests()
    desktopTests()
    pinLayoutTests()
    pinPlacementTests()
    let domain = "org.lightsnap.tests." + UUID().uuidString
    let scratch = UserDefaults(suiteName:domain)!
    defer { scratch.removePersistentDomain(forName:domain) }
    precondition(AppLanguage.load(from:scratch) == .system)
    precondition(AppLanguage.system.resolved(for:["zh-Hans-CN","en"]) == .chinese)
    precondition(AppLanguage.system.resolved(for:["en-GB","zh-Hans"]) == .english)
    precondition(AppLanguage.system.resolved(for:["zh-Hant"]) == .chinese)
    precondition(AppLanguage.system.resolved(for:["fr-FR"]) == .english)
    precondition(AppLanguage.english.resolved(for:["zh"]) == .english)
    precondition(AppLanguage.chinese.resolved(for:["en"]) == .chinese)
    for choice in AppLanguage.allCases {
        choice.save(to:scratch)
        precondition(AppLanguage.load(from:scratch) == choice)
    }
    scratch.set("unknown",forKey:AppLanguage.key)
    precondition(AppLanguage.load(from:scratch) == .system)
    let button = CGRect(x:0,y:0,width:78,height:32)
    for title in ["复制","Copy"] {
        let size = (title as NSString).size(withAttributes:[.font:NSFont.systemFont(ofSize:13, weight:.semibold)])
        let layout = CopyButtonLayout(bounds:button, titleSize:size)
        let left = layout.icon.minX, right = button.maxX - layout.text.maxX
        precondition(min(left, right) >= 11 && abs(left-right) <= 1)
        precondition(layout.text.minX - layout.icon.maxX == 6)
        precondition(abs(layout.icon.midY - layout.text.midY) <= 0.5)
    }
    print("PASS • language selection, persistence, centered Chinese and English copy buttons")
    let combo = CaptureShortcut(code:UInt32(kVK_ANSI_R), modifiers:CaptureShortcut.mask([.control,.option,.shift,.command,.capsLock]))
    precondition(CaptureShortcut.load(from:scratch) == .standard)
    precondition(combo.modifiers == UInt32(controlKey | optionKey | shiftKey | cmdKey))
    precondition(combo.isValid && !CaptureShortcut(code:combo.code, modifiers:UInt32(shiftKey)).isValid)
    precondition(!CaptureShortcut(code:UInt32(kVK_Escape),modifiers:combo.modifiers).isValid)
    precondition(CaptureShortcut(code:UInt32(kVK_F13),modifiers:0).isValid)
    combo.save(to:scratch)
    precondition(CaptureShortcut.load(from:scratch) == combo)
    CaptureShortcut.standard.save(to:scratch)
    precondition(CaptureShortcut.load(from:scratch) == .standard)
    print("PASS • custom capture shortcut, validation, persistence, reset")
    precondition(formattedColor("", hex:"#FEFEDD", rgb:"254, 254, 221") == "rgb(254, 254, 221)")
    precondition(formattedColor("{hex} / {rgb}", hex:"FEFEDD", rgb:"254, 254, 221") == "FEFEDD / 254, 254, 221")
    let shortcuts = Tool.allCases.map { $0.info.2 }
    precondition(Set(shortcuts).count == shortcuts.count && Set(shortcuts).isDisjoint(with:["S", "O", "P"]))
    print("PASS • color settings, annotation shortcut defaults")
    var seed:UInt64=721
    let page=raster(480,3200) { c in
        for y in 0..<3200 {
            seed=seed &* 6364136223846793005 &+ 1
            c.setFillColor(gray:CGFloat(seed>>56)/255,alpha:1)
            c.fill(CGRect(x:0,y:y,width:480,height:1))
        }
    }
    func pixels(_ image:CGImage)->Data {
        let c=bitmap(image.width,image.height)
        c.draw(image,in:image.box)
        return Data(bytes:c.data!,count:c.bytesPerRow*c.height)
    }
    for h in [500,501] {
        let m=Mosaic(page.rows(400,h))
        for i in [400,401,432,684,919,1100,1030,1100,1390,1160,870,590,350,349,104,0] {
            let result=m.add(page.rows(i,h))
            precondition(m.position==i-400,"Wrong offset \(i) \(m.position) \(result)")
        }
        precondition(m.height==1390+h && pixels(m.render())==pixels(page.rows(0,m.height)))
    }
    let doc=raster(920,3300) {ctx in
        NSColor.white.setFill()
        ctx.fill(CGRect(x:0,y:0,width:920,height:3300))
        for i in 0..<100 {
            ("第 \(i) 行   •   Notes  \(i*i)  —  LightSnap   \(String(repeating:"abc",count:i%12))" as NSString).draw(at:CGPoint(x:74,y:33*i),withAttributes:[.font:NSFont.systemFont(ofSize:17),.foregroundColor:NSColor.black])
        }
    }
    func fixed(_ y:Int)->CGImage {
        raster(920,840) { c in
            c.draw(doc.rows(y,840),in:CGRect(x:0,y:0,width:920,height:840))
            c.setFillColor(gray:0.88,alpha:1)
            for j in [0,776] {c.fill(CGRect(x:0,y:j,width:920,height:64))}
        }
    }
    let long=Mosaic(fixed(0))
    for i in [9,54,245,514,900,845,900,1234,1577,2011] {
        let status=long.add(fixed(i))
        precondition(long.position==i,"Text mismatch \(status) \(i) \(long.position)")
    }
    precondition(pixels(long.render().rows(64,2723))==pixels(doc.rows(64,2723)))
    print("PASS • exact pixels, forward/reverse, duplicate frames, sticky bars, mixed text")
}

private func startupTests() {
    let size = CGSize(width: 160, height: 90)
    let region = CGRect(origin: CGPoint(x: -32, y: -90), size: size)
    let external = DisplayRegion(id: 3, rect: region, scale: 1)
    let retina = DisplayRegion(id: 1, rect: region, scale: 2)
    let single = raster(160, 90) { _ in }
    let double = raster(320, 180) { _ in }
    precondition(external.accepts(single) && !external.accepts(double))
    precondition(retina.accepts(double) && !retina.accepts(single))
    precondition(!retina.accepts(raster(320, 179) { _ in }))
    let bounds = CGRect(x: 0, y: 0, width: 1440, height: 900)
    for (edge, point) in [(CGRectEdge.minYEdge, CGPoint(x: 720, y: 50)),
                          (.minXEdge, CGPoint(x: 30, y: 420)),
                          (.maxXEdge, CGPoint(x: 1400, y: 400))] {
        let visible = bounds.divided(atDistance: 88, from: edge).remainder
        precondition(DesktopTargets.nearDock(point, bounds: bounds, visible: visible))
        precondition(DesktopTargets.nearDock(point, bounds: bounds, visible: bounds))
        precondition(!DesktopTargets.nearDock(CGPoint(x: 720, y: 450), bounds: bounds, visible: visible))
    }
    print("PASS • mixed display capture sizes, fallback and deferred Dock hit testing")
}

private func desktopTests() {
    let display = CGRect(x:0, y:0, width:800, height:480)
    let mask = raster(800,480) { c in
        c.setFillColor(gray:0.1,alpha:0.02)
        c.fill(CGRect(x:0,y:0,width:800,height:70))
        c.setFillColor(gray:1,alpha:0.86)
        c.fill(CGRect(x:165,y:5,width:470,height:60))
    }
    let dock = DesktopTargets.dockBounds(mask,size:display.size)
    precondition(dock == CGRect(x:165,y:5,width:470,height:60))
    let side = raster(800,480) { c in c.fill(CGRect(x:755,y:90,width:40,height:300)) }
    precondition(DesktopTargets.dockBounds(side,size:display.size) == CGRect(x:755,y:90,width:40,height:300))
    let menu = CGRect(x:0,y:450,width:800,height:30)
    let targets = DesktopTargets(menu:menu,dock:dock)
    precondition(targets.target(at:CGPoint(x:300,y:475),window:display,bounds:display).kind == .menu)
    precondition(targets.target(at:CGPoint(x:300,y:45),window:display,bounds:display).kind == .dock)
    precondition(targets.target(at:CGPoint(x:799,y:1),window:nil,bounds:display).kind == .screen)
    precondition(targets.target(at:CGPoint(x:300,y:200),window:display,bounds:display).kind == .window)
    let visible = WindowImage.visiblePart(mask,window:CGRect(x:-100,y:0,width:800,height:480),
                                          display:display,pixels:CGSize(width:700,height:480))
    precondition(visible?.width == 700 && visible?.height == 480)
    print("PASS • menu, bottom and side Dock, desktop fallback, clipped window")
}

private func pinLayoutTests() {
    for scale: CGFloat in [1, 2] {
        for source in [CGSize(width:792,height:434), CGSize(width:434,height:792),
                       CGSize(width:34,height:1500), CGSize(width:1234,height:27)] {
            for w in stride(from: 80, through: 1800, by: 17) {
                let bounds = CGRect(x:0,y:0,width:w,height:534)
                let layout = PinLayout(source:source,bounds:bounds,scale:scale)
                let image = layout.image, button = layout.close
                precondition(bounds.contains(image) && bounds.contains(button) && bounds.contains(layout.strip))
                let margin: CGFloat = image.width < 100 || image.height < 68 ? 4 : 8
                precondition(button.minX - image.minX == min(margin, max(0, image.width - 22)))
                precondition(image.maxY - button.maxY == min(margin, max(0, image.height - 22)))
                precondition(button.intersects(image) && !button.intersects(layout.strip))
                if image.width >= 68 && image.height >= 56 {
                    precondition(image.contains(button) && image.contains(layout.strip))
                    precondition(abs(layout.strip.midX - image.midX) <= 0.5 / scale)
                }
            }
        }
    }
    print("PASS • pinned image controls at 1× and 2× across landscape, portrait and thin captures")
}

private func pinPlacementTests() {
    let lower = PinDisplay(frame: CGRect(x:0, y:0, width:1500, height:1000),
                           millimeters: CGSize(width:300, height:200))
    let upper = PinDisplay(frame: CGRect(x:-500, y:1000, width:2400, height:1440),
                           millimeters: CGSize(width:600, height:360))
    let unknown = PinDisplay(frame:upper.frame, millimeters:.zero)
    let rotated = PinDisplay(frame:CGRect(x:0,y:0,width:1440,height:2400),
                             millimeters:CGSize(width:600,height:360))
    precondition(unknown.pointsPerMM == nil && rotated.pointsPerMM == upper.pointsPerMM)
    let pin = PinPlacement(size:CGSize(width:500,height:250), source:lower)
    let grip = CGPoint(x:0.25,y:0.75)
    var width = pin.size.width
    func drag(_ y:CGFloat, _ second:PinDisplay) -> CGRect {
        let point = CGPoint(x:512,y:y)
        let r = pin.dragged(to:point, grip:grip, displays:[lower,second])
        precondition(abs(r.minX + grip.x * r.width - point.x) < 0.0001)
        precondition(abs(r.minY + grip.y * r.height - point.y) < 0.0001)
        precondition(abs(r.width/r.height - 2) < 0.0001)
        width = r.width
        return r
    }
    for _ in 0..<100 {
        let dest = drag(1600,upper)
        precondition(abs(dest.width / upper.pointsPerMM! - 100) < 0.0001)
        precondition(drag(500,upper).size == pin.size)
    }
    for y in 800...1300 {
        let last = width
        let image = drag(CGFloat(y),upper)
        precondition(last - image.width < 1 && image.width <= last + 0.0001)
    }
    precondition(drag(1600,unknown).size == pin.size)
    // The reverse trip begins with a *new* external capture, not a laptop
    // capture returning home. Normal pins must never be enlarged automatically.
    let laptop = PinDisplay(frame:lower.frame, usable:CGRect(x:0,y:96,width:1500,height:860),
                            millimeters:CGSize(width:300,height:200))
    for extent in [CGSize(width:420,height:220), CGSize(width:1190,height:628),
                   CGSize(width:1634,height:1170), upper.frame.size] {
        let external = PinPlacement(size:extent, source:upper)
        for anchor in [CGPoint(x:0.05,y:0.05),CGPoint(x:0.5,y:0.5),CGPoint(x:0.85,y:0.93)] {
            func position(_ y:CGFloat) -> CGRect {
                external.dragged(to:CGPoint(x:740,y:y),grip:anchor,displays:[laptop,upper])
            }
            let home = position(1600), away = position(500)
            precondition(home.size == extent)
            precondition(away.width <= laptop.usable.width && away.height <= laptop.usable.height)
            if extent.height < laptop.usable.height { precondition(away.size == extent) }
            var previous = away
            for y in stride(from:CGFloat(501),through:1600,by:1) {
                let image = position(y)
                precondition(image.width <= extent.width && image.width >= previous.width - 0.0001)
                precondition(image.width - previous.width < 5)
                precondition(abs(image.minX + anchor.x * image.width - 740) < 0.0001)
                precondition(abs(image.minY + anchor.y * image.height - y) < 0.0001)
                precondition(abs(image.width / image.height - extent.width / extent.height) < 0.0001)
                previous = image
            }
        }
    }
    print("PASS • external origins, no automatic enlargement, large capture fit, off-center grips")
    for screen in [lower,upper] {
        for size in [CGSize(width:31,height:17), CGSize(width:5,height:300),
                     CGSize(width:300,height:4), CGSize(width:890,height:380)] {
            for edge in [screen.frame.minY,screen.frame.maxY - size.height] {
                let image = CGRect(origin:CGPoint(x:screen.frame.maxX-size.width,y:edge),size:size)
                let panel = PinPlacement.panel(for:image,in:screen.frame)
                let bounds = CGRect(origin:.zero,size:panel.size)
                let local = image.offsetBy(dx:-panel.minX,dy:-panel.minY)
                let layout = PinLayout(source:size,bounds:bounds,scale:2,picture:local)
                precondition(screen.frame.contains(panel) && layout.image == local)
                precondition(bounds.contains(layout.close) && bounds.contains(layout.strip))
                precondition(!layout.close.intersects(layout.strip))
            }
        }
    }
    print("PASS • exact pin placement, cursor anchor, physical sizing, smooth crossings and fallback")
}
