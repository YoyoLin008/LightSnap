import AppKit

// The notification can only ask for a menu. Actions stay inside LightSnap
// and require a click on one of its own controls.
final class DrawerMenu: NSObject {
    static let shared = DrawerMenu()
    private let request = Notification.Name("org.lightsnap.capture.drawerMenu")
    private var menu: NSMenu?
    private var root: NSPanel?
    private var child: NSPanel?
    private var anchor = NSRect.zero
    private var timer: Timer?
    private var outsideSince: TimeInterval?
    private var shownSubmenu: NSMenu?

    func listen() {
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(receive(_:)),
            name: request, object: "local.foldlet.Menu", suspensionBehavior: .deliverImmediately)
    }

    @objc private func receive(_ note: Notification) {
        guard let text = note.userInfo?["anchor"] as? String else { close(); return }
        let rect = NSRectFromString(text)
        guard !hub.inCapture, rect.size == NSSize(width: 40, height: 40),
              rect.contains(NSEvent.mouseLocation),
              NSRunningApplication.runningApplications(withBundleIdentifier: "local.foldlet.Menu").contains(where: { !$0.isTerminated })
        else { return }
        show(at: rect)
    }

    func show(at rect: NSRect) {
        close()
        anchor = rect
        let current = NSMenu()
        hub.menuNeedsUpdate(current)
        menu = current
        root = makePanel(current, parent: nil)
        // Track the gap between the icon and the floating menu, only while open.
        timer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { [weak self] _ in
            guard let self else { return }
            let point = NSEvent.mouseLocation
            if self.anchor.insetBy(dx: -2, dy: -10).contains(point) ||
               [self.root, self.child].compactMap({ $0 }).contains(where: { $0.frame.insetBy(dx: -5, dy: -5).contains(point) }) {
                self.outsideSince = nil
            } else if let since = self.outsideSince {
                if ProcessInfo.processInfo.systemUptime - since > 0.17 { self.close() }
            } else { self.outsideSince = ProcessInfo.processInfo.systemUptime }
        }
    }

    private func close() {
        timer?.invalidate()
        timer = nil
        outsideSince = nil
        child?.close()
        child = nil
        shownSubmenu = nil
        root?.close()
        root = nil
        menu = nil
    }

    private func enter(_ row: DrawerRow) {
        guard row.window === root, row.entry.submenu !== shownSubmenu else { return }
        child?.close()
        child = nil
        shownSubmenu = row.entry.submenu
        if let sub = shownSubmenu { child = makePanel(sub, parent: row) }
    }

    @objc private func choose(_ row: DrawerRow) {
        let entry = row.entry
        if entry.submenu != nil { enter(row); return }
        guard let item = entry as? Item, item.isEnabled else { return }
        close()
        item.go()
    }

    private func makePanel(_ model: NSMenu, parent: DrawerRow?) -> NSPanel {
        let screen = NSScreen.screens.first { $0.frame.contains(anchor.origin) } ?? hub.screen
        let area = screen.visibleFrame.insetBy(dx: 5, dy: 5)
        let width: CGFloat = parent == nil ? 290 : 235
        let entries = model.items.filter { !$0.isHidden }
        let contentHeight = entries.reduce(CGFloat(12)) { $0 + ($1.isSeparatorItem ? 9 : 25) }
        let height = min(contentHeight, max(160, anchor.minY - area.minY - 8))
        var left = anchor.midX - width / 2, top = anchor.minY - 5
        if let parent, let panel = parent.window {
            let rowFrame = panel.convertToScreen(parent.convert(parent.bounds, to: nil))
            left = panel.frame.maxX + width < area.maxX ? panel.frame.maxX - 3 : panel.frame.minX - width + 3
            top = rowFrame.maxY + 6
        }
        let frame = NSRect(x: min(max(left, area.minX), area.maxX - width),
                           y: min(max(top - height, area.minY), area.maxY - height), width: width, height: height)
        let panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.title = tr("LightSnap 菜单", "LightSnap Menu")
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        let glass = NSVisualEffectView(frame: NSRect(origin: .zero, size: frame.size))
        glass.material = .menu
        glass.state = .active
        glass.wantsLayer = true
        glass.layer?.cornerRadius = 12
        glass.layer?.masksToBounds = true
        panel.contentView = glass
        let scroll = NSScrollView(frame: glass.bounds)
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = height < contentHeight
        scroll.autohidesScrollers = true
        let list = NSView(frame: NSRect(x: 0, y: 0, width: width, height: contentHeight))
        var y = contentHeight - 6
        for item in entries {
            if item.isSeparatorItem {
                y -= 9
                let separator = NSBox(frame: NSRect(x: 12, y: y+4, width: width-24, height: 1))
                separator.boxType = .separator
                list.addSubview(separator)
                continue
            }
            y -= 25
            let row = DrawerRow(item, frame: NSRect(x: 5, y: y, width: width-10, height: 25))
            row.target = self
            row.action = #selector(choose(_:))
            row.onEnter = { [weak self] row in self?.enter(row) }
            list.addSubview(row)
        }
        scroll.documentView = list
        glass.addSubview(scroll)
        list.scroll(NSPoint(x: 0, y: contentHeight - height))
        panel.setFrame(frame, display: true)
        panel.orderFrontRegardless()
        return panel
    }
}

private final class DrawerRow: NSButton {
    let entry: NSMenuItem
    var onEnter: ((DrawerRow) -> Void)?
    private var over = false
    init(_ entry: NSMenuItem, frame: NSRect) {
        self.entry = entry
        super.init(frame: frame)
        title = entry.title
        isBordered = false
        isEnabled = entry.isEnabled
        setAccessibilityLabel(entry.title)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.activeAlways, .mouseEnteredAndExited, .inVisibleRect], owner: self))
    }
    required init?(coder: NSCoder) { fatalError() }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseEntered(with event: NSEvent) { over = true; needsDisplay = true; onEnter?(self) }
    override func mouseExited(with event: NSEvent) { over = false; needsDisplay = true }
    override func draw(_ dirtyRect: NSRect) {
        if over {
            NSColor.selectedContentBackgroundColor.setFill()
            NSBezierPath(roundedRect: bounds, xRadius: 6, yRadius: 6).fill()
        }
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.menuFont(ofSize: 13),
            .foregroundColor: over ? NSColor.alternateSelectedControlTextColor : NSColor.labelColor]
        var x: CGFloat = 12
        if let img = entry.image {
            img.draw(in: NSRect(x: 9,y: 3,width: 21,height: 19), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            x = 36
        }
        (title as NSString).draw(in: NSRect(x: x, y: 4, width: bounds.width-x-19, height: 18), withAttributes: attrs)
        if entry.submenu != nil { ("❯" as NSString).draw(at: NSPoint(x: bounds.width-20,y: 4), withAttributes: attrs) }
    }
}
