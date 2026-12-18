import SwiftUI
import ServiceManagement

enum SettingsPage: CaseIterable {
    case capture, scroll, color, video, keys, general

    var title: String {
        switch self {
        case .capture: return tr("截图与保存", "Capture & Save")
        case .scroll: return tr("长截图与贴图", "Scrolling & Pins")
        case .color: return tr("取色", "Color Picker")
        case .video: return tr("录屏与录音", "Recording")
        case .keys: return tr("快捷键", "Shortcuts")
        case .general: return tr("通用", "General")
        }
    }
    var symbol: String {
        switch self {
        case .capture: return "viewfinder"
        case .scroll: return "rectangle.portrait.on.rectangle.portrait"
        case .color: return "eyedropper"
        case .video: return "video"
        case .keys: return "keyboard"
        case .general: return "gearshape"
        }
    }
}

final class SettingsState: ObservableObject {
    @Published var page = SettingsPage.capture {
        didSet { if page != .keys { endShortcutEntry() } }
    }
    @Published var language = AppLanguage.current {
        didSet {
            guard language != oldValue else { return }
            endShortcutEntry()
            shortcutProblem = ""
            AppLanguage.current = language
            hub.languageDidChange()
        }
    }
    @Published var shortcut = CaptureShortcut.standard
    @Published var hotStatus: Int32 = -1
    @Published var listening = false
    @Published var heldKeys = ""
    @Published var shortcutProblem = ""
    @Published var authorized = false
    @Published var recording = false
    @Published var login = SMAppService.Status.notRegistered
    @Published var destination = folder
    func refresh() {
        authorized = CGPreflightScreenCaptureAccess()
        login = SMAppService.mainApp.status
        destination = folder
    }
    func setLogin(_ on: Bool) {
        let service = SMAppService.mainApp
        do {
            if on && service.status != .requiresApproval { try service.register() }
            if !on { try service.unregister() }
            if service.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
        } catch { alert(error.localizedDescription) }
        refresh()
    }
    func chooseFolder() {
        guard let window = hub.preferencesWindow else { return }
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.directoryURL = destination
        panel.prompt = tr("选用此文件夹", "Choose Folder")
        panel.beginSheetModal(for: window) { response in
            if response == .OK, let url = panel.url {
                prefs.set(url, forKey: "folder")
                self.destination = url
            }
        }
    }
}

extension Hub {
    func showSettings() {
        guard !inCapture else { return }
        settings.refresh()
        if preferencesWindow == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 842, height: 610),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                             backing: .buffered, defer: false)
            w.title = tr("LightSnap 设置", "LightSnap Settings")
            w.titleVisibility = .hidden
            w.titlebarAppearsTransparent = true
            w.isReleasedWhenClosed = false
            w.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
            let view = NSHostingView(rootView: SettingsView(state: settings))
            view.sizingOptions = []
            w.contentView = view
            w.minSize = CGSize(width: 760, height: 510)
            w.maxSize = CGSize(width: 930, height: 740)
            w.center()
            w.setFrameAutosaveName("LightSnapPreferences")
            preferencesWindow = w
        }
        guard let window = preferencesWindow else { return }
        if window.isMiniaturized { window.deminiaturize(nil) }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }
}

private let blue = Color(red: 0.075, green: 0.41, blue: 0.94)

struct SettingsView: View {
    @ObservedObject var state: SettingsState
    @Environment(\.colorScheme) private var scheme
    @State private var hover: SettingsPage?
    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text(state.page.title).font(.system(size: 24, weight: .bold))
                    Spacer()
                    if state.recording {
                        SwiftUI.Button(tr("停止录制", "Stop Recording")) { hub.movie?.stop(); hub.mic?.stop() }.tint(.red)
                    } else if !state.authorized {
                        SwiftUI.Button(tr("开启录屏权限", "Allow Screen Recording")) { hub.permission() }
                            .buttonStyle(.borderedProminent)
                    } else {
                        Label(tr("更改自动保存", "Changes saved automatically"), systemImage: "checkmark.circle")
                            .font(.system(size: 12)).foregroundStyle(.secondary)
                    }
                }.frame(maxWidth: 648).padding(.horizontal, 31)
                    .frame(maxWidth: .infinity).padding(.top, 35).padding(.bottom, 20)
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        switch state.page {
                        case .capture: CaptureSettings(state: state)
                        case .scroll: ScrollSettings()
                        case .color: ColorSettings()
                        case .video: RecordingSettings(state: state)
                        case .keys: ShortcutSettings(state: state)
                        case .general: GeneralSettings(state: state)
                        }
                    }
                    .frame(maxWidth: 650, alignment: .leading)
                    .padding(.horizontal, 30).padding(.bottom, 28)
                    .frame(maxWidth: .infinity)
                }.id(state.page)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(scheme == .dark ? Color(white: 0.12) : Color(red: 0.967, green: 0.971, blue: 0.982))
        }
        .id(state.language)
        .environment(\.locale, state.language.locale)
        .tint(blue)
        .ignoresSafeArea()
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { event in
            if event.object as? NSWindow === hub.preferencesWindow { state.endShortcutEntry() }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) { event in
            if event.object as? NSWindow === hub.preferencesWindow { state.endShortcutEntry() }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in state.refresh() }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 8) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 42, height: 42)
                Text("LightSnap").font(.system(size: 20, weight: .bold, design: .rounded))
            }.padding(.leading, 1).padding(.bottom, 10)
            SwiftUI.Button { hub.capture("select") } label: {
                HStack(spacing: 6) {
                    Image(systemName: "camera.viewfinder").font(.system(size: 16))
                    Text(tr("开始截图", "Start Capture")).fontWeight(.semibold).lineLimit(1).minimumScaleFactor(0.8)
                    Spacer(minLength: 0)
                    if state.hotStatus == 0 && hub.movie == nil { Text(state.shortcut.title).font(.system(size: 12, weight: .medium)).lineLimit(1).minimumScaleFactor(0.65).opacity(0.9) }
                }.padding(.horizontal, 13).frame(height: 39).foregroundStyle(.white)
                    .background(blue.gradient, in: RoundedRectangle(cornerRadius: 10))
                    .contentShape(Rectangle())
            }.buttonStyle(.plain).padding(.bottom, 12)
            ForEach(SettingsPage.allCases, id: \.self) { page in
                let selected = state.page == page
                SwiftUI.Button { state.page = page } label: {
                    HStack(spacing: 11) {
                        Image(systemName: page.symbol).font(.system(size: 15, weight: .medium)).frame(width: 20)
                        Text(page.title).font(.system(size: 14, weight: selected ? .semibold : .regular))
                        Spacer()
                    }.padding(.horizontal, 12).frame(height: 35)
                        .foregroundStyle(selected ? (scheme == .dark ? Color.cyan : blue) : Color.primary)
                        .background(selected ? blue.opacity(0.13) : Color.primary.opacity(hover == page ? 0.05 : 0),
                                    in: RoundedRectangle(cornerRadius: 9))
                        .contentShape(Rectangle())
                }.buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? [.isSelected] : [])
                    .onHover { over in hover = over ? page : nil }
            }
            Spacer(minLength: 6)
            Divider().padding(.bottom, 6)
            SwiftUI.Button { hub.openImage() } label: {
                Label(tr("编辑图片…", "Edit Image…"), systemImage: "photo").frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }.buttonStyle(.plain).padding(.horizontal, 11).padding(.vertical, 4)
            SwiftUI.Button { NSWorkspace.shared.open(state.destination) } label: {
                Label(tr("打开保存文件夹", "Open Save Folder"), systemImage: "folder").frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }.buttonStyle(.plain).padding(.horizontal, 11).padding(.vertical, 4)
            HStack(spacing: 8) {
                Image(systemName: "globe").foregroundStyle(.secondary).accessibilityHidden(true)
                Picker(tr("语言", "Language"), selection: $state.language) {
                    ForEach(AppLanguage.allCases) { language in
                        Text(language.title).tag(language)
                    }
                }.labelsHidden().pickerStyle(.menu)
            }
            .help(tr("界面语言", "App Language"))
            .padding(.horizontal, 10).padding(.top, 5)
        }
        .padding(.horizontal, 16).padding(.top, 36).padding(.bottom, 14)
        .frame(width: 212)
        .background(scheme == .dark ? Color(white: 0.155) : Color(red: 0.922, green: 0.935, blue: 0.958))
    }
}

private struct GroupBoxView<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content
    @Environment(\.colorScheme) private var scheme
    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            if !title.isEmpty { Text(title).font(.system(size: 14, weight: .semibold)).padding(.leading, 2) }
            VStack(alignment: .leading, spacing: 0) { content }
                .padding(.horizontal, 17).padding(.vertical, 3)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(scheme == .dark ? Color(white: 0.17) : .white, in: RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.primary.opacity(0.075)))
        }
    }
}

private struct SettingRow<Control: View>: View {
    let title: String
    let note: String
    let control: Control
    init(_ title: String, _ note: String = "", @ViewBuilder control: () -> Control) {
        self.title = title
        self.note = note
        self.control = control()
    }
    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 13.5, weight: .medium))
                if !note.isEmpty { Text(note).font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
            }
            Spacer(minLength: 2)
            control.labelsHidden().accessibilityLabel(title)
        }.padding(.vertical, 10).frame(minHeight: 46)
    }
}

private func option(_ title: String, _ value: Binding<Bool>, _ note: String = "") -> some View {
    SettingRow(title, note) { Toggle(title, isOn: value).toggleStyle(.switch).controlSize(.small) }
}

private func keyCap(_ key: String) -> some View {
    Text(key).font(.system(size: 12, weight: .medium, design: .rounded))
        .padding(.horizontal, 7).frame(minWidth: 25, minHeight: 23)
        .background(.primary.opacity(0.052), in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.primary.opacity(0.1)))
}

private func hint(_ symbol: String, _ message: String) -> some View {
    HStack(alignment: .top, spacing: 9) {
        Image(systemName: symbol).foregroundStyle(.tint)
        Text(message).foregroundStyle(.secondary).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
    }.font(.system(size: 12.5)).padding(.horizontal, 3)
}

// A local sample, so the preview never has to read the desktop.
private struct Landscape: View {
    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            ZStack {
                LinearGradient(colors: [Color(red: 0.28, green: 0.57, blue: 0.99), Color(red: 0.65, green: 0.84, blue: 1), Color(red: 1, green: 0.82, blue: 0.69)], startPoint: .top, endPoint: .bottom)
                Circle().fill(Color(red: 1, green: 0.96, blue: 0.81)).frame(width: h * 0.26)
                    .shadow(color: .white.opacity(0.7), radius: 11).position(x: w * 0.68, y: h * 0.33)
                Path { p in
                    p.move(to: .init(x: 0, y: h * 0.62))
                    p.addCurve(to: .init(x: w, y: h * 0.36), control1: .init(x: w * 0.36, y: h * 0.17), control2: .init(x: w * 0.47, y: h))
                    p.addLine(to: .init(x: w, y: h))
                    p.addLine(to: .init(x: 0, y: h))
                }.fill(LinearGradient(colors: [Color(red: 0.46, green: 0.43, blue: 0.91), Color(red: 0.97, green: 0.7, blue: 0.79)], startPoint: .leading, endPoint: .trailing))
                Path { p in
                    p.move(to: .init(x: 0, y: h * 0.88))
                    p.addCurve(to: .init(x: w, y: h * 0.5), control1: .init(x: w * 0.42, y: h * 0.91), control2: .init(x: w * 0.74, y: h * 0.33))
                    p.addLine(to: .init(x: w, y: h))
                    p.addLine(to: .init(x: 0, y: h))
                }.fill(LinearGradient(colors: [.cyan, .blue, .indigo], startPoint: .leading, endPoint: .trailing))
                Path { p in
                    p.move(to: .init(x: 0, y: h * 0.42))
                    p.addCurve(to: .init(x: w, y: h * 0.87), control1: .init(x: w * 0.29, y: h * 0.51), control2: .init(x: w * 0.57, y: h * 1.13))
                    p.addLine(to: .init(x: w, y: h))
                    p.addLine(to: .init(x: 0, y: h))
                }.fill(LinearGradient(colors: [blue, Color(red: 0.1, green: 0.13, blue: 0.55)], startPoint: .topLeading, endPoint: .bottomTrailing))
            }
        }.accessibilityHidden(true)
    }
}

private struct CaptureSettings: View {
    @ObservedObject var state: SettingsState
    @AppStorage("format") var format = "png"
    @AppStorage("half") var half = false
    @AppStorage("round") var rounded = false
    @AppStorage("both") var both = false
    var body: some View {
        GroupBoxView(tr("图片外观", "Image Appearance")) {
            HStack(spacing: 22) {
                VStack(spacing: 10) {
                    Landscape().frame(width: 154, height: 94)
                        .clipShape(RoundedRectangle(cornerRadius: rounded ? 12 : 0))
                        .shadow(color: .black.opacity(rounded ? 0.32 : 0), radius: 6, y: 4)
                    Text("\(tr("示例", "Preview"))  ·  \(format.uppercased())  ·  \(half ? "720 × 450" : "1440 × 900")")
                        .font(.system(size: 11.5, weight: .medium, design: .rounded)).foregroundStyle(.secondary)
                        .lineLimit(1).minimumScaleFactor(0.85).frame(width: 154)
                }.padding(.vertical, 12).accessibilityLabel(tr("截图效果示例", "Screenshot preview"))
                VStack(spacing: 0) {
                    SettingRow(tr("文件格式", "File format")) {
                        Picker(tr("文件格式", "File format"), selection: $format) {
                            ForEach(["png","jpg","heic","tiff","pdf"], id: \.self) { Text($0.uppercased()).tag($0) }
                        }.frame(width: 118)
                    }
                    Divider()
                    SettingRow(tr("保存尺寸", "Image size")) {
                        Picker(tr("保存尺寸", "Image size"), selection: $half) {
                            Text(tr("原始尺寸", "Original")).tag(false)
                            Text(tr("缩小一半", "Half size")).tag(true)
                        }.frame(width: 118)
                    }
                    Divider()
                    option(tr("添加圆角和阴影", "Rounded corners and shadow"), $rounded)
                }
            }.padding(.vertical, 7)
        }
        GroupBoxView(tr("保存方式", "Saving")) {
            SettingRow(tr("保存位置", "Save to"), tr("截图、录屏和录音都保存在这里", "For screenshots and recordings")) {
                HStack(spacing: 9) {
                    SwiftUI.Button { NSWorkspace.shared.open(state.destination) } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "folder.fill").foregroundStyle(.cyan)
                            Text(FileManager.default.displayName(atPath: state.destination.path))
                                .lineLimit(1).truncationMode(.middle)
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain).help(state.destination.path).frame(maxWidth: 130, alignment: .trailing)
                    SwiftUI.Button(tr("更改…", "Change…")) { state.chooseFolder() }
                }
            }
            Divider()
            option(tr("同时复制和保存", "Copy and save together"), $both, both ? tr("回车或空格都会复制图片并保存文件", "Return and Space both copy the image and save a file.") : tr("回车复制到剪贴板，空格保存为文件", "Press Return to copy or Space to save a file."))
        }
        HStack(spacing: 6) {
            keyCap("↩").accessibilityLabel(tr("回车", "Return")); Text(both ? tr("复制并保存", "Copy & Save") : tr("复制", "Copy"))
            Spacer()
            keyCap(tr("空格", "Space")); Text(both ? tr("复制并保存", "Copy & Save") : tr("保存", "Save"))
            Spacer()
            keyCap("⌘ S"); Text(tr("另存为", "Save As"))
            Spacer()
            keyCap("Esc"); Text(tr("取消", "Cancel"))
        }.lineLimit(1).minimumScaleFactor(0.85).padding(.horizontal, 4).foregroundStyle(.secondary)
        hint("cursorarrow.click", tr("移动鼠标可以选中窗口、菜单栏或程序坞。在桌面空白处单击可选中整块屏幕。", "Move the pointer over a window, the menu bar, or the Dock to select it. Click an empty spot on the desktop to select the entire screen."))
    }
}

private struct ScrollSettings: View {
    @AppStorage("scrollPace") var pace = "normal"
    @AppStorage("pinOpacity") var opacity = 100.0
    @AppStorage("pinRound") var rounded = false
    var body: some View {
        GroupBoxView(tr("贴图", "Pinned Images")) {
            HStack(spacing: 22) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10).fill(.primary.opacity(0.05))
                    Landscape().clipShape(RoundedRectangle(cornerRadius: rounded ? 10 : 0))
                        .opacity(opacity / 100).padding(12)
                }.frame(width: 156, height: 108)
                VStack(spacing: 0) {
                    SettingRow(tr("初始不透明度", "Default opacity")) {
                        Text("\(Int(opacity))%").monospacedDigit().foregroundStyle(.secondary)
                    }
                    Slider(value: Binding(get: { opacity }, set: { opacity = $0.rounded() }), in: 10...100).accessibilityLabel(tr("初始不透明度", "Default opacity"))
                        .padding(.bottom, 10)
                    Divider()
                    option(tr("圆角贴图", "Rounded corners"), $rounded)
                }
            }.padding(.vertical, 8)
        }
        hint("pin", tr("框选后按 P 贴图。鼠标移入贴图时，可以点左上角的 × 关闭，或拖动底部滑条单独调节不透明度。", "Press P to pin a selection. Hover over a pin to adjust its opacity with the bottom slider or click × at the top left to close it."))
        GroupBoxView(tr("长截图", "Scrolling Capture")) {
            SettingRow(tr("自动滚动速度", "Auto-scroll speed")) {
                Picker(tr("自动滚动速度", "Auto-scroll speed"), selection: $pace) {
                    Text(tr("慢", "Slow")).tag("slow")
                    Text(tr("标准", "Normal")).tag("normal")
                    Text(tr("快", "Fast")).tag("fast")
                }.pickerStyle(.segmented).frame(width: 195)
            }
            Divider()
            SettingRow(tr("开始长截图", "Start scrolling capture"), tr("在选区内滚动，侧边会显示拼接预览", "Scroll inside the selection to see a live preview on the side.")) { keyCap("S") }
            Divider()
            SettingRow(tr("开始或暂停自动滚动", "Start or pause auto-scroll"), tr("自动滚动需要辅助功能权限，手动滚动随时可用", "Auto-scroll needs Accessibility access. You can always scroll manually.")) { keyCap(tr("再按 S", "S again")) }
        }
    }
}

private struct ColorSettings: View {
    @AppStorage("noHash") var noHash = false
    @AppStorage("colorTemplate") var template = "rgb({rgb})"
    var body: some View {
        let hex = noHash ? "1369F0" : "#1369F0"
        let rgb = "19, 105, 240"
        let example = formattedColor(template, hex: hex, rgb: rgb)
        GroupBoxView(tr("取色预览", "Color Preview")) {
            HStack(spacing: 22) {
                RoundedRectangle(cornerRadius: 12).fill(Color(red: 19/255, green: 105/255, blue: 240/255)).frame(width: 115, height: 115)
                VStack(spacing: 0) {
                    SettingRow("HEX") { Text(hex).monospaced(); keyCap("H / G") }
                    Divider()
                    SettingRow("RGB") { Text(rgb).monospaced(); keyCap("R") }
                    Divider()
                    SettingRow(tr("自定义", "Custom")) { Text(example).monospaced().lineLimit(2); keyCap("Z") }
                }
            }.padding(.vertical, 7)
        }
        GroupBoxView(tr("复制格式", "Copy Format")) {
            option(tr("复制 HEX 时省略 #", "Omit # when copying HEX"), $noHash)
            Divider()
            SettingRow(tr("自定义格式", "Custom format"), tr("按 Z 时使用", "Used with Z")) {
                HStack {
                    TextField("rgb({rgb})", text: $template).textFieldStyle(.roundedBorder).frame(width: 197)
                    Menu(tr("常用格式", "Presets")) {
                        ForEach(["rgb({rgb})", "rgba({rgb}, 1)", "{hex}", "color: {hex}", "{hex} · {rgb}"], id: \.self) { value in
                            SwiftUI.Button(value) { template = value }
                        }
                    }.frame(width: 94)
                }
            }
        }
        hint("eyedropper", tr("开始截图后把鼠标移到想取色的位置，按对应字母就能复制。自定义格式中的 {hex} 和 {rgb} 会自动替换成当前颜色。", "Start a capture, point at a color, then press its shortcut to copy. In custom formats, {hex} and {rgb} stand for the color under the pointer."))
    }
}

private struct RecordingSettings: View {
    @ObservedObject var state: SettingsState
    @AppStorage("fps") var fps = "30"
    @AppStorage("quality") var quality = "原始"
    @AppStorage("audio") var audio = true
    @AppStorage("mic") var mic = false
    @AppStorage("cursor") var cursor = true
    @AppStorage("clicks") var clicks = true
    @AppStorage("gif") var gif = false
    var body: some View {
        GroupBoxView(tr("画面", "Video")) {
            SettingRow(tr("清晰度", "Resolution")) {
                Picker(tr("清晰度", "Resolution"), selection: $quality) {
                    Text(tr("原始", "Original")).tag("原始")
                    Text("1080p").tag("1080p")
                    Text("720p").tag("720p")
                }.pickerStyle(.segmented).frame(width: 224)
            }
            Divider()
            SettingRow(tr("每秒帧数", "Frames per second")) {
                Picker(tr("每秒帧数", "Frames per second"), selection: $fps) {
                    ForEach(["15","24","30","60"], id: \.self) { Text($0).tag($0) }
                }.pickerStyle(.segmented).frame(width: 224)
            }
            Divider()
            option(tr("显示鼠标指针", "Show pointer"), $cursor)
            Divider()
            option(tr("突出显示鼠标点击", "Highlight clicks"), $clicks)
            Divider()
            option(tr("额外保存为 GIF", "Also save a GIF"), $gif, tr("保留 MP4 原片，导出 GIF 需要安装 ffmpeg", "Keeps the original MP4. GIF export requires ffmpeg."))
        }
        GroupBoxView(tr("录屏时的声音", "Audio for Screen Recordings")) {
            option(tr("录制系统声音", "Record system audio"), $audio)
            Divider()
            option(tr("使用麦克风", "Use microphone"), $mic)
        }
        HStack {
            SwiftUI.Button(tr("录制全屏", "Record Full Screen")) { hub.capture("movie") }
            SwiftUI.Button(tr("仅录系统声音", "System Audio Only")) { hub.capture("sound") }
            SwiftUI.Button(tr("仅录麦克风", "Microphone Only")) { Microphone.start() }
        }.disabled(state.recording)
        hint("video", tr("要录制部分屏幕，先框选再点摄像机。录屏时可用截图快捷键停止，单独录音可从菜单栏停止。", "To record part of the screen, select an area and click the video camera. Use the capture shortcut to stop screen recording. Stop audio recordings from the menu bar."))
    }
}

private struct ShortcutSettings: View {
    @ObservedObject var state: SettingsState
    @State private var shortcuts = Tool.allCases.map(\.key)
    private func editKey(_ tool: Tool) -> some View {
        let (icon, name, letter) = tool.info
        return HStack(spacing: 8) {
            Image(systemName: icon).frame(width: 18).foregroundStyle(.secondary)
            Text(name)
            Spacer(minLength: 0)
            Menu(shortcuts[tool.rawValue]) {
                ForEach(Array("ABCDEFGHIJKLMNQRTUVWXYZ").map(String.init), id: \.self) { key in
                    let used = shortcuts.contains(key) && shortcuts[tool.rawValue] != key
                    SwiftUI.Button(key) {
                        guard !used else { return }
                        prefs.set(key, forKey: "tool." + letter)
                        shortcuts[tool.rawValue] = key
                    }.disabled(used)
                }
            }.frame(width: 61).accessibilityLabel(tr("\(name)快捷键", "\(name) shortcut"))
        }.frame(height: 35)
    }
    var body: some View {
        GroupBoxView(tr("常用快捷键", "Common Shortcuts")) {
            CaptureShortcutRow(state: state)
            Divider()
            HStack(spacing: 7) {
                keyCap("S"); Text(tr("长截图", "Scroll")); Spacer()
                keyCap("P"); Text(tr("贴图", "Pin")); Spacer()
                keyCap("O"); Text(tr("识别文字", "Read Text")); Spacer()
                keyCap("Esc"); Text(tr("退出截图", "Cancel"))
            }.padding(.vertical, 11)
        }
        GroupBoxView(tr("标注工具", "Annotation Tools")) {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 35), GridItem(.flexible())], spacing: 2) {
                ForEach(Tool.allCases, id: \.rawValue) { tool in editKey(tool) }
            }.padding(.vertical, 6)
            Divider()
            SettingRow(tr("点字母即可修改", "Click a letter to change it"), tr("已经分配的按键会显示为灰色", "Assigned keys are dimmed.")) {
                SwiftUI.Button(tr("恢复默认", "Reset")) {
                    for tool in Tool.allCases { prefs.removeObject(forKey:"tool." + tool.info.2) }
                    shortcuts = Tool.allCases.map(\.key)
                }.disabled(shortcuts == Tool.allCases.map { $0.info.2 })
            }
        }
    }
}

private struct GeneralSettings: View {
    @ObservedObject var state: SettingsState
    var body: some View {
        GroupBoxView(tr("启动", "Startup")) {
            option(tr("登录时启动 LightSnap", "Open LightSnap at login"), Binding(get: { state.login == .enabled }, set: state.setLogin),
                   state.login == .requiresApproval ? tr("需要在系统设置中允许登录项", "Allow LightSnap in Login Items in System Settings.") : tr("关闭设置窗口后仍可使用全局截图快捷键", "The capture shortcut still works when you close Settings."))
        }
        GroupBoxView(tr("运行状态", "Status")) {
            SettingRow(tr("屏幕录制权限", "Screen recording access"), state.authorized ? tr("已允许截图和录屏", "Screenshots and screen recording are allowed.") : tr("在系统设置中允许 LightSnap 读取屏幕", "Allow LightSnap to capture your screen in System Settings.")) {
                if state.authorized {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                    Text(tr("已开启", "Enabled")).foregroundStyle(.secondary)
                } else {
                    SwiftUI.Button(tr("前往系统设置", "Open System Settings")) { hub.permission() }
                }
            }
            Divider()
            SettingRow(tr("截图快捷键", "Capture shortcut"), state.hotStatus == 0 ? tr("随时按 \(state.shortcut.title) 开始截图", "Press \(state.shortcut.title) anytime to start a capture.") : tr("请在「快捷键」中更换组合或重试", "Choose a new shortcut or try again in Shortcuts.")) {
                Image(systemName: state.hotStatus == 0 ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .foregroundStyle(state.hotStatus == 0 ? .green : .orange)
                Text(state.hotStatus == 0 ? tr("已就绪", "Ready") : tr("快捷键冲突", "Shortcut conflict")).foregroundStyle(.secondary)
            }
        }
        GroupBoxView(tr("关于", "About")) {
            SettingRow("LightSnap " + (Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? ""), tr("开源软件 · MIT 许可", "Open source · MIT License")) {
                HStack {
                    SwiftUI.Button(tr("使用说明", "Help")) { hub.showHelp() }
                    SwiftUI.Button(tr("退出 LightSnap", "Quit LightSnap")) { NSApp.terminate(nil) }.disabled(state.recording)
                }
            }
        }
        hint("gearshape", tr("设置改动自动保存。再次从「应用程序」或 Spotlight 打开 LightSnap，就能回到这里。", "Changes are saved automatically. Open LightSnap from Applications or Spotlight to return to Settings."))
    }
}

private struct CaptureShortcutRow: View {
    @ObservedObject var state: SettingsState
    @State private var showChooser = false
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 9) {
                Text(tr("开始截图", "Start Capture")).font(.system(size: 13.5, weight: .medium))
                Spacer()
                SwiftUI.Button {
                    if state.listening { state.endShortcutEntry(); state.shortcutProblem = "" }
                    else { state.beginShortcutEntry() }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: state.listening ? "keyboard" : "pencil")
                        Text(state.listening ? (state.heldKeys.isEmpty ? tr("按下组合键…", "Press keys…") : state.heldKeys + " …") : state.shortcut.title)
                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                    }.padding(.horizontal, 10).frame(minWidth: 110, minHeight: 30)
                        .foregroundStyle(state.listening ? .white : blue)
                        .background(state.listening ? blue : blue.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
                        .contentShape(Rectangle())
                }.buttonStyle(.plain)
                    .accessibilityLabel(state.listening ? tr("取消录入", "Cancel shortcut entry") : tr("录入截图快捷键", "Set capture shortcut"))
                    .accessibilityValue(state.shortcut.title)
                if state.listening {
                    SwiftUI.Button(tr("取消", "Cancel")) { state.endShortcutEntry(); state.shortcutProblem = "" }
                } else {
                    SwiftUI.Button(tr("手动选择", "Choose…")) { showChooser = true }
                        .popover(isPresented: $showChooser) {
                            ShortcutChooser(current: state.shortcut) { key in
                                showChooser = false
                                hub.applyShortcut(key)
                            }
                        }
                    SwiftUI.Button(tr("恢复默认", "Reset")) { hub.applyShortcut(.standard) }
                        .disabled(state.shortcut == .standard && state.hotStatus == 0)
                        .help(tr("恢复为 ", "Reset to ") + CaptureShortcut.standard.title)
                }
            }
            if !state.shortcutProblem.isEmpty {
                Label(state.shortcutProblem, systemImage: "exclamationmark.triangle")
                    .font(.system(size: 12)).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            } else {
                Text(state.listening ? tr("按下新组合即可保存。按 Esc 取消。", "Press a new shortcut to save it. Press Esc to cancel.") : tr("点击蓝色组合键直接录入。录屏时，按同一组合键停止录制。", "Click the blue shortcut to change it. Use the same shortcut to stop screen recording."))
                    .font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }.padding(.vertical, 10)
    }
}

private struct ShortcutChooser: View {
    @Environment(\.dismiss) private var dismiss
    @State private var mask: UInt32
    @State private var code: UInt32
    let apply: (CaptureShortcut) -> Void
    let keys: [UInt32]
    init(current: CaptureShortcut, apply: @escaping (CaptureShortcut) -> Void) {
        _mask = State(initialValue: current.modifiers)
        _code = State(initialValue: current.code)
        self.apply = apply
        keys = (0...127).compactMap { n -> (UInt32,String)? in
            CaptureShortcut.keyName(UInt32(n)).map { (UInt32(n),$0) }
        }.sorted { $0.1.localizedStandardCompare($1.1) == .orderedAscending }.map { $0.0 }
    }
    private var proposed: CaptureShortcut { CaptureShortcut(code: code, modifiers: mask) }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(tr("选择截图快捷键", "Choose a Capture Shortcut")).font(.headline)
            HStack(spacing: 6) {
                ForEach(CaptureShortcut.flags.indices, id: \.self) { i in
                    let flag = CaptureShortcut.flags[i]
                    Toggle(flag.2, isOn: Binding(
                        get: { mask & flag.1 != 0 },
                        set: { if $0 { mask |= flag.1 } else { mask &= ~flag.1 } }))
                        .toggleStyle(.button).font(.system(size: 15)).help(["Control","Option","Shift","Command"][i])
                }
                Text("+").foregroundStyle(.secondary)
                Picker(tr("主键", "Key"), selection: $code) {
                    ForEach(keys, id: \.self) { key in Text(CaptureShortcut.keyName(key) ?? "").tag(key) }
                }.labelsHidden().frame(width: 84)
            }
            if !proposed.isValid {
                Text(tr("请搭配 ⌘、⌥ 或 ⌃，或单独选择功能键。", "Include ⌘, ⌥, or ⌃, or use a function key on its own.")).font(.caption).foregroundStyle(.secondary)
            } else {
                Text(tr("新快捷键  ", "New shortcut  ") + proposed.title).foregroundStyle(.secondary)
            }
            HStack {
                Spacer()
                SwiftUI.Button(tr("取消", "Cancel")) { dismiss() }.keyboardShortcut(.cancelAction)
                SwiftUI.Button(tr("使用", "Apply")) { apply(proposed) }.keyboardShortcut(.defaultAction).disabled(!proposed.isValid)
            }
        }.padding(18).frame(width: 350)
    }
}
