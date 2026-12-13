import SwiftUI

/// Both rectangles exclude the entire hinge, including its unequal margins.
/// Without a hinge an explicit request can use a compact split on a flat display.
struct VNCDeckLayout {
    let screen: CGRect
    let deck: CGRect

    init?(size: CGSize, fold: CGRect?, requested: Bool) {
        let bounds = CGRect(origin: .zero, size: size)
        if let fold, bounds.intersects(fold) {
            if fold.height > fold.width {
                screen = CGRect(x: 0, y: 0, width: fold.minX, height: size.height)
                deck = CGRect(x: fold.maxX, y: 0, width: size.width - fold.maxX, height: size.height)
            } else {
                screen = CGRect(x: 0, y: 0, width: size.width, height: fold.minY)
                deck = CGRect(x: 0, y: fold.maxY, width: size.width, height: size.height - fold.maxY)
            }
        } else if requested {
            if size.width > size.height * 1.35, size.width >= 740 {
                (deck, screen) = bounds.divided(atDistance: min(500, size.width * 0.55), from: .maxXEdge)
            } else {
                (deck, screen) = bounds.divided(atDistance: min(432, max(308, size.height * 0.52)), from: .maxYEdge)
            }
        } else { return nil }
        guard screen.width >= 220, screen.height >= 120, deck.width >= 320, deck.height >= 276 else { return nil }
    }
}

/// Keep movement relative across finger lifts. Observe the cursor independently of
/// both framebuffer updates and the keyboard so neither rebuilds with each movement.
@MainActor
final class VNCTrackpad: ObservableObject {
    @Published private(set) var position: CGPoint?
    private(set) var isDragging = false

    func hide() {
        position = nil
        isDragging = false
    }

    private func target(_ pointer: VNCPointer) -> CGPoint {
        position ?? CGPoint(x: pointer.size.width / 2, y: pointer.size.height / 2)
    }

    func move(_ delta: CGSize, pointer: VNCPointer) {
        guard pointer.enabled, delta.width.isFinite, delta.height.isFinite else { return }
        let previous = target(pointer)
        let speed = min(1, hypot(delta.width, delta.height) / 14)
        let gain = max(1, pointer.size.width / 760) * (0.6 + 1.65 * speed)
        let next = CGPoint(x: min(pointer.size.width - 1, max(0, previous.x + delta.width * gain)),
                           y: min(pointer.size.height - 1, max(0, previous.y + delta.height * gain)))
        position = next
        pointer.move(next, in: pointer.size)
    }

    func click(_ pointer: VNCPointer, secondary: Bool = false) {
        guard pointer.enabled, !isDragging else { return }
        let point = target(pointer)
        position = point
        pointer.press(point, in: pointer.size, secondary: secondary)
        pointer.release(point, in: pointer.size)
    }

    func drag(_ pointer: VNCPointer, active: Bool) {
        guard pointer.enabled, active != isDragging else { return }
        isDragging = active
        let point = target(pointer)
        position = point
        if active { pointer.press(point, in: pointer.size) }
        else { pointer.release(point, in: pointer.size) }
    }

    func scroll(_ amount: CGFloat, pointer: VNCPointer) {
        pointer.scroll(amount, at: target(pointer), in: pointer.size)
    }
}
