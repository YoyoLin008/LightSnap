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

    init(source: CGSize, bounds: CGRect, scale: CGFloat) {
        let factor = min(bounds.width / source.width, bounds.height / source.height)
        func aligned(_ value: CGFloat) -> CGFloat { (value * scale).rounded() / scale }
        let w = max(1, aligned(source.width * factor))
        let h = max(1, aligned(source.height * factor))
        // On extreme aspect ratios keep any extra control space below or to
        // the right of the picture, so the close button can never drift away.
        let x = w < 68 ? bounds.minX : aligned(bounds.midX - w / 2)
        let y = h < 56 ? bounds.maxY - h : aligned(bounds.midY - h / 2)
        image = CGRect(x: x, y: y, width: w, height: h)
        let inset: CGFloat = h < 68 || w < 100 ? 4 : 8
        let left = min(inset, max(0, w - 22))
        let top = min(inset, max(0, h - 22))
        close = CGRect(x: x + left, y: image.maxY - top - 22, width: 22, height: 22)
        let sideBySide = h < 56 && w >= 100
        let start = sideBySide ? close.maxX + 4 : image.minX
        let available = max(68, w) - (start - image.minX)
        let barWidth = min(154, available - 2 * inset)
        let bottom = sideBySide ? close.minY : min(image.minY + inset, close.minY - 24)
        strip = CGRect(x: aligned(start + (available - barWidth) / 2),
                       y: max(bounds.minY, bottom), width: barWidth, height: 22)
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

    override func layout() {
        super.layout()
        let geometry = PinLayout(source: sourceSize, bounds: bounds, scale: window?.backingScaleFactor ?? 1)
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

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 { closePin() }
        else { window?.performDrag(with: event) }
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
    private static let minimum = CGSize(width: 68, height: 56)

    init(_ img: CGImage) {
        bitmap = img
        let k = min(1, 530 / CGFloat(img.width), 600 / CGFloat(img.height))
        // Very thin screenshots may need a transparent margin for usable controls.
        let frame = CGRect(x: 0, y: 0,
                           width: max(Self.minimum.width, CGFloat(img.width) * k),
                           height: max(Self.minimum.height, CGFloat(img.height) * k))
        surface = PinSurface(frame: frame, image: img)
        super.init(contentRect: frame, styleMask: [.borderless, .resizable], backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        isFloatingPanel = true
        hidesOnDeactivate = false
        acceptsMouseMovedEvents = true
        backgroundColor = .clear
        isOpaque = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        level = .floating
        contentView = surface
        minSize = Self.minimum
        aspectRatio = frame.size
        center()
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
        let factor = limit(1 + event.scrollingDeltaY * 0.012, 0.8, 1.2)
        // Calculate both dimensions from the original aspect ratio each time.
        // Repeatedly multiplying rounded heights makes the panel drift over time.
        let w = frame.width * factor
        let h = w * aspectRatio.height / aspectRatio.width
        if w >= minSize.width && h >= minSize.height && w < 4200 && h < 4200 {
            setFrame(CGRect(x: frame.midX - w/2, y: frame.midY - h/2, width: w, height: h), display: true)
            surface.layoutSubtreeIfNeeded()
            surface.syncHover()
        }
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
