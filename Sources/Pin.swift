import Cocoa

private final class PinCloseButton: NSButton {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // Use a single center for the disk and both strokes. NSButtonCell otherwise
    // adds optical insets which vary with the OS and the selected button style.
    override func draw(_ dirtyRect: NSRect) {
        let circle = NSBezierPath(ovalIn: bounds.insetBy(dx: 0.5, dy: 0.5))
        NSColor(white: 0.08, alpha: isHighlighted ? 0.8 : 0.56).setFill()
        circle.fill()
        NSColor.white.withAlphaComponent(0.28).setStroke()
        circle.lineWidth = 0.75
        circle.stroke()
        let x = bounds.midX, y = bounds.midY
        let arm = min(bounds.width, bounds.height) * 0.17
        let cross = NSBezierPath()
        for sign: CGFloat in [-1, 1] {
            cross.move(to: CGPoint(x: x - arm, y: y - sign * arm))
            cross.line(to: CGPoint(x: x + arm, y: y + sign * arm))
        }
        cross.lineWidth = 1.65
        cross.lineCapStyle = .round
        NSColor.white.withAlphaComponent(0.96).setStroke()
        cross.stroke()
    }
}

/// The panel may be taller or wider than its image during interactive resizing.
struct PinLayout {
    let image: CGRect
    let close: CGRect
    let strip: CGRect

    init(source: CGSize, bounds: CGRect, scale: CGFloat, picture: CGRect? = nil) {
        let factor = min(bounds.width / source.width, bounds.height / source.height)
        func aligned(_ value: CGFloat) -> CGFloat { (value * scale).rounded() / scale }
        let w = min(bounds.width, max(1, aligned(picture?.width ?? source.width * factor)))
        let h = min(bounds.height, max(1, aligned(picture?.height ?? source.height * factor)))
        let x = w < 68 ? (picture?.minX ?? bounds.minX) : aligned(bounds.midX - w / 2)
        let y = h < 56 ? (picture?.maxY ?? bounds.maxY) - h : aligned(bounds.midY - h / 2)
        image = CGRect(x: x, y: y, width: w, height: h)
        let inset: CGFloat = h < 68 || w < 100 ? 4 : 8
        let left = min(inset, max(0, w - 22))
        let top = min(inset, max(0, h - 22))
        let sideBySide = h < 56 && w >= 100
        let buttonY = max(bounds.minY, image.maxY - top - 22)
        let above = !sideBySide && buttonY < bounds.minY + 24
        close = CGRect(x: min(x + left, bounds.maxX - 22),
                       y: above ? min(buttonY, bounds.maxY - 46) : buttonY, width: 22, height: 22)
        let start = sideBySide ? close.maxX + 4 : image.minX
        let available = max(68, w) - (start - image.minX)
        let barWidth = min(154, available - 2 * inset)
        let bottom = sideBySide ? close.minY : min(image.minY + inset, close.minY - 24)
        let stripX = w < 68 ? bounds.midX - barWidth / 2 : start + (available - barWidth) / 2
        strip = CGRect(x: aligned(stripX), y: above ? close.maxY + 2 : max(bounds.minY, bottom),
                       width: barWidth, height: 22)
    }
}

private final class PinSlider: NSSlider {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        // NSSlider tracks the thumb synchronously, including drags past the window edge.
        let surface = window?.contentView as? PinSurface
        surface?.draggingSlider = true
        super.mouseDown(with: event)
        surface?.draggingSlider = false
        surface?.syncHover()
    }
}

// Keep all controls separate from the image so reducing opacity leaves them readable.
final class PinSurface: NSView {
    let imageView = NSImageView()
    private let sourceSize: CGSize
    fileprivate var picture: CGRect? { didSet { needsLayout = true } }
    private var grip: CGPoint?
    private var displays: [PinDisplay] = []
    let closeButton: NSButton = PinCloseButton()
    let slider: NSSlider = PinSlider()
    private let strip = NSView()
    private let percentLabel = NSTextField(labelWithString: "100%")
    private var hoverArea: NSTrackingArea?
    fileprivate var draggingSlider = false

    init(frame: CGRect, image: CGImage) {
        sourceSize = image.size
        super.init(frame: frame)
        wantsLayer = true
        imageView.image = image.ns
        imageView.imageScaling = .scaleAxesIndependently
        imageView.wantsLayer = true
        imageView.layer?.masksToBounds = true
        addSubview(imageView)

        strip.wantsLayer = true
        strip.layer?.backgroundColor = NSColor(white: 0.08, alpha: 0.54).cgColor
        strip.layer?.borderWidth = 0.5
        strip.layer?.borderColor = NSColor.white.withAlphaComponent(0.23).cgColor
        strip.layer?.cornerRadius = 11
        strip.appearance = NSAppearance(named: .darkAqua)
        addSubview(strip)
        addSubview(closeButton)
        closeButton.title = ""
        closeButton.isBordered = false
        closeButton.focusRingType = .none
        closeButton.wantsLayer = true
        closeButton.target = self
        closeButton.action = #selector(closePin)

        slider.controlSize = .small
        slider.minValue = 10
        slider.maxValue = 100
        slider.isContinuous = true
        slider.target = self
        slider.action = #selector(adjustOpacity)
        refreshLanguage()
        slider.trackFillColor = NSColor.white.withAlphaComponent(0.85)
        strip.addSubview(slider)
        percentLabel.font = .monospacedDigitSystemFont(ofSize: 10, weight: .medium)
        percentLabel.alignment = .right
        percentLabel.textColor = NSColor.white.withAlphaComponent(0.92)
        strip.addSubview(percentLabel)
        imageView.layer?.cornerRadius = prefs.bool(forKey:"pinRound") ? 14 : 0
        setOpacity(prefs.double(forKey:"pinOpacity"))
        setHover(false)
    }

    required init?(coder: NSCoder) { fatalError() }

    func refreshLanguage() {
        closeButton.setAccessibilityLabel(tr("关闭贴图", "Close Pin"))
        slider.setAccessibilityLabel(tr("贴图不透明度百分比", "Pin opacity in percent"))
    }

    // A brief outline signals the handoff without moving or scaling the pin.
    func showPinFeedback() {
        layoutSubtreeIfNeeded()
        guard let layer = imageView.layer else { return }
        layer.borderColor = aqua.cgColor
        let pulse = CABasicAnimation(keyPath: "borderWidth")
        pulse.fromValue = 2.5
        pulse.toValue = 0
        pulse.timingFunction = CAMediaTimingFunction(name: .easeOut)
        pulse.duration = 0.45
        layer.add(pulse, forKey: "pinned")
    }

    override func layout() {
        super.layout()
        let geometry = PinLayout(source: sourceSize, bounds: bounds,
                                 scale: window?.backingScaleFactor ?? 1, picture: picture)
        imageView.frame = geometry.image
        closeButton.frame = geometry.close
        strip.frame = geometry.strip
        let width = geometry.strip.width
        percentLabel.isHidden = width < 114
        let reserve: CGFloat = percentLabel.isHidden ? 0 : 36
        slider.frame = CGRect(x: 7, y: 1, width: width - 14 - reserve, height: 20)
        percentLabel.frame = CGRect(x: width - 42, y: 4, width: 34, height: 14)
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        needsLayout = true
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let area = hoverArea { removeTrackingArea(area) }
        let area = NSTrackingArea(rect: .zero,
                                  options: [.activeAlways, .inVisibleRect, .mouseEnteredAndExited, .enabledDuringMouseDrag],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        hoverArea = area
    }

    override func mouseEntered(with event: NSEvent) { setHover(true) }
    override func mouseExited(with event: NSEvent) { setHover(false) }

    func setHover(_ flag: Bool) {
        let hidden = !(flag || draggingSlider)
        closeButton.isHidden = hidden
        strip.isHidden = hidden
    }

    fileprivate func syncHover() {
        guard let window else { return }
        setHover(bounds.contains(convert(window.mouseLocationOutsideOfEventStream, from: nil)))
    }

    // Send image drags to the surface, leaving the button and slider to AppKit.
    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        return hit === imageView ? self : hit
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override var mouseDownCanMoveWindow: Bool { false }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 { closePin(); return }
        layoutSubtreeIfNeeded()
        let point = convert(event.locationInWindow, from: nil)
        let image = imageView.frame
        guard !image.isEmpty else { return }
        grip = CGPoint(x: (point.x - image.minX) / image.width,
                       y: (point.y - image.minY) / image.height)
        displays = NSScreen.screens.map(PinDisplay.init)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let grip, let pin = window as? Pin else { return }
        pin.drag(to: NSEvent.mouseLocation, grip: grip, displays: displays)
    }

    override func mouseUp(with event: NSEvent) {
        grip = nil
        displays.removeAll()
        syncHover()
    }

    override func viewWillStartLiveResize() {
        super.viewWillStartLiveResize()
        picture = nil
    }

    override func viewDidEndLiveResize() {
        super.viewDidEndLiveResize()
        layoutSubtreeIfNeeded()
        (window as? Pin)?.rememberResize()
    }

    @objc private func closePin() { window?.close() }
    @objc private func adjustOpacity() { setOpacity(slider.doubleValue) }

    func setOpacity(_ percent: Double) {
        let value = min(100, max(10, percent.rounded()))
        slider.doubleValue = value
        imageView.alphaValue = CGFloat(value / 100)
        percentLabel.stringValue = "\(Int(value))%"
    }
}

final class Pin: NSPanel {
    let bitmap: CGImage
    let surface: PinSurface
    private var placement: PinPlacement

    init(_ img: CGImage, at rect: CGRect? = nil, on display: NSScreen = hub.screen) {
        bitmap = img
        let image: CGRect
        if let rect, !rect.isEmpty {
            image = rect
        } else {
            // Clipboard and history pins have no corresponding screen selection.
            let k = min(1, 530 / img.size.width, 600 / img.size.height)
            let size = CGSize(width: img.size.width * k, height: img.size.height * k)
            let area = display.visibleFrame
            image = CGRect(x: area.midX - size.width / 2, y: area.midY - size.height / 2,
                           width: size.width, height: size.height)
        }
        placement = PinPlacement(size: image.size, pointsPerMM: PinDisplay(display).pointsPerMM)
        let panel = PinPlacement.panel(for: image, in: display.frame)
        surface = PinSurface(frame: CGRect(origin: .zero, size: panel.size), image: img)
        super.init(contentRect: panel, styleMask: [.borderless, .resizable], backing: .buffered, defer: false)
        animationBehavior = .none
        isReleasedWhenClosed = false
        isFloatingPanel = true
        hidesOnDeactivate = false
        acceptsMouseMovedEvents = true
        backgroundColor = .clear
        isOpaque = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        level = .floating
        contentView = surface
        minSize = PinPlacement.minimum
        aspectRatio = image.size
        place(image, in: display.frame)
    }

    // AppKit's default keeps a title bar below the menu bar. This panel has
    // no title bar and must also cover selections at the very top of a screen.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }

    private func place(_ image: CGRect, in display: CGRect) {
        let panel = PinPlacement.panel(for: image, in: display)
        let local = image.offsetBy(dx: -panel.minX, dy: -panel.minY)
        if surface.picture == local {
            setFrameOrigin(panel.origin)
        } else {
            surface.picture = local
            setFrame(panel, display: true, animate: false)
            surface.layoutSubtreeIfNeeded()
        }
    }

    func drag(to pointer: CGPoint, grip: CGPoint, displays: [PinDisplay]) {
        let image = placement.dragged(to: pointer, grip: grip, displays: displays,
                                      currentWidth: surface.picture?.width ?? surface.imageView.frame.width)
        let target = displays.first { $0.frame.contains(pointer) }
        place(image, in: target?.frame ?? screen?.frame ?? image)
    }

    fileprivate func rememberResize() {
        let density = screen.flatMap { PinDisplay($0).pointsPerMM }
        placement = PinPlacement(size: surface.imageView.frame.size, pointsPerMM: density)
    }

    override var canBecomeKey: Bool { true }

    override func rightMouseDown(with event: NSEvent) {
        let m = NSMenu()
        m.add(tr("复制", "Copy")) { copyImage(self.bitmap) }
        m.add(tr("编辑副本", "Edit a Copy")) { hub.edit(self.bitmap, self.screen ?? hub.screen) }
        m.add(tr("另存为…", "Save As…")) { hub.deliver(self.bitmap, "as", hub.screen) }
        for percent in [40, 70, 100] {
            m.add(tr("不透明度 \(percent)%", "Opacity \(percent)%"), surface.slider.integerValue == percent) {
                self.surface.setOpacity(Double(percent))
            }
        }
        m.add(tr("切换圆角", "Toggle Rounded Corners")) {
            if let layer = self.surface.imageView.layer {
                layer.cornerRadius = layer.cornerRadius > 0 ? 0 : 14
            }
        }
        m.add(tr("跟随所有桌面", "Show on All Desktops"), collectionBehavior.contains(.canJoinAllSpaces)) {
            self.collectionBehavior = self.collectionBehavior.contains(.canJoinAllSpaces)
                ? [.fullScreenAuxiliary] : [.canJoinAllSpaces, .fullScreenAuxiliary]
        }
        m.add(tr("关闭贴图", "Close Pin")) { self.close() }
        NSMenu.popUpContextMenu(m, with: event, for: surface)
    }

    override func keyDown(with e: NSEvent) {
        var p = frame.origin
        switch e.keyCode {
        case 53: close(); return
        case 123: p.x -= 1
        case 124: p.x += 1
        case 125: p.y -= 1
        case 126: p.y += 1
        default: return
        }
        setFrameOrigin(p)
    }

    override func scrollWheel(with event: NSEvent) {
        zoom(by: limit(1 + event.scrollingDeltaY * 0.012, 0.8, 1.2))
    }

    func zoom(by factor: CGFloat) {
        let image = convertToScreen(surface.imageView.frame)
        let current = surface.picture?.size ?? image.size
        let width = current.width * factor, height = current.height * factor
        guard width < 4200, height < 4200,
              width >= min(current.width, minSize.width),
              height >= min(current.height, minSize.height) else { return }
        let next = CGSize(width: placement.size.width * factor, height: placement.size.height * factor)
        placement = PinPlacement(size: next, pointsPerMM: placement.pointsPerMM)
        place(CGRect(x: image.midX - width/2, y: image.midY - height/2, width: width, height: height),
              in: screen?.frame ?? image)
        surface.syncHover()
    }

    override func orderOut(_ sender: Any?) {
        surface.setHover(false)
        super.orderOut(sender)
    }

    override func close() {
        hub.pins.removeAll { $0 === self }
        super.close()
    }
}
