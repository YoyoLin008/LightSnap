import AppKit
import ScreenCaptureKit

// Geometry is in the active screen's local, bottom-left-origin coordinates.
// System UI is above normal windows. The space next to the Dock is still desktop.
struct DesktopTargets {
    var menu: CGRect?
    var dock: CGRect?

    enum Kind: String { case menu = "菜单栏", dock = "程序坞", window = "窗口", screen = "全屏" }
    struct Target {
        let kind: Kind
        let rect: CGRect
    }

    func target(at point: CGPoint, window: CGRect?, bounds: CGRect) -> Target {
        if let menu, menu.contains(point) { return Target(kind: .menu, rect: menu) }
        if let dock, dock.contains(point) { return Target(kind: .dock, rect: dock) }
        if let window { return Target(kind: .window, rect: window) }
        return Target(kind: .screen, rect: bounds)
    }

    static func menuRect(display: CGRect, windows: [[String:Any]], inset: CGFloat) -> CGRect? {
        for item in windows {
            guard item[kCGWindowLayer as String] as? Int == Int(CGWindowLevelForKey(.mainMenuWindow)),
                  let raw = item[kCGWindowBounds as String] as? [String:Any],
                  let bar = CGRect(dictionaryRepresentation: raw as CFDictionary),
                  abs(bar.minY - display.minY) <= 1, bar.height >= 12, bar.height <= 96,
                  bar.intersection(display).width >= display.width - 1 else { continue }
            return CGRect(x: 0, y: display.height - bar.height, width: display.width, height: bar.height)
        }
        guard inset >= 12 && inset <= 96 else { return nil }
        return CGRect(x: 0, y: display.height - inset, width: display.width, height: inset)
    }

    static func nearDock(_ point: CGPoint, bounds: CGRect, visible: CGRect) -> Bool {
        // The reserved area locates the Dock edge, not its precise width.
        let bottom = visible.minY - bounds.minY
        let left = visible.minX - bounds.minX, right = bounds.maxX - visible.maxX
        if bottom > 1 { return point.y <= visible.minY + 32 }
        if left > 1 { return point.x <= visible.minX + 32 }
        if right > 1 { return point.x >= visible.maxX - 32 }
        // A temporarily revealed auto-hidden Dock has no reserved area.
        return point.y < 180 || min(point.x, bounds.width - point.x) < 180
    }

    static func dockWindows(_ windows: [SCWindow], on display: SCDisplay) -> [SCWindow] {
        windows.filter {
            $0.windowLayer == Int(CGWindowLevelForKey(.dockWindow)) && $0.isOnScreen &&
            $0.owningApplication?.bundleIdentifier == "com.apple.dock" && $0.frame.intersects(display.frame)
        }
    }

    static func dockRects(_ windows: [SCWindow], displays: [SCDisplay]) async -> [CGDirectDisplayID:CGRect] {
        var rects = [CGDirectDisplayID:CGRect]()
        for display in displays {
            let visible = dockWindows(windows, on: display)
            guard !visible.isEmpty, !Task.isCancelled else { continue }
            // On recent macOS the Dock surface fills the entire display. Isolate
            // its alpha mask instead of treating the whole bottom strip as a hit.
            let filter = SCContentFilter(display: display, including: visible)
            let config = SCStreamConfiguration()
            config.width = display.width
            config.height = display.height
            config.backgroundColor = .clear
            config.showsCursor = false
            if let mask = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config) {
                rects[display.displayID] = dockBounds(mask, size: display.frame.size)
            }
        }
        return rects
    }

    static func dockBounds(_ mask: CGImage, size: CGSize) -> CGRect? {
        let w = mask.width, h = mask.height
        let ctx = bitmap(w, h)
        ctx.draw(mask, in: mask.box)
        guard let alpha = ctx.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        var x0 = w, y0 = h, x1 = -1, y1 = -1
        // Skip the extremely faint shadow that can span the full width of a display.
        for y in 0..<h {
            let row = alpha.advanced(by: y * ctx.bytesPerRow)
            for x in 0..<w where row[4*x+3] >= 32 {
                x0 = min(x, x0); x1 = max(x, x1)
                y0 = min(y, y0); y1 = max(y, y1)
            }
        }
        guard x1 >= x0, y1 >= y0 else { return nil }
        let xs = size.width / CGFloat(w), ys = size.height / CGFloat(h)
        let rect = CGRect(x: CGFloat(x0) * xs, y: CGFloat(h - y1 - 1) * ys,
                          width: CGFloat(x1 - x0 + 1) * xs, height: CGFloat(y1 - y0 + 1) * ys).integral
        guard min(rect.width, rect.height) >= 12 else { return nil }
        let bottom = rect.minY < 32 && rect.height < size.height * 0.45 && rect.width > rect.height
        let side = min(rect.minX, size.width - rect.maxX) < 32 && rect.width < size.width * 0.45 && rect.height > rect.width
        return bottom || side ? rect : nil
    }
}
