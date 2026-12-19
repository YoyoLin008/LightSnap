import AppKit

struct PinDisplay {
    let frame: CGRect
    let pointsPerMM: CGFloat?

    init(_ screen: NSScreen) {
        self.init(frame: screen.frame, millimeters: screen.captureID.map(CGDisplayScreenSize) ?? .zero)
    }

    init(frame: CGRect, millimeters: CGSize) {
        self.frame = frame
        // AppKit frames are in points. The backing scale only tells us about
        // bitmap resolution. Use diagonals to preserve aspect on rotated screens.
        let w = millimeters.width, h = millimeters.height
        guard w > 0, h > 0, !frame.isEmpty else { pointsPerMM = nil; return }
        let density = hypot(frame.width, frame.height) / hypot(w, h)
        let displayAspect = max(frame.width, frame.height) / min(frame.width, frame.height)
        let physicalAspect = max(w, h) / min(w, h)
        let plausible = (0.5...15).contains(density)
            && (0.85...1.15).contains(displayAspect / physicalAspect)
        pointsPerMM = plausible ? density : nil
    }
}

/// Keep the unrounded size at the user's last intentional zoom. Never use
/// a rounded frame from the previous drag as the source for the next one.
struct PinPlacement {
    static let minimum = CGSize(width: 68, height: 56)
    let size: CGSize
    let pointsPerMM: CGFloat?

    static func panel(for image: CGRect, in screen: CGRect) -> CGRect {
        // Grow only the transparent control area. At the bottom or right
        // screen edge put the extra space on the other side of the picture.
        let width = max(minimum.width, image.width)
        let height = max(minimum.height, image.height)
        let x = image.minX + width > screen.maxX ? image.maxX - width : image.minX
        let y = image.maxY - height < screen.minY ? image.minY : image.maxY - height
        return CGRect(x: x, y: y, width: width, height: height)
    }

    func dragged(to pointer: CGPoint, grip: CGPoint, displays: [PinDisplay], currentWidth: CGFloat) -> CGRect {
        func picture(_ scale: CGFloat) -> CGRect {
            let w = size.width * scale, h = size.height * scale
            return CGRect(x: pointer.x - w * grip.x, y: pointer.y - h * grip.y, width: w, height: h)
        }
        guard let pointsPerMM else { return picture(1) }

        // Blend across the seam using the fraction of the picture on each
        // screen. Re-evaluate the overlap as the size changes under the grip.
        var scale = currentWidth / size.width
        for _ in 0..<4 {
            let rect = picture(scale)
            var area: CGFloat = 0, total: CGFloat = 0
            for display in displays {
                if display.frame.contains(rect) {
                    return picture((display.pointsPerMM ?? pointsPerMM) / pointsPerMM)
                }
                let part = rect.intersection(display.frame)
                guard !part.isEmpty else { continue }
                let weight = part.width * part.height
                area += weight
                total += weight * (display.pointsPerMM ?? pointsPerMM)
            }
            guard area > 0 else { break }
            let next = total / area / pointsPerMM
            let stable = abs(next - scale) < 0.00001
            scale = next
            if stable { break }
        }
        return picture(scale)
    }
}
