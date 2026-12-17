#if os(macOS)
import AppKit

extension VNCSurface.MouseSurface: @MainActor NSTextInputClient {
    func handleShortcut(_ event: NSEvent) -> Bool {
        guard event.type == .keyDown else { return false }
        let keyboard = pointer.keyboard
        let flags = event.modifierFlags.intersection([.command, .control, .option, .shift])
        if keyboard.capture.active, event.keyCode == 53, flags == [.control, .option] {
            keyboard.capture.release()
            return true
        }
        guard flags.contains(.control) || (keyboard.capture.active && flags.contains(.command)) else {
            return false
        }
        // Control-Space can arrive as NUL. Map the physical key before local text input.
        let symbol: UInt32
        if event.keyCode == 49 { symbol = 0x20 }
        else if event.keyCode == 48 { symbol = VNCKey.tab.rawValue }
        else if keyboard.capture.active, flags.contains(.command) {
            guard event.keyCode != 53 else { return false }
            if handleCommand(event) { return true }
            if let key = navigation(event.keyCode) { symbol = key.rawValue }
            else if let letter = event.charactersIgnoringModifiers?.lowercased().unicodeScalars.first,
                    (32...126).contains(letter.value) { symbol = letter.value }
            else { return false }
        } else {
            return false
        }
        var modifiers: [VNCKey] = []
        if flags.contains(.control) { modifiers.append(.control) }
        if flags.contains(.command) { modifiers.append(.command) }
        if flags.contains(.option) { modifiers.append(keyboard.macShortcuts ? .macOption : .alt) }
        if flags.contains(.shift) { modifiers.append(.shift) }
        keyboard.press(symbol, modifiers: modifiers)
        return true
    }

    func handleCommand(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags
        guard flags.contains(.command), !flags.contains(.control), !flags.contains(.option),
              let text = event.charactersIgnoringModifiers else { return false }
        return pointer.keyboard.command(text, shift: flags.contains(.shift))
    }

    private func navigation(_ code: UInt16) -> VNCKey? {
        switch code {
        case 36, 76: .enter
        case 48: .tab
        case 51: .backspace
        case 53: .escape
        case 115: .home
        case 116: .pageUp
        case 117: .delete
        case 119: .end
        case 121: .pageDown
        case 123: .left
        case 124: .right
        case 125: .down
        case 126: .up
        default: nil
        }
    }

    func handleKey(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags
        var modifiers: [VNCKey] = []
        if flags.contains(.control) { modifiers.append(.control) }
        if flags.contains(.shift) { modifiers.append(.shift) }
        if flags.contains(.option) { modifiers.append(pointer.keyboard.macShortcuts ? .macOption : .alt) }
        if let navigation = navigation(event.keyCode) {
            pointer.keyboard.press(navigation.rawValue, modifiers: modifiers)
        } else if let code = event.specialKey?.rawValue, (0xf704...0xf71b).contains(code) {
            pointer.keyboard.press(0xffbe + UInt32(code - 0xf704), modifiers: modifiers)
        } else if flags.contains(.control),
                  let scalar = event.charactersIgnoringModifiers?.lowercased().unicodeScalars.first,
                  let key = VNCKey.symbol(scalar) {
            pointer.keyboard.press(key, modifiers: modifiers)
        } else {
            return false
        }
        return true
    }

    // Let the local input method compose accented and non-Latin text. Only the
    // committed string leaves the window. Capture handles shortcuts separately.
    func insertText(_ string: Any, replacementRange: NSRange) {
        unmarkText()
        guard window?.firstResponder === self else { return }
        pointer.keyboard.type((string as? NSAttributedString)?.string ?? string as? String ?? "")
    }

    func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        marked = string as? NSAttributedString ?? NSAttributedString(string: string as? String ?? "")
        selection = selectedRange
    }

    func unmarkText() { marked = NSAttributedString(string: ""); selection = NSRange() }
    func hasMarkedText() -> Bool { marked.length > 0 }
    func markedRange() -> NSRange { NSRange(location: hasMarkedText() ? 0 : NSNotFound, length: marked.length) }
    func selectedRange() -> NSRange { selection }
    func validAttributesForMarkedText() -> [NSAttributedString.Key] { [] }
    func characterIndex(for point: NSPoint) -> Int { NSNotFound }
    func attributedSubstring(forProposedRange range: NSRange, actualRange: NSRangePointer?) -> NSAttributedString? {
        guard range.location != NSNotFound, NSMaxRange(range) <= marked.length else { return nil }
        return marked.attributedSubstring(from: range)
    }

    func firstRect(forCharacterRange range: NSRange, actualRange: NSRangePointer?) -> NSRect {
        guard let window else { return .zero }
        let point = window.mouseLocationOutsideOfEventStream
        return window.convertToScreen(NSRect(origin: point, size: CGSize(width: 1, height: 18)))
    }
}
#endif
