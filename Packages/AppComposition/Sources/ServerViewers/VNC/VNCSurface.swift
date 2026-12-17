import HouseStyle
import SwiftUI

struct VNCControlSwitch: View {
    @ObservedObject var pointer: VNCPointer
    let ready: Bool

    var body: some View {
        Toggle(isOn: Binding(get: { pointer.enabled }, set: { pointer.setEnabled($0) })) {
            Label("Control", systemImage: pointer.enabled ? "hand.tap.fill" : "hand.tap")
        }
        #if os(iOS)
        .toggleStyle(.button).labelStyle(.iconOnly)
        .tint(MobileAccent.link)
        .accessibilityValue(pointer.enabled ? "On" : "Off")
        #else
        .toggleStyle(.switch).labelStyle(.titleOnly).fixedSize()
        #endif
        .disabled(!ready)
        .accessibilityLabel("Control remote desktop")
    }
}

struct VNCInputOverlay: View {
    @ObservedObject var pointer: VNCPointer

    var body: some View {
        if pointer.enabled {
            VNCSurface(pointer: pointer)
        }
    }
}

/// The overlay takes the fitted image's bounds, excluding any letterbox margins.
#if os(macOS)
struct VNCSurface: NSViewRepresentable {
    let pointer: VNCPointer

    func makeNSView(context: Context) -> MouseSurface { MouseSurface(pointer: pointer) }
    func updateNSView(_ view: MouseSurface, context: Context) { view.pointer = pointer }
    static func dismantleNSView(_ view: MouseSurface, coordinator: ()) { view.detachKeyboard() }

    final class MouseSurface: NSView {
        var pointer: VNCPointer
        override var isFlipped: Bool { true }
        override var acceptsFirstResponder: Bool { pointer.enabled }
        var marked = NSAttributedString(string: "")
        var selection = NSRange()
        var ownsKeyboard: Bool {
            pointer.enabled && NSApp.isActive && window?.isKeyWindow == true && window?.firstResponder === self
        }

        func detachKeyboard() {
            guard pointer.keyboard.capture.surface === self else { return }
            pointer.keyboard.capture.release()
            pointer.keyboard.capture.surface = nil
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let window, pointer.enabled {
                pointer.keyboard.capture.surface = self
                window.makeFirstResponder(self)
            }
        }

        override func resignFirstResponder() -> Bool {
            pointer.keyboard.capture.release()
            unmarkText()
            return super.resignFirstResponder()
        }

        override func performKeyEquivalent(with event: NSEvent) -> Bool {
            if ownsKeyboard, handleShortcut(event) || handleCommand(event) { return true }
            return super.performKeyEquivalent(with: event)
        }

        override func keyDown(with event: NSEvent) {
            guard pointer.enabled, window?.firstResponder === self else { return }
            if pointer.keyboard.capture.active && !ownsKeyboard {
                pointer.keyboard.capture.release()
                return
            }
            if handleShortcut(event) { return }
            if hasMarkedText() { interpretKeyEvents([event]); return }
            if event.modifierFlags.contains(.command) {
                if !handleCommand(event) { super.keyDown(with: event) }
                return
            }
            if !handleKey(event) { interpretKeyEvents([event]) }
        }

        init(pointer: VNCPointer) {
            self.pointer = pointer
            super.init(frame: .zero)
            addTrackingArea(NSTrackingArea(rect: .zero, options: [.activeInKeyWindow, .inVisibleRect, .mouseMoved],
                                           owner: self, userInfo: nil))
        }

        required init?(coder: NSCoder) { nil }

        override func viewWillMove(toWindow window: NSWindow?) {
            detachKeyboard()
            NotificationCenter.default.removeObserver(self, name: NSWindow.didResignKeyNotification, object: nil)
            NotificationCenter.default.removeObserver(self, name: NSApplication.willResignActiveNotification, object: nil)
            if let window {
                NotificationCenter.default.addObserver(self, selector: #selector(resigned),
                                                       name: NSWindow.didResignKeyNotification, object: window)
                NotificationCenter.default.addObserver(self, selector: #selector(resigned),
                                                       name: NSApplication.willResignActiveNotification, object: nil)
            } else { pointer.cancel() }
            super.viewWillMove(toWindow: window)
        }

        @objc private func resigned() { pointer.setEnabled(false) }

        private func point(_ event: NSEvent) -> CGPoint { convert(event.locationInWindow, from: nil) }

        override func mouseDown(with event: NSEvent) {
            window?.makeFirstResponder(self)
            pointer.press(point(event), in: bounds.size)
        }
        override func rightMouseDown(with event: NSEvent) { pointer.press(point(event), in: bounds.size, secondary: true) }
        override func mouseMoved(with event: NSEvent) { pointer.move(point(event), in: bounds.size) }
        override func mouseDragged(with event: NSEvent) { mouseMoved(with: event) }
        override func rightMouseDragged(with event: NSEvent) { mouseMoved(with: event) }
        override func mouseUp(with event: NSEvent) { pointer.release(point(event), in: bounds.size) }
        override func rightMouseUp(with event: NSEvent) { mouseUp(with: event) }
        override func scrollWheel(with event: NSEvent) {
            let steps = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY / 32 : event.scrollingDeltaY
            pointer.scroll(steps, at: point(event), in: bounds.size)
        }
    }
}
#elseif os(iOS)
struct VNCSurface: UIViewRepresentable {
    let pointer: VNCPointer

    func makeUIView(context: Context) -> TouchSurface { TouchSurface(pointer: pointer) }
    func updateUIView(_ view: TouchSurface, context: Context) { view.pointer = pointer }

    final class TouchSurface: UIView {
        var pointer: VNCPointer
        private var gesture = DesktopTouch.idle

        init(pointer: VNCPointer) {
            self.pointer = pointer
            super.init(frame: .zero)
            isMultipleTouchEnabled = true
            backgroundColor = .clear
        }

        required init?(coder: NSCoder) { nil }

        private func contacts(_ event: UIEvent?) -> [CGPoint] {
            (event?.touches(for: self) ?? []).map { $0.location(in: self) }
        }

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
            pointer.trackpad.drag(pointer, active: false)
            pointer.trackpad.hide()
            gesture.begin(contacts(event), pointer: pointer)
        }

        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
            gesture.move(contacts(event), in: bounds.size, pointer: pointer)
        }

        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
            gesture.end(in: bounds.size, pointer: pointer)
        }

        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
            gesture.cancel(pointer)
        }
    }
}
#endif
