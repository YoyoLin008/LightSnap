import Cocoa
import Carbon
import ScreenCaptureKit
import UniformTypeIdentifiers

let prefs=UserDefaults.standard
func alert(_ message:String) {
    NSApp.activate()
    let a=NSAlert()
    a.messageText="LightSnap"
    a.informativeText=message
    a.addButton(withTitle:tr("好","OK"))
    a.runModal()
}
func copyText(_ s:String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(s,forType:.string)
}
func copyImage(_ image:CGImage, to board:NSPasteboard = .general){
    // Offer a lossless RGBA representation explicitly for apps that prefer PNG.
    let item=NSPasteboardItem()
    let rep=NSBitmapImageRep(cgImage:image)
    if let png=rep.representation(using:.png,properties:[:]) {item.setData(png,forType:.png)}
    if image.width * image.height < 20_000_000, let tiff=rep.tiffRepresentation {item.setData(tiff,forType:.tiff)}
    if item.types.isEmpty { NSSound.beep(); return }
    board.clearContents()
    board.writeObjects([item])
}
var folder:URL {
    prefs.url(forKey:"folder") ?? FileManager.default.urls(for:.desktopDirectory,in:.userDomainMask)[0]
}
func fileName(_ ext:String)->String {
    let f=DateFormatter()
    f.dateFormat="yyyy-MM-dd HH.mm.ss.SSS"
    return "LightSnap "+f.string(from:Date())+"."+ext
}
func saveImage(_ image:CGImage,ask:Bool=false) throws->URL? {
    let ext=prefs.string(forKey:"format") ?? "png"
    var url=folder.appendingPathComponent(fileName(ext))
    if ask {
        let p=NSSavePanel()
        p.directoryURL=folder
        p.nameFieldStringValue=url.lastPathComponent
        p.allowedContentTypes=[.png,.jpeg,.tiff,.heic,.pdf]
        NSApp.activate()
        guard p.runModal() == .OK,let u=p.url else {return nil}
        url=u
    }
    let img=prefs.bool(forKey:"half") ? image.scaled(max(1,image.width/2),max(1,image.height/2)) : image
    let data=NSMutableData()
    if url.pathExtension.lowercased()=="pdf" {
        var box=img.box
        guard let dst=CGDataConsumer(data:data),let pdf=CGContext(consumer:dst,mediaBox:&box,nil) else {throw CocoaError(.fileWriteUnknown)}
        pdf.beginPDFPage(nil);pdf.draw(img,in:box);pdf.endPDFPage();pdf.closePDF()
    } else {
        let type=UTType(filenameExtension:url.pathExtension) ?? .png
        guard let dest=CGImageDestinationCreateWithData(data,type.identifier as CFString,1,nil) else {throw CocoaError(.fileWriteUnknown)}
        // Opaque formats must composite transparent corners before encoding.
        let encoded = type == .jpeg ? raster(img.width,img.height) { ctx in
            ctx.setFillColor(gray:1,alpha:1)
            ctx.fill(img.box)
            ctx.draw(img,in:img.box)
        } : img
        CGImageDestinationAddImage(dest,encoded,nil)
        if !CGImageDestinationFinalize(dest){throw CocoaError(.fileWriteUnknown)}
    }
    try (data as Data).write(to:url,options:ask ? .atomic : .withoutOverwriting)
    return url
}

final class Item:NSMenuItem {
    var handler:(()->Void)?
    init(_ title:String,_ checked:Bool=false,_ fn:@escaping ()->Void) {
        super.init(title:title,action:#selector(go),keyEquivalent:"")
        target=self;handler=fn;state=checked ? .on : .off
    }
    required init(coder:NSCoder) {fatalError()}
    @objc func go(){handler?()}
}
extension NSMenu {
    func add(_ name:String,_ selected:Bool=false,_ action:@escaping ()->Void){addItem(Item(name,selected,action))}
    func sub(_ name:String)->NSMenu {
        let item=NSMenuItem()
        item.title=name
        let m=NSMenu()
        item.submenu=m; addItem(item);return m
    }

}
let hub=Hub()
final class Hub:NSObject,NSApplicationDelegate,NSMenuDelegate {
    var status:NSStatusItem!
    var panels=[KeyPanel]()
    weak var panelWindow:KeyPanel?
    var followTimer:Timer?
    var escapeKey:EventHotKeyRef?
    var localKeys:Any?
    var captureTask:Task<Void,Never>?
    var inCapture:Bool {captureTask != nil || !panels.isEmpty || scroll != nil}
    var previous:NSRunningApplication?
    let binding = HotKeyBinding()
    var scroll:Scroll?
    var pendingMarks=[Mark]()
    var markRect=CGRect.zero,markScale:CGFloat=1
    var pins=[Pin]()
    var pinLibrary=[CGImage]()
    var movie:Movie? {didSet { settings.recording = movie != nil || mic != nil }}
    var mic:Microphone? {didSet { settings.recording = movie != nil || mic != nil }}
    var ocrWindow:NSWindow?
    var preferencesWindow:NSWindow?
    let settings = SettingsState()
    var screen:NSScreen {NSScreen.screens.first{$0.frame.contains(NSEvent.mouseLocation)} ?? NSScreen.screens[0]}
    func applicationDidFinishLaunching(_ notification:Notification) {
        prefs.register(defaults:["format":"png","fps":"30","quality":"原始","cursor":true,"clicks":true,"audio":true,"pinOpacity":100.0,"scrollPace":"normal"])
        status=NSStatusBar.system.statusItem(withLength:NSStatusItem.variableLength)
        status.button?.image=NSImage(systemSymbolName:"viewfinder",accessibilityDescription:"LightSnap")
        status.menu=NSMenu()
        status.menu?.delegate=self
        DrawerMenu.shared.listen()
        setupHotKeys()
        diagnostic("ready")
        if hotStatus != noErr { settings.page = .keys }
        if CommandLine.arguments.contains("--check-access") {
            if !CGPreflightScreenCaptureAccess() {
                _=CGRequestScreenCaptureAccess()
                diagnostic("requested")
            }
            return
        }
        let event = NSAppleEventManager.shared().currentAppleEvent
        let login = event?.paramDescriptor(forKeyword:AEKeyword(keyAEPropData))?.enumCodeValue == OSType(keyAELaunchedAsLogInItem) ||
                    event?.paramDescriptor(forKeyword:AEKeyword(keyAELaunchedAsLogInItem))?.booleanValue == true
        if !login { showSettings() }
    }
    func diagnostic(_ value:String){
        let id=(panelWindow?.contentView as? Canvas)?.screen.captureID ?? 0
        prefs.set("\(value) hotkey=\(hotStatus) capture=\(CGPreflightScreenCaptureAccess()) screens=\(panels.count) display=\(id) esc=\(escapeKey != nil)",forKey:"status")
    }
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool)->Bool {
        if !inCapture {showSettings()}
        return false
    }
    func trigger(){
        if inCapture {cancel();return}
        if movie != nil {movie?.stop();return}
        capture("select", immediate:true)
    }
    func menuNeedsUpdate(_ m:NSMenu){
        m.removeAllItems()
        if let movie {m.add(tr("🔴 停止录制     \(shortcutHint)","🔴 Stop Recording     \(shortcutHint)")){movie.stop()}}
        if let mic {m.add(tr("🔴 停止麦克风录音","🔴 Stop Microphone Recording")){mic.stop()}}
        m.add(hotStatus==0 ? tr("截图与取色                  \(shortcutTitle)","Capture & Pick Color       \(shortcutTitle)") : tr("截图与取色（快捷键冲突）","Capture (Shortcut Conflict)")){hub.capture("select")}
        m.add(tr("截取上次区域","Capture Last Area")){hub.capture("last")}
        m.add(tr("截取光标下窗口（2 秒后）","Capture Window Under Pointer in 2s")){hub.later("window",2)}
        m.add(tr("全屏截图","Capture Full Screen")){hub.capture("full")}
        m.add(tr("全屏带壳截图","Capture with Device Frame")){hub.capture("shell")}
        let timer=m.sub(tr("延时截图","Timed Capture"))
        for n in [3,5,10] {timer.add(tr("\(n) 秒后截全屏","Full Screen in \(n) Seconds")){hub.later("full",n)}}
        m.addItem(.separator())
        m.add(tr("编辑图片…","Edit Image…")){hub.openImage()}
        m.add(tr("从剪贴板贴图","Pin from Clipboard")){if let img=NSImage(pasteboard:.general)?.cgImage(forProposedRect:nil,context:nil,hints:nil){hub.pin(img)}else{NSSound.beep()}}
        m.add(tr("显示 / 隐藏全部贴图","Show or Hide All Pins")){
            let hide=hub.pins.contains{$0.isVisible}
            for p in hub.pins {if hide {p.orderOut(nil)}else{p.orderFrontRegardless()}}
        }
        let lib=m.sub(tr("最近贴图（本次运行）","Recent Pins (This Session)"))
        for (i,img) in pinLibrary.enumerated() {
            lib.add("\(i+1)     \(img.width) × \(img.height)"){hub.pin(img)}
            lib.items.last?.image=img.scaled(48,max(1,min(72,img.height*48/img.width))).ns
        }
        lib.add(tr("清空记录","Clear History")){hub.pinLibrary=[]}
        if movie==nil && mic==nil {
            m.addItem(.separator())
            m.add(tr("录制全屏","Record Full Screen")){hub.capture("movie")}
            m.add(tr("录制系统声音","Record System Audio")){hub.capture("sound")}
            m.add(tr("麦克风录音","Record Microphone")){Microphone.start()}
        }
        m.addItem(.separator())
        m.add(tr("打开保存文件夹","Open Save Folder")){NSWorkspace.shared.open(folder)}
        let item = Item(tr("设置…","Settings…")) { hub.showSettings() }
        item.keyEquivalent = ","
        m.addItem(item)
        m.add(tr("快捷键与使用说明","Shortcuts & Help")) { hub.showHelp() }
        m.add(tr("退出 LightSnap","Quit LightSnap")){NSApp.terminate(nil)}
    }
    func languageDidChange() {
        NSApp.mainMenu = makeMainMenu()
        status?.button?.toolTip = "LightSnap   " + shortcutHint
        preferencesWindow?.title = tr("LightSnap 设置", "LightSnap Settings")
        ocrWindow?.title = tr("LightSnap   ·   识别与翻译", "LightSnap   ·   Text & Translation")
        for pin in pins { pin.surface.refreshLanguage() }
        refreshRecordingTitle()
    }
    func showHelp() {
        alert(tr("""
        在设置里点「开始截图」或使用全局快捷键（\(shortcutHint)），移动鼠标可切换屏幕。拖动框选，或单击选中窗口、顶部菜单栏、程序坞。在桌面空白处单击选全屏。按 Esc 退出。

        框选前可用 H 或 G 复制 HEX，R 复制 RGB，Z 复制自定义格式。A 全屏，D 上次区域。

        框选后回车复制，空格保存，⌘S 另存。O 识字和翻译，P 贴图。鼠标移入贴图可调节不透明度，点 × 关闭。

        用序号工具点一下就能在旁边写说明。留空后点别处即可只保留序号。

        按 S 进入长截图，在框内滚动并查看侧边预览。再按 S 切换自动滚动，E 编辑长图。

        录制时从菜单停止，录屏也可以使用当前截图快捷键停止。
        """, """
        Click Start Capture or press \(shortcutHint). Move the pointer between displays. Drag to select an area, or click a window, the menu bar, the Dock, or an empty spot on the desktop for the full screen. Press Esc to cancel.

        Before selecting, press H or G to copy HEX, R for RGB, or Z for your custom format. A selects the screen and D selects the last area.

        After selecting, press Return to copy, Space to save, or ⌘S to save as. Press O to read or translate text and P to pin. Hover over a pin to change its opacity or click × to close it.

        Click with the Step tool to add a number and type a caption. Click elsewhere to keep just the number.

        Press S for scrolling capture. Scroll inside the selection and check the side preview. Press S again to toggle auto-scroll or E to edit the result.

        Stop a recording from the menu. For screen recordings, you can also use the capture shortcut.
        """))
    }
    func later(_ mode:String,_ n:Int){
        status.button?.title=" \(n)"
        DispatchQueue.main.asyncAfter(deadline:.now()+1) {
            if n>1 {self.later(mode,n-1)}
            else {self.status.button?.title="";self.capture(mode)}
        }
    }
    func permission(){
        _=CGRequestScreenCaptureAccess()
        NSWorkspace.shared.open(URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
    }
    func openImage(){
        let p=NSOpenPanel();p.allowedContentTypes=[.image];NSApp.activate()
        if p.runModal() == .OK,let url=p.url,let img=NSImage(contentsOf:url)?.cgImage(forProposedRect:nil,context:nil,hints:nil){edit(img,screen)}
    }
    func combine(_ windows:[SCWindow],_ s:NSScreen){
        hidePanels()
        captureTask=Task { @MainActor in
            do {
                let union=windows.reduce(CGRect.null){$0.union($1.frame)}
                let k=s.backingScaleFactor
                guard union.width*union.height*k*k<100_000_000 else {throw CocoaError(.fileReadTooLarge)}
                var pieces=[(CGRect,CGImage)]()
                for w in windows {
                    let img=try await WindowImage.capture(w,scale:k)
                    try Task.checkCancellation()
                    pieces.append((CGRect(x:(w.frame.minX-union.minX)*k,y:(union.maxY-w.frame.maxY)*k,width:w.frame.width*k,height:w.frame.height*k),img))
                }
                let img=raster(Int(union.width*k),Int(union.height*k)){c in for (r,p) in pieces {c.draw(p,in:r)}}
                captureTask=nil
                edit(img,s)
            }catch {
                if Task.isCancelled {return}
                cancel()
                alert(error.localizedDescription)
            }
        }
    }
    func cancel(_ restore:Bool=true){
        captureTask?.cancel()
        captureTask=nil
        releaseEscape()
        scroll?.close();scroll=nil
        hidePanels()
        NSCursor.arrow.set()
        if restore && NSApp.isActive {previous?.activate(options:[])}
        if restore {previous=nil;pendingMarks=[];diagnostic("ready")}
    }
    func live(_ canvas:Canvas,_ mode:String){
        if mode=="movie" {
            cancel()
            record(canvas.display!,canvas.selection,canvas.scale,false)
        } else {
            let sc=Scroll(canvas)
            cancel(false);scroll=sc;armEscape();sc.begin()
        }
    }
    func deliver(_ img:CGImage,_ mode:String,_ s:NSScreen, pinRect:CGRect? = nil) {
        cancel(false)
        if mode=="edit" {edit(img,s);return}
        if mode=="ocr" {recognize(img);return}
        if mode=="pin" {pin(img, at:pinRect, on:s);cancel();return}
        let out=prefs.bool(forKey:"round") ? decorate(img,false) : img
        if mode=="copy" || prefs.bool(forKey:"both"){copyImage(out)}
        if mode != "copy" || prefs.bool(forKey:"both") {
            do {
                guard let url=try saveImage(out,ask:mode=="as") else {edit(img,s);return}
                if mode=="open" {NSWorkspace.shared.open(url);return}
                NSSound(named:"Tink")?.play()
            }catch {alert(tr("保存失败，可改用 ⌘S 另存。\n","Couldn’t save. Try Save As (⌘S).\n")+error.localizedDescription);edit(img,s);return}
        }
        cancel()
    }
}
if CommandLine.arguments.contains("--test"){runTests();exit(0)}
let app=NSApplication.shared
app.setActivationPolicy(.accessory)
app.delegate=hub
func makeMainMenu() -> NSMenu {
    let mainMenu=NSMenu()
    let appMenu = mainMenu.sub("LightSnap")
    let settingsItem = Item(tr("设置…","Settings…")) { hub.showSettings() }
    settingsItem.keyEquivalent = ","
    appMenu.addItem(settingsItem)
    appMenu.addItem(withTitle:tr("关闭窗口","Close Window"), action:#selector(NSWindow.performClose(_:)), keyEquivalent:"w")
    appMenu.addItem(.separator())
    appMenu.addItem(withTitle:tr("退出 LightSnap","Quit LightSnap"), action:#selector(NSApplication.terminate(_:)), keyEquivalent:"q")
    let editMenu=mainMenu.sub(tr("编辑","Edit"))
    for (title,sel,key) in [(tr("剪切","Cut"),"cut:","x"),(tr("复制","Copy"),"copy:","c"),(tr("粘贴","Paste"),"paste:","v"),(tr("全选","Select All"),"selectAll:","a")] {
        editMenu.addItem(withTitle:title,action:NSSelectorFromString(sel),keyEquivalent:key)
    }
    return mainMenu
}
app.mainMenu=makeMainMenu()
app.run()
