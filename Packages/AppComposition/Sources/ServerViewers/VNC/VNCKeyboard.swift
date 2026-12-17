import SwiftUI

/// A keystroke and its modifiers travel in one packet. Repeating the key repeats the
/// whole chord, so losing focus never strands a held modifier on the remote desktop.
enum VNCKey: UInt32, CaseIterable {
    case backspace = 0xff08, tab = 0xff09, enter = 0xff0d, escape = 0xff1b
    case home = 0xff50, left, up, right, down, pageUp, pageDown, end
    case insert = 0xff63, delete = 0xffff
    case shift = 0xffe1, control = 0xffe3, macOption = 0xffe7, alt = 0xffe9, command = 0xffeb

    static func symbol(_ scalar: Unicode.Scalar) -> UInt32? {
        switch scalar.value {
        case 8, 127: return backspace.rawValue
        case 9: return tab.rawValue
        case 10, 13: return enter.rawValue
        case 27: return escape.rawValue
        case 32...126, 160...255: return scalar.value
        case 256...: return 0x0100_0000 | scalar.value
        default: return nil
        }
    }
}

/// The same named shortcuts are available even when the OS consumes the physical keys.
enum VNCShortcut: String, CaseIterable {
    case controlSpace = "Control-Space"
    case commandSpace = "Command-Space"
    case controlTab = "Control-Tab"
    case commandTab = "Command-Tab"

    var symbol: UInt32 { self == .controlSpace || self == .commandSpace ? 0x20 : VNCKey.tab.rawValue }
    var modifier: VNCKey { self == .controlSpace || self == .controlTab ? .control : .command }
}

private extension Data {
    mutating func event(_ key: UInt32, down: Bool) {
        append(contentsOf: [4, down ? 1 : 0, 0, 0])
        Swift.withUnsafeBytes(of: key.bigEndian) { append(contentsOf: $0) }
    }

    mutating func stroke(_ key: UInt32, modifiers: [VNCKey] = []) {
        for modifier in modifiers { event(modifier.rawValue, down: true) }
        event(key, down: true)
        event(key, down: false)
        for modifier in modifiers.reversed() { event(modifier.rawValue, down: false) }
    }
}

struct VNCClipboard: Sendable {
    var read: @MainActor @Sendable () -> String?
    var write: @MainActor @Sendable (String) -> Void

    static let system = VNCClipboard(read: {
        #if os(macOS)
        NSPasteboard.general.string(forType: .string)
        #else
        UIPasteboard.general.string
        #endif
    }, write: { text in
        #if os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #else
        UIPasteboard.general.string = text
        #endif
    })
}

/// Only an explicit Copy or Cut arms the next ServerCutText. Never mirror unsolicited
/// clipboard changes or replay data from a previous session.
@MainActor
final class VNCKeyboard: ObservableObject {
    static let maxPaste = 65_536
    @Published private(set) var notice: String?
    @Published var showing = false
    @Published var mini: Bool?
    @Published var nextControl = false
    #if os(macOS)
    let capture = ScreenKeyCapture()
    #endif
    var macShortcuts = false
    private var active = false
    private var waiting: Task<Void, Never>?
    private var dismissal: Task<Void, Never>?
    private let clipboard: VNCClipboard
    private let send: (Data) -> Void

    init(clipboard: VNCClipboard = .system, send: @escaping (Data) -> Void) {
        self.clipboard = clipboard
        self.send = send
    }

    func activate(_ value: Bool) {
        active = value
        guard !value else { return }
        #if os(macOS)
        capture.release()
        #endif
        waiting?.cancel()
        waiting = nil
        dismissal?.cancel()
        notice = nil
        showing = false
        mini = nil
        nextControl = false
    }

    private func report(_ text: String) {
        dismissal?.cancel()
        notice = text
        dismissal = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(3)) } catch { return }
            self?.notice = nil
        }
    }

    private func consume(_ modifiers: [VNCKey]) -> [VNCKey] {
        guard nextControl else { return modifiers }
        nextControl = false
        return modifiers.contains(.control) ? modifiers : [.control] + modifiers
    }

    func press(_ symbol: UInt32, modifiers: [VNCKey] = []) {
        guard active else { return }
        var data = Data()
        data.stroke(symbol, modifiers: consume(modifiers))
        send(data)
    }

    func sendShortcut(_ shortcut: VNCShortcut) {
        nextControl = false
        press(shortcut.symbol, modifiers: [shortcut.modifier])
    }

    func type(_ text: String) {
        guard active else { return }
        var data = Data()
        for scalar in text.unicodeScalars {
            guard let key = VNCKey.symbol(scalar) else { continue }
            guard data.count < Self.maxPaste else { return report("Type a shorter selection.") }
            data.stroke(key, modifiers: consume([]))
        }
        if !data.isEmpty { send(data) }
    }

    /// Mac User sessions use Command for editing. Classic VNC keeps Control-based shortcuts.
    @discardableResult
    func command(_ letter: String, shift: Bool = false) -> Bool {
        guard active, letter.utf8.count == 1, let key = letter.lowercased().utf8.first else { return false }
        let primary: VNCKey = macShortcuts ? .command : .control
        let modifiers: [VNCKey] = shift ? [primary, .shift] : [primary]
        switch Character(Unicode.Scalar(key)) {
        case "c", "x":
            waiting?.cancel()
            waiting = Task { [weak self] in
                do { try await Task.sleep(for: .seconds(3)) } catch { return }
                self?.waiting = nil
                self?.report("No clipboard text received. Check sharing on the VNC server.")
            }
            press(UInt32(key), modifiers: modifiers)
        case "v": paste(terminal: shift)
        case "a", "z", "y", "s", "f": press(UInt32(key), modifiers: modifiers)
        default: return false
        }
        return true
    }

    func receive(_ bytes: Data) {
        guard active, let waiting, !bytes.isEmpty else { return }
        waiting.cancel()
        self.waiting = nil
        guard let text = String(data: bytes, encoding: .isoLatin1) else {
            return report("The remote clipboard did not contain plain text.")
        }
        clipboard.write(text)
        report("Copied from desktop")
    }

    func paste(terminal: Bool = false, asKeys: Bool = false) {
        guard active else { return }
        guard let text = clipboard.read(), !text.isEmpty else { return report("Copy some text first.") }
        paste(text, terminal: terminal, asKeys: asKeys)
    }

    func paste(_ text: String, terminal: Bool = false, asKeys: Bool = false) {
        guard active, !text.isEmpty else { return }
        guard text.utf8.prefix(Self.maxPaste + 1).count <= Self.maxPaste else {
            return report("Paste up to 64 KB of text at a time.")
        }
        let plain = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        // Classic RFB clipboard text is Latin-1. Never turn a pasted newline or
        // control character into a key that submits a form or runs a command.
        guard !asKeys, let bytes = plain.data(using: .isoLatin1) else {
            guard !plain.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) else {
                return report("Only a single line without control keys can be pasted as keystrokes.")
            }
            return type(plain)
        }
        var data = Data([6, 0, 0, 0])
        withUnsafeBytes(of: UInt32(bytes.count).bigEndian) { data.append(contentsOf: $0) }
        data.append(bytes)
        let primary: VNCKey = macShortcuts ? .command : .control
        data.stroke(0x76, modifiers: terminal ? [primary, .shift] : [primary])
        send(data)
    }
}
