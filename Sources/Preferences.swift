import SwiftUI
import ServiceManagement

enum SettingsPage: String, CaseIterable {
    case capture = "截图与保存", scroll = "长截图与贴图", color = "取色", video = "录屏与录音", keys = "快捷键", general = "通用"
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
        panel.prompt = "选用此文件夹"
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
            w.title = "LightSnap 设置"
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
                    Text(state.page.rawValue).font(.system(size: 24, weight: .bold))
                    Spacer()
                    if state.recording {
                        SwiftUI.Button("停止录制") { hub.movie?.stop(); hub.mic?.stop() }.tint(.red)
                    } else if !state.authorized {
                        SwiftUI.Button("开启录屏权限") { hub.permission() }
                            .buttonStyle(.borderedProminent)
                    } else {
                        Label("更改自动保存", systemImage: "checkmark.circle")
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
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 42, height: 42)
                Text("LightSnap").font(.system(size: 20, weight: .bold, design: .rounded))
            }.padding(.leading, 1).padding(.bottom, 14)
            SwiftUI.Button { hub.capture("select") } label: {
                HStack(spacing: 6) {
                    Image(systemName: "camera.viewfinder").font(.system(size: 16))
                    Text("开始截图").fontWeight(.semibold).fixedSize()
                    Spacer()
                    if state.hotStatus == 0 && hub.movie == nil { Text(state.shortcut.title).font(.system(size: 12, weight: .medium)).lineLimit(1).minimumScaleFactor(0.65).opacity(0.9) }
                }.padding(.horizontal, 13).frame(height: 39).foregroundStyle(.white)
                    .background(blue.gradient, in: RoundedRectangle(cornerRadius: 10))
                    .contentShape(Rectangle())
            }.buttonStyle(.plain).padding(.bottom, 17)
            ForEach(SettingsPage.allCases, id: \.self) { page in
                let selected = state.page == page
                SwiftUI.Button { state.page = page } label: {
                    HStack(spacing: 11) {
                        Image(systemName: page.symbol).font(.system(size: 15, weight: .medium)).frame(width: 20)
                        Text(page.rawValue).font(.system(size: 14, weight: selected ? .semibold : .regular))
                        Spacer()
                    }.padding(.horizontal, 12).frame(height: 37)
                        .foregroundStyle(selected ? (scheme == .dark ? Color.cyan : blue) : Color.primary)
                        .background(selected ? blue.opacity(0.13) : Color.primary.opacity(hover == page ? 0.05 : 0),
                                    in: RoundedRectangle(cornerRadius: 9))
                        .contentShape(Rectangle())
                }.buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? [.isSelected] : [])
                    .onHover { over in hover = over ? page : nil }
            }
            Spacer(minLength: 10)
            Divider().padding(.bottom, 7)
            SwiftUI.Button { hub.openImage() } label: {
                Label("编辑图片…", systemImage: "photo").frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }.buttonStyle(.plain).padding(.horizontal, 11).padding(.vertical, 4)
            SwiftUI.Button { NSWorkspace.shared.open(state.destination) } label: {
                Label("打开保存文件夹", systemImage: "folder").frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }.buttonStyle(.plain).padding(.horizontal, 11).padding(.vertical, 4)
        }
        .padding(.horizontal, 16).padding(.top, 40).padding(.bottom, 20)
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
        GroupBoxView("图片外观") {
            HStack(spacing: 22) {
                VStack(spacing: 10) {
                    Landscape().frame(width: 154, height: 94)
                        .clipShape(RoundedRectangle(cornerRadius: rounded ? 12 : 0))
                        .shadow(color: .black.opacity(rounded ? 0.32 : 0), radius: 6, y: 4)
                    Text("示例  ·  \(format.uppercased())  ·  \(half ? "720 × 450" : "1440 × 900")")
                        .font(.system(size: 11.5, weight: .medium, design: .rounded)).foregroundStyle(.secondary)
                }.padding(.vertical, 12).accessibilityLabel("截图效果示例")
                VStack(spacing: 0) {
                    SettingRow("文件格式") {
                        Picker("文件格式", selection: $format) {
                            ForEach(["png","jpg","heic","tiff","pdf"], id: \.self) { Text($0.uppercased()).tag($0) }
                        }.frame(width: 118)
                    }
                    Divider()
                    SettingRow("保存尺寸") {
                        Picker("保存尺寸", selection: $half) {
                            Text("原始尺寸").tag(false)
                            Text("缩小一半").tag(true)
                        }.frame(width: 118)
                    }
                    Divider()
                    option("添加圆角和阴影", $rounded)
                }
            }.padding(.vertical, 7)
        }
        GroupBoxView("保存方式") {
            SettingRow("保存位置", "截图、录屏和录音都保存在这里") {
                HStack(spacing: 9) {
                    SwiftUI.Button { NSWorkspace.shared.open(state.destination) } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "folder.fill").foregroundStyle(.cyan)
                            Text(FileManager.default.displayName(atPath: state.destination.path))
                                .lineLimit(1).truncationMode(.middle)
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain).help(state.destination.path).frame(maxWidth: 130, alignment: .trailing)
                    SwiftUI.Button("更改…") { state.chooseFolder() }
                }
            }
            Divider()
            option("同时复制和保存", $both, both ? "回车或空格都会复制图片并保存文件" : "回车复制到剪贴板，空格保存为文件")
        }
        HStack(spacing: 8) {
            keyCap("↩").accessibilityLabel("回车"); Text(both ? "复制并保存" : "复制")
            Spacer()
            keyCap("空格"); Text(both ? "复制并保存" : "保存")
            Spacer()
            keyCap("⌘ S"); Text("另存为")
            Spacer()
            keyCap("Esc"); Text("取消")
        }.padding(.horizontal, 4).foregroundStyle(.secondary)
        hint("cursorarrow.click", "移动鼠标可以选中窗口、菜单栏或程序坞。在桌面空白处单击可选中整块屏幕。")
    }
}

private struct ScrollSettings: View {
    @AppStorage("scrollPace") var pace = "normal"
    @AppStorage("pinOpacity") var opacity = 100.0
    @AppStorage("pinRound") var rounded = false
    var body: some View {
        GroupBoxView("贴图") {
            HStack(spacing: 22) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10).fill(.primary.opacity(0.05))
                    Landscape().clipShape(RoundedRectangle(cornerRadius: rounded ? 10 : 0))
                        .opacity(opacity / 100).padding(12)
                }.frame(width: 156, height: 108)
                VStack(spacing: 0) {
                    SettingRow("初始不透明度") {
                        Text("\(Int(opacity))%").monospacedDigit().foregroundStyle(.secondary)
                    }
                    Slider(value: Binding(get: { opacity }, set: { opacity = $0.rounded() }), in: 10...100).accessibilityLabel("初始不透明度")
                        .padding(.bottom, 10)
                    Divider()
                    option("圆角贴图", $rounded)
                }
            }.padding(.vertical, 8)
        }
        hint("pin", "框选后按 P 贴图。鼠标移入贴图时，可以点左上角的 × 关闭，或拖动底部滑条单独调节不透明度。")
        GroupBoxView("长截图") {
            SettingRow("自动滚动速度") {
                Picker("自动滚动速度", selection: $pace) {
                    Text("慢").tag("slow")
                    Text("标准").tag("normal")
                    Text("快").tag("fast")
                }.pickerStyle(.segmented).frame(width: 195)
            }
            Divider()
            SettingRow("开始长截图", "在选区内滚动，侧边会显示拼接预览") { keyCap("S") }
            Divider()
            SettingRow("开始或暂停自动滚动", "自动滚动需要辅助功能权限，手动滚动随时可用") { keyCap("再按 S") }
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
        GroupBoxView("取色预览") {
            HStack(spacing: 22) {
                RoundedRectangle(cornerRadius: 12).fill(Color(red: 19/255, green: 105/255, blue: 240/255)).frame(width: 115, height: 115)
                VStack(spacing: 0) {
                    SettingRow("HEX") { Text(hex).monospaced(); keyCap("H / G") }
                    Divider()
                    SettingRow("RGB") { Text(rgb).monospaced(); keyCap("R") }
                    Divider()
                    SettingRow("自定义") { Text(example).monospaced().lineLimit(2); keyCap("Z") }
                }
            }.padding(.vertical, 7)
        }
        GroupBoxView("复制格式") {
            option("复制 HEX 时省略 #", $noHash)
            Divider()
            SettingRow("自定义格式", "按 Z 时使用") {
                HStack {
                    TextField("rgb({rgb})", text: $template).textFieldStyle(.roundedBorder).frame(width: 197)
                    Menu("常用格式") {
                        ForEach(["rgb({rgb})", "rgba({rgb}, 1)", "{hex}", "color: {hex}", "{hex} · {rgb}"], id: \.self) { value in
                            SwiftUI.Button(value) { template = value }
                        }
                    }.frame(width: 94)
                }
            }
        }
        hint("eyedropper", "开始截图后把鼠标移到想取色的位置，按对应字母就能复制。自定义格式中的 {hex} 和 {rgb} 会自动替换成当前颜色。")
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
        GroupBoxView("画面") {
            SettingRow("清晰度") {
                Picker("清晰度", selection: $quality) {
                    ForEach(["原始","1080p","720p"], id: \.self) { Text($0).tag($0) }
                }.pickerStyle(.segmented).frame(width: 224)
            }
            Divider()
            SettingRow("每秒帧数") {
                Picker("每秒帧数", selection: $fps) {
                    ForEach(["15","24","30","60"], id: \.self) { Text($0).tag($0) }
                }.pickerStyle(.segmented).frame(width: 224)
            }
            Divider()
            option("显示鼠标指针", $cursor)
            Divider()
            option("突出显示鼠标点击", $clicks)
            Divider()
            option("额外保存为 GIF", $gif, "保留 MP4 原片，导出 GIF 需要安装 ffmpeg")
        }
        GroupBoxView("录屏时的声音") {
            option("录制系统声音", $audio)
            Divider()
            option("使用麦克风", $mic)
        }
        HStack {
            SwiftUI.Button("录制全屏") { hub.capture("movie") }
            SwiftUI.Button("仅录系统声音") { hub.capture("sound") }
            SwiftUI.Button("仅录麦克风") { Microphone.start() }
        }.disabled(state.recording)
        hint("video", "要录制部分屏幕，先框选再点摄像机。录屏时可用截图快捷键停止，单独录音可从菜单栏停止。")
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
            }.frame(width: 61).accessibilityLabel("\(name)快捷键")
        }.frame(height: 35)
    }
    var body: some View {
        GroupBoxView("常用快捷键") {
            CaptureShortcutRow(state: state)
            Divider()
            HStack(spacing: 7) {
                keyCap("S"); Text("长截图"); Spacer()
                keyCap("P"); Text("贴图"); Spacer()
                keyCap("O"); Text("识别文字"); Spacer()
                keyCap("Esc"); Text("退出截图")
            }.padding(.vertical, 11)
        }
        GroupBoxView("标注工具") {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 35), GridItem(.flexible())], spacing: 2) {
                ForEach(Tool.allCases, id: \.rawValue) { tool in editKey(tool) }
            }.padding(.vertical, 6)
            Divider()
            SettingRow("点字母即可修改", "已经分配的按键会显示为灰色") {
                SwiftUI.Button("恢复默认") {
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
        GroupBoxView("启动") {
            option("登录时启动 LightSnap", Binding(get: { state.login == .enabled }, set: state.setLogin),
                   state.login == .requiresApproval ? "需要在系统设置中允许登录项" : "关闭设置窗口后仍可使用全局截图快捷键")
        }
        GroupBoxView("运行状态") {
            SettingRow("屏幕录制权限", state.authorized ? "已允许截图和录屏" : "在系统设置中允许 LightSnap 读取屏幕") {
                if state.authorized {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                    Text("已开启").foregroundStyle(.secondary)
                } else {
                    SwiftUI.Button("前往系统设置") { hub.permission() }
                }
            }
            Divider()
            SettingRow("截图快捷键", state.hotStatus == 0 ? "随时按 \(state.shortcut.title) 开始截图" : "请在「快捷键」中更换组合或重试") {
                Image(systemName: state.hotStatus == 0 ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .foregroundStyle(state.hotStatus == 0 ? .green : .orange)
                Text(state.hotStatus == 0 ? "已就绪" : "快捷键冲突").foregroundStyle(.secondary)
            }
        }
        GroupBoxView("关于") {
            SettingRow("LightSnap " + (Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? ""), "开源软件 · MIT 许可") {
                HStack {
                    SwiftUI.Button("使用说明") { hub.showHelp() }
                    SwiftUI.Button("退出 LightSnap") { NSApp.terminate(nil) }.disabled(state.recording)
                }
            }
        }
        hint("gearshape", "设置改动自动保存。再次从「应用程序」或 Spotlight 打开 LightSnap，就能回到这里。")
    }
}

private struct CaptureShortcutRow: View {
    @ObservedObject var state: SettingsState
    @State private var showChooser = false
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 9) {
                Text("开始截图").font(.system(size: 13.5, weight: .medium))
                Spacer()
                SwiftUI.Button {
                    if state.listening { state.endShortcutEntry(); state.shortcutProblem = "" }
                    else { state.beginShortcutEntry() }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: state.listening ? "keyboard" : "pencil")
                        Text(state.listening ? (state.heldKeys.isEmpty ? "按下组合键…" : state.heldKeys + " …") : state.shortcut.title)
                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                    }.padding(.horizontal, 10).frame(minWidth: 110, minHeight: 30)
                        .foregroundStyle(state.listening ? .white : blue)
                        .background(state.listening ? blue : blue.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
                        .contentShape(Rectangle())
                }.buttonStyle(.plain)
                    .accessibilityLabel(state.listening ? "取消录入" : "录入截图快捷键")
                    .accessibilityValue(state.shortcut.title)
                if state.listening {
                    SwiftUI.Button("取消") { state.endShortcutEntry(); state.shortcutProblem = "" }
                } else {
                    SwiftUI.Button("手动选择") { showChooser = true }
                        .popover(isPresented: $showChooser) {
                            ShortcutChooser(current: state.shortcut) { key in
                                showChooser = false
                                hub.applyShortcut(key)
                            }
                        }
                    SwiftUI.Button("恢复默认") { hub.applyShortcut(.standard) }
                        .disabled(state.shortcut == .standard && state.hotStatus == 0)
                        .help("恢复为 " + CaptureShortcut.standard.title)
                }
            }
            if !state.shortcutProblem.isEmpty {
                Label(state.shortcutProblem, systemImage: "exclamationmark.triangle")
                    .font(.system(size: 12)).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            } else {
                Text(state.listening ? "按下新组合即可保存。按 Esc 取消。" : "点击蓝色组合键直接录入。录屏时，按同一组合键停止录制。")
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
            Text("选择截图快捷键").font(.headline)
            HStack(spacing: 6) {
                ForEach(CaptureShortcut.flags.indices, id: \.self) { i in
                    let flag = CaptureShortcut.flags[i]
                    Toggle(flag.2, isOn: Binding(
                        get: { mask & flag.1 != 0 },
                        set: { if $0 { mask |= flag.1 } else { mask &= ~flag.1 } }))
                        .toggleStyle(.button).font(.system(size: 15)).help(["Control","Option","Shift","Command"][i])
                }
                Text("+").foregroundStyle(.secondary)
                Picker("主键", selection: $code) {
                    ForEach(keys, id: \.self) { key in Text(CaptureShortcut.keyName(key) ?? "").tag(key) }
                }.labelsHidden().frame(width: 84)
            }
            if !proposed.isValid {
                Text("请搭配 ⌘、⌥ 或 ⌃，或单独选择功能键。").font(.caption).foregroundStyle(.secondary)
            } else {
                Text("新快捷键  " + proposed.title).foregroundStyle(.secondary)
            }
            HStack {
                Spacer()
                SwiftUI.Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                SwiftUI.Button("使用") { apply(proposed) }.keyboardShortcut(.defaultAction).disabled(!proposed.isValid)
            }
        }.padding(18).frame(width: 322)
    }
}
