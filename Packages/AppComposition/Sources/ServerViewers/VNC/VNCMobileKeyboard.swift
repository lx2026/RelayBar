#if os(iOS)
import SwiftUI
import UIKit

/// A native input client lets the system keyboard compose text before sending it.
/// There is no local document, selection history or local undo stack.
struct RemoteKeyboardInput: UIViewRepresentable {
    let keyboard: VNCKeyboard

    func makeUIView(context: Context) -> InputView { InputView(keyboard: keyboard) }
    func updateUIView(_ view: InputView, context: Context) {}

    static func dismantleUIView(_ view: InputView, coordinator: ()) {
        view.delegate = nil
        view.resignFirstResponder()
    }

    final class InputView: UITextView, UITextViewDelegate {
        let keyboard: VNCKeyboard
        override var undoManager: UndoManager? { nil }

        init(keyboard: VNCKeyboard) {
            self.keyboard = keyboard
            super.init(frame: .zero, textContainer: nil)
            backgroundColor = .clear
            tintColor = .clear
            textColor = .clear
            isScrollEnabled = false
            accessibilityLabel = "Remote keyboard"
            autocorrectionType = .no
            autocapitalizationType = .none
            smartQuotesType = .no
            smartDashesType = .no
            smartInsertDeleteType = .no
            spellCheckingType = .no
            inlinePredictionType = .no
            delegate = self
        }

        required init?(coder: NSCoder) { nil }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window != nil, keyboard.showing { becomeFirstResponder() }
        }

        func textViewDidEndEditing(_ textView: UITextView) {
            keyboard.showing = false
            keyboard.nextControl = false
        }

        func textViewDidChange(_ textView: UITextView) {
            guard markedTextRange == nil, let committed = text, !committed.isEmpty else { return }
            text = ""
            keyboard.type(committed)
        }

        override func deleteBackward() {
            if hasText || markedTextRange != nil { super.deleteBackward() }
            else { keyboard.press(VNCKey.backspace.rawValue) }
        }

        override func copy(_ sender: Any?) { keyboard.command("c") }
        override func cut(_ sender: Any?) { keyboard.command("x") }
        override func paste(_ sender: Any?) { keyboard.paste() }
        override func selectAll(_ sender: Any?) { keyboard.command("a") }

        override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
            let remaining = presses.filter { press in
                guard let key = press.key, markedTextRange == nil else { return true }
                return !handle(key)
            }
            if !remaining.isEmpty { super.pressesBegan(remaining, with: event) }
        }

        private func handle(_ key: UIKey) -> Bool {
            let flags = key.modifierFlags
            let shift = flags.contains(.shift)
            if flags.contains(.command) {
                return keyboard.command(key.charactersIgnoringModifiers, shift: shift)
            }
            var modifiers: [VNCKey] = []
            if flags.contains(.control) { modifiers.append(.control) }
            if shift { modifiers.append(.shift) }
            let special: VNCKey? = switch key.keyCode {
            case .keyboardUpArrow: .up
            case .keyboardDownArrow: .down
            case .keyboardLeftArrow: .left
            case .keyboardRightArrow: .right
            case .keyboardHome: .home
            case .keyboardEnd: .end
            case .keyboardPageUp: .pageUp
            case .keyboardPageDown: .pageDown
            case .keyboardDeleteForward: .delete
            case .keyboardReturnOrEnter, .keypadEnter: .enter
            case .keyboardTab: .tab
            case .keyboardEscape: .escape
            default: nil
            }
            if let special {
                if flags.contains(.alternate) { modifiers.append(.alt) }
                keyboard.press(special.rawValue, modifiers: modifiers)
            } else if flags.contains(.control), let scalar = key.charactersIgnoringModifiers.lowercased().unicodeScalars.first,
                      let symbol = VNCKey.symbol(scalar) {
                keyboard.press(symbol, modifiers: modifiers)
            } else { return false }
            return true
        }
    }
}
#endif
