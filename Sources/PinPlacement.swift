import AppKit

struct PinDisplay {
    let frame: CGRect
    let usable: CGRect
    let pointsPerMM: CGFloat?

    init(_ screen: NSScreen) {
        self.init(frame: screen.frame, usable: screen.visibleFrame, millimeters: screen.captureID.map(CGDisplayScreenSize) ?? .zero)
    }

    init(frame: CGRect, usable: CGRect? = nil, millimeters: CGSize) {
        self.usable = usable ?? frame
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
    let source: PinDisplay

    static func panel(for image: CGRect, in screen: CGRect) -> CGRect {
        // Grow only the transparent control area. At the bottom or right
        // screen edge put the extra space on the other side of the picture.
        let width = max(minimum.width, image.width)
        let height = max(minimum.height, image.height)
        let x = image.minX + width > screen.maxX ? image.maxX - width : image.minX
        let y = image.maxY - height < screen.minY ? image.minY : image.maxY - height
        return CGRect(x: x, y: y, width: width, height: height)
    }

    func scale(on target: PinDisplay) -> CGFloat {
        if target.frame == source.frame { return 1 }
        let density: CGFloat
        if let from = source.pointsPerMM, let to = target.pointsPerMM {
            density = min(1, to / from)
        } else {
            density = 1
        }
        // A large external selection can exceed the entire laptop screen.
        // Preserve its aspect and leave some working space around the pin.
        let fit = min(target.usable.width / size.width, target.usable.height / size.height)
        return fit < density ? fit * 0.90 : density
    }

    func dragged(to pointer: CGPoint, grip: CGPoint, displays: [PinDisplay]) -> CGRect {
        // A fixed footprint makes the result independent of drag direction,
        // frame rate and the previous (possibly rounded) window frame.
        var footprint = size
        for display in displays {
            footprint.width = min(footprint.width, display.frame.width * 0.5)
            footprint.height = min(footprint.height, display.frame.height * 0.5)
        }
        func anchored(_ extent: CGSize) -> CGRect {
            CGRect(x: pointer.x - extent.width * grip.x, y: pointer.y - extent.height * grip.y,
                   width: extent.width, height: extent.height)
        }
        let probe = anchored(footprint)
        var weight: CGFloat = 0, total: CGFloat = 0
        for display in displays {
            let part = probe.intersection(display.frame)
            if part.isEmpty { continue }
            let area = part.width * part.height
            let coverage = area / (footprint.width * footprint.height)
            let blend = coverage * coverage * (3 - 2 * coverage)
            weight += blend
            total += blend * scale(on: display)
        }
        let factor = weight > 0 ? min(1, total / weight) : 1
        return anchored(CGSize(width: size.width * factor, height: size.height * factor))
    }
}
