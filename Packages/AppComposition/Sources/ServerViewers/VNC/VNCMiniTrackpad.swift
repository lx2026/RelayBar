#if os(iOS)
import HouseStyle
import SwiftUI
import UIKit

struct MiniTrackpad: View {
    let pointer: VNCPointer
    @State private var pressed = false

    var body: some View {
        let outline = RoundedRectangle(cornerRadius: 22, style: .continuous)
        ZStack {
            outline.fill(HouseColor.fill)
            outline.strokeBorder(HouseColor.line)
            MouseMark(blink: pressed)
                .frame(width: 46, height: 32)
                .foregroundStyle(HouseColor.muted)
                .scaleEffect(pressed ? 0.91 : 1)
                .animation(Motion.movement(0.12), value: pressed)
            Pad(pointer: pointer, pressed: $pressed)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Remote trackpad")
        .accessibilityHint("Slide to move, tap to click, hold to drag. Use two fingers to scroll or tap for right-click.")
        .accessibilityAction { pointer.trackpad.click(pointer) }
        .accessibilityAction(named: "Right-click") { pointer.trackpad.click(pointer, secondary: true) }
        .sensoryFeedback(.impact(weight: .light), trigger: pressed) { _, new in new }
    }
}

/// A small embossed mouse. Only its eyes move when a button is pressed.
private struct MouseMark: View {
    let blink: Bool
    var body: some View {
        Canvas { context, _ in
            var lines = Path()
            lines.move(to: CGPoint(x: 10, y: 21))
            lines.addCurve(to: CGPoint(x: 36, y: 21), control1: CGPoint(x: 10, y: 1), control2: CGPoint(x: 36, y: 1))
            lines.addCurve(to: CGPoint(x: 10, y: 21), control1: CGPoint(x: 36, y: 32), control2: CGPoint(x: 10, y: 32))
            for x in [CGFloat(17), 29] {
                let side: CGFloat = x < 23 ? -1 : 1
                lines.move(to: CGPoint(x: x, y: 8.5))
                lines.addCurve(to: CGPoint(x: x + side * 6, y: 16),
                               control1: CGPoint(x: x + side * 3, y: -5),
                               control2: CGPoint(x: x + side * 20, y: 10))
                for offset in [-2, 2] {
                    lines.move(to: CGPoint(x: x + side * 5, y: 22 + CGFloat(offset) * 0.6))
                    lines.addLine(to: CGPoint(x: x + side * 12, y: 22 + CGFloat(offset)))
                }
                if blink {
                    lines.move(to: CGPoint(x: x - 1.5, y: 17))
                    lines.addLine(to: CGPoint(x: x + 1.5, y: 17))
                } else {
                    context.fill(Path(ellipseIn: CGRect(x: x - 1.3, y: 15, width: 2.6, height: 3.6)), with: .foreground)
                }
            }
            context.fill(Path(ellipseIn: CGRect(x: 21, y: 20, width: 4, height: 3)), with: .foreground)
            context.stroke(lines, with: .foreground, style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
        }
    }
}

private struct Pad: UIViewRepresentable {
    let pointer: VNCPointer
    @Binding var pressed: Bool

    func makeUIView(context: Context) -> PadView { PadView(pointer: pointer, pressed: $pressed) }
    func updateUIView(_ view: PadView, context: Context) {}

    final class PadView: UIView {
        let pointer: VNCPointer
        @Binding var pressed: Bool
        private var origin = CGPoint.zero

        init(pointer: VNCPointer, pressed: Binding<Bool>) {
            self.pointer = pointer
            _pressed = pressed
            super.init(frame: .zero)
            isMultipleTouchEnabled = true
            for fingers in 1...2 {
                let tap = UITapGestureRecognizer(target: self, action: #selector(tapped(_:)))
                tap.numberOfTouchesRequired = fingers
                addGestureRecognizer(tap)
            }
            let pan = UIPanGestureRecognizer(target: self, action: #selector(panned(_:)))
            pan.maximumNumberOfTouches = 2
            addGestureRecognizer(pan)
            let hold = UILongPressGestureRecognizer(target: self, action: #selector(held(_:)))
            hold.minimumPressDuration = 0.32
            addGestureRecognizer(hold)
        }

        required init?(coder: NSCoder) { nil }

        @objc private func tapped(_ gesture: UITapGestureRecognizer) {
            pointer.trackpad.click(pointer, secondary: gesture.numberOfTouchesRequired == 2)
            pressed = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) { [weak self] in
                if let self, !pointer.trackpad.isDragging { pressed = false }
            }
        }

        @objc private func panned(_ gesture: UIPanGestureRecognizer) {
            let delta = gesture.translation(in: self)
            gesture.setTranslation(.zero, in: self)
            if gesture.numberOfTouches == 1 {
                pointer.trackpad.move(CGSize(width: delta.x, height: delta.y), pointer: pointer)
            } else if gesture.numberOfTouches == 2 { pointer.trackpad.scroll(delta.y / 24, pointer: pointer) }
        }

        @objc private func held(_ gesture: UILongPressGestureRecognizer) {
            let point = gesture.location(in: self)
            defer { origin = point }
            switch gesture.state {
            case .began:
                pressed = true
                pointer.trackpad.drag(pointer, active: true)
            case .changed:
                pointer.trackpad.move(CGSize(width: point.x - origin.x, height: point.y - origin.y), pointer: pointer)
            default:
                pointer.trackpad.drag(pointer, active: false)
                pressed = false
            }
        }
    }
}
#endif
