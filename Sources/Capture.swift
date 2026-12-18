import Cocoa
import Carbon
import ScreenCaptureKit

let captureSignature: OSType = 0x4C534E50
private let escapeSignature: OSType = 0x4C534553

extension Hub {
    func setupHotKeys() {
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                 eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var key = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                           EventParamType(typeEventHotKeyID), nil,
                                           MemoryLayout<EventHotKeyID>.size, nil, &key)
            guard status == noErr else { return OSStatus(eventNotHandledErr) }
            if key.signature == captureSignature && key.id == hub.binding.id {
                hub.handleCaptureShortcut()
            } else if key.signature == escapeSignature && hub.inCapture {
                hub.cancel()
            } else { return OSStatus(eventNotHandledErr) }
            return noErr
        }, 1, &type, nil, nil)
        applyShortcut(CaptureShortcut.load(from: prefs), atLaunch: true)
        // Also cover key equivalents, toolbar buttons, field editors and modified Escape.
        localKeys = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { event in
            if hub.consumeShortcutEntry(event) { return nil }
            if event.keyCode == UInt16(kVK_Escape), hub.inCapture {
                hub.cancel()
                return nil
            }
            return event
        }
    }

    func armEscape() {
        guard escapeKey == nil else { return }
        RegisterEventHotKey(UInt32(kVK_Escape), 0,
                            EventHotKeyID(signature: escapeSignature, id: 1),
                            GetApplicationEventTarget(), 0, &escapeKey)
    }

    func releaseEscape() {
        if let key = escapeKey { UnregisterEventHotKey(key) }
        escapeKey = nil
    }
}

extension NSScreen {
    var captureID: CGDirectDisplayID? {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }
}

private struct CaptureTarget {
    let display: SCDisplay
    let screen: NSScreen
    let bounds: CGRect
    let scale: CGFloat

    init(_ screen: NSScreen, _ display: SCDisplay) {
        self.screen = screen
        self.display = display
        bounds = CGRect(origin: .zero, size: screen.frame.size)
        scale = screen.backingScaleFactor
    }

    func snapshot() async throws -> CGImage {
        let filter = SCContentFilter(display: display, excludingWindows: [])
        filter.includeMenuBar = true
        let c = configuration(display, bounds, scale)
        return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: c)
    }
}

extension Hub {
    func capture(_ mode: String, immediate: Bool = false) {
        guard !inCapture else { return }
        settings.endShortcutEntry()
        guard CGPreflightScreenCaptureAccess() else {
            permission()
            return
        }
        let hideSettings = preferencesWindow?.isVisible == true && preferencesWindow?.isMiniaturized == false
        if hideSettings { preferencesWindow?.orderOut(nil) }
        previous = NSWorkspace.shared.frontmostApplication
        let start = screen
        armEscape()
        captureTask = Task { @MainActor in
            do {
                // Give AppKit time to remove our menu or settings from the captured frame.
                if !immediate || hideSettings { try await Task.sleep(nanoseconds: 90_000_000) }
                try Task.checkCancellation()
                let list = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
                try Task.checkCancellation()
                let screens = mode == "select" ? NSScreen.screens : [start]
                let targets = screens.compactMap { screen -> CaptureTarget? in
                    guard let id = screen.captureID,
                          let display = list.displays.first(where: { $0.displayID == id }) else { return nil }
                    return CaptureTarget(screen, display)
                }
                guard let first = targets.first else { throw CocoaError(.featureUnsupported) }
                if mode == "movie" || mode == "sound" {
                    captureTask = nil
                    releaseEscape()
                    record(first.display, first.bounds, first.scale, mode == "sound")
                    return
                }
                // Freeze all connected screens before ordering any overlays, so none can
                // capture another panel. Complete in parallel on mixed Retina/1x setups.
                let displays = targets.map { $0.display }
                async let dockTask = DesktopTargets.dockRects(list.windows, displays: displays)
                let frames = try await withThrowingTaskGroup(of: (Int, CGImage).self) { group in
                    for (index, target) in targets.enumerated() {
                        group.addTask { (index, try await target.snapshot()) }
                    }
                    var images = [Int:CGImage]()
                    for try await (index, image) in group { images[index] = image }
                    return images
                }
                let docks = await dockTask
                try Task.checkCancellation()
                let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                    as? [[String:Any]] ?? []
                let order = windows.compactMap { $0[kCGWindowNumber as String] as? UInt32 }
                let available = list.windows.filter {
                    $0.windowLayer == 0 && $0.isOnScreen && $0.frame.width > 32 && $0.frame.height > 32
                }
                let wins = order.compactMap { id in available.first { $0.windowID == id } }
                let canvases = targets.enumerated().compactMap { index, target -> Canvas? in
                    guard let image = frames[index] else { return nil }
                    let canvas = Canvas(frame: target.bounds)
                    canvas.display = target.display
                    canvas.screen = target.screen
                    canvas.image = image
                    canvas.surface = target.bounds
                    let top = target.screen.frame.maxY - target.screen.visibleFrame.maxY
                    canvas.desktop = DesktopTargets(
                        menu: DesktopTargets.menuRect(display: target.display.frame, windows: windows, inset: top),
                        dock: docks[target.display.displayID])
                    for window in wins {
                        let f = window.frame, d = target.display.frame
                        let local = CGRect(x: f.minX - d.minX, y: d.maxY - f.maxY,
                                           width: f.width, height: f.height).intersection(target.bounds)
                        if !local.isEmpty { canvas.candidates.append((local, window)) }
                    }
                    return canvas
                }
                let point = NSEvent.mouseLocation
                guard let current = canvases.first(where: { $0.screen.frame.contains(point) }) ?? canvases.first
                else { throw CocoaError(.featureUnsupported) }
                current.pointer = current.screen.convertToLocal(point)
                captureTask = nil
                switch mode {
                case "full": current.selection = current.bounds
                case "shell": edit(decorate(current.image, true), current.screen); return
                case "window":
                    if let window = current.hit?.1 { combine([window], current.screen); return }
                    current.selection = current.automatic.rect
                case "last":
                    if let value = prefs.string(forKey: "lastRect") {
                        let r = NSRectFromString(value).intersection(current.bounds)
                        if !r.isEmpty { current.selection = r }
                    }
                default: break
                }
                present(canvases, active: current)
            } catch {
                // A cancelled ScreenCaptureKit call can finish after the next session starts.
                if Task.isCancelled { return }
                cancel()
                alert(tr("无法截取屏幕。请确认已允许 LightSnap 录制屏幕。",
                         "Screen capture failed. Check that LightSnap has Screen Recording permission.")
                      + "\n" + error.localizedDescription)
            }
        }
    }

    func present(_ canvases: [Canvas], active current: Canvas) {
        hidePanels()
        armEscape()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0
            context.allowsImplicitAnimation = false
            for canvas in canvases {
                let p = makePanel(canvas.screen.frame)
                canvas.active = canvas === current
                p.contentView = canvas
                p.initialFirstResponder = canvas
                canvas.refresh()
                p.display()
                panels.append(p)
                if canvas.active { panelWindow = p }
            }
            for p in panels where p !== panelWindow { p.orderFrontRegardless() }
            panelWindow?.makeKeyAndOrderFront(nil)
            panelWindow?.makeFirstResponder(current)
        }
        NSCursor.crosshair.set()
        if panels.count > 1 {
            // A non-key panel can miss mouseMoved while crossing displays. Only sample
            // screen position during selection, and never move focus during a drag.
            let timer = Timer(timeInterval: 1.0/60, repeats: true) { [weak self] _ in
                self?.followPointer()
            }
            RunLoop.main.add(timer, forMode: .common)
            followTimer = timer
        }
        diagnostic("overlay")
    }

    func followPointer() {
        guard let current = panelWindow?.contentView as? Canvas, current.action.isEmpty,
              current.selection.isEmpty, current.group.isEmpty else { return }
        let point = NSEvent.mouseLocation
        if current.screen.frame.contains(point) {
            let local = current.screen.convertToLocal(point)
            if current.pointer != local {
                current.pointer = local
                current.needsDisplay = true
            }
        } else if let other = panels.first(where: { $0.frame.contains(point) })?.contentView as? Canvas {
            focus(other)
        }
    }

    @discardableResult
    func focus(_ canvas: Canvas, clicked: Bool = false) -> Bool {
        guard let win = canvas.window as? KeyPanel, panels.contains(win),
              let old = panelWindow?.contentView as? Canvas, old.action.isEmpty else { return false }
        if canvas === old { return true }
        if !old.selection.isEmpty || !old.group.isEmpty {
            guard clicked else { return false }
            old.commit()
            old.selection = .zero
            old.marks = []; old.undo = []; old.redo = []; old.group = []; old.tool = .move
            old.refresh()
        }
        old.active = false
        old.needsDisplay = true
        canvas.active = true
        canvas.pointer = canvas.screen.convertToLocal(NSEvent.mouseLocation)
        canvas.needsDisplay = true
        panelWindow = win
        win.makeKeyAndOrderFront(nil)
        win.makeFirstResponder(canvas)
        NSCursor.crosshair.set()
        diagnostic("overlay")
        return true
    }

    func hidePanels() {
        followTimer?.invalidate()
        followTimer = nil
        panelWindow = nil
        for p in panels {
            (p.contentView as? Canvas)?.discardWindow()
            p.orderOut(nil)
        }
        panels.removeAll()
    }

    func edit(_ img: CGImage, _ screen: NSScreen) {
        preferencesWindow?.orderOut(nil)
        let canvas = Canvas(frame: CGRect(origin: .zero, size: screen.frame.size))
        canvas.image = img
        canvas.screen = screen
        canvas.editing = true
        let safe = canvas.safe
        let k = min((safe.width - 56) / CGFloat(img.width), (safe.height - 150) / CGFloat(img.height), 1)
        let w = CGFloat(img.width) * k, h = CGFloat(img.height) * k
        canvas.surface = CGRect(x: safe.midX - w/2, y: safe.midY + 48 - h/2, width: w, height: h)
        canvas.fit = canvas.surface
        canvas.selection = canvas.surface
        present([canvas], active: canvas)
    }

    func applicationDidChangeScreenParameters(_ notification: Notification) {
        // On hot-unplug the stored global coordinates no longer describe the desktop.
        if inCapture && panels.contains(where: { panel in
            guard let canvas = panel.contentView as? Canvas else { return false }
            return !NSScreen.screens.contains { $0.captureID == canvas.screen.captureID && $0.frame == panel.frame }
        }) { cancel() }
    }
}

extension NSScreen {
    func convertToLocal(_ point: CGPoint) -> CGPoint {
        CGPoint(x: point.x - frame.minX, y: point.y - frame.minY)
    }
}
