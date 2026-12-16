import AppKit
import ScreenCaptureKit

// Capture only the chosen window. The composited desktop has already lost the
// antialiasing and alpha information on the far side of each rounded corner.
enum WindowImage {
    static func capture(_ window: SCWindow, scale: CGFloat) async throws -> CGImage {
        let size = window.frame.size
        guard size.width * size.height * scale * scale <= 100_000_000 else {
            throw CocoaError(.fileReadTooLarge)
        }
        let config = SCStreamConfiguration()
        config.width = max(1, Int((size.width * scale).rounded()))
        config.height = max(1, Int((size.height * scale).rounded()))
        config.showsCursor = false
        config.ignoreShadowsSingleWindow = true
        config.ignoreGlobalClipSingleWindow = true
        config.shouldBeOpaque = false
        config.backgroundColor = .clear
        config.colorSpaceName = CGColorSpace.sRGB
        return try await SCScreenshotManager.captureImage(
            contentFilter: SCContentFilter(desktopIndependentWindow: window), configuration: config)
    }

    static func visiblePart(_ image: CGImage, window: CGRect, display: CGRect, pixels: CGSize) -> CGImage? {
        let visible = window.intersection(display)
        guard !visible.isEmpty else { return nil }
        if visible == window && pixels == image.size { return image }
        let crop = CGRect(x: ((visible.minX - window.minX) * CGFloat(image.width) / window.width).rounded(),
                          y: ((visible.minY - window.minY) * CGFloat(image.height) / window.height).rounded(),
                          width: pixels.width, height: pixels.height)
        guard let part = image.cropping(to: crop), part.size == pixels else { return nil }
        return part
    }
}

extension Canvas {
    func selectAutomatic(_ target: DesktopTargets.Target, _ window: SCWindow?) {
        selection = target.rect
        guard target.kind == .window, let window, let display else { return }
        let factor = scale, size = region(target.rect).size
        let displayFrame = display.frame, windowFrame = window.frame
        windowTask?.cancel()
        windowTask = Task { @MainActor [weak self] in
            let full = try? await WindowImage.capture(window, scale: factor)
            guard let self, !Task.isCancelled, self.selection == target.rect,
                  let panel = self.window, panel.isVisible else { return }
            self.windowTask = nil
            self.isolated = full.flatMap {
                WindowImage.visiblePart($0, window: windowFrame, display: displayFrame, pixels: size)
            }
            self.needsDisplay = true
            if let next = self.pendingOutput {
                self.pendingOutput = nil
                self.finish(next)
            }
        }
    }

    func discardWindow() {
        windowTask?.cancel()
        windowTask = nil
        isolated = nil
        pendingOutput = nil
    }
}
