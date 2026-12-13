import SwiftUI

struct VNCControlSwitch: View {
    @ObservedObject var pointer: VNCPointer
    let ready: Bool

    var body: some View {
        Toggle(isOn: Binding(get: { pointer.enabled }, set: { pointer.setEnabled($0) })) {
            Label("Control", systemImage: pointer.enabled ? "hand.tap.fill" : "hand.tap")
        }
        #if os(iOS)
        .toggleStyle(.button)
        #else
        .toggleStyle(.switch).labelStyle(.titleOnly).fixedSize()
        #endif
        .disabled(!ready)
        .accessibilityLabel("Control remote desktop")
    }
}

#if os(macOS)
struct VNCGestureHelp: View {
    @State private var showHelp = false

    var body: some View {
        Button("How to control the desktop", systemImage: "questionmark.circle") { showHelp.toggle() }
            .labelStyle(.iconOnly)
            .popover(isPresented: $showHelp) {
                Text("In view-only mode, pinch to zoom and drag to pan. With Control on, click, drag, right-click or scroll. Click the desktop to type. Use ⌘C and ⌘V for text, or add Shift for a terminal. Control shortcuts go directly to the remote app.")
                    .padding().frame(width: 270)
            }
    }
}

#endif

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

    final class MouseSurface: NSView {
        var pointer: VNCPointer
        override var isFlipped: Bool { true }
        override var acceptsFirstResponder: Bool { pointer.enabled }
        var marked = NSAttributedString(string: "")
        var selection = NSRange()

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if pointer.enabled { window?.makeFirstResponder(self) }
        }

        override func resignFirstResponder() -> Bool {
            unmarkText()
            return super.resignFirstResponder()
        }

        override func performKeyEquivalent(with event: NSEvent) -> Bool {
            if window?.firstResponder === self, window?.isKeyWindow == true, handleCommand(event) { return true }
            return super.performKeyEquivalent(with: event)
        }

        override func keyDown(with event: NSEvent) {
            guard pointer.enabled, window?.firstResponder === self else { return }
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
            NotificationCenter.default.removeObserver(self, name: NSWindow.didResignKeyNotification, object: nil)
            if let window {
                NotificationCenter.default.addObserver(self, selector: #selector(resigned),
                                                       name: NSWindow.didResignKeyNotification, object: window)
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
