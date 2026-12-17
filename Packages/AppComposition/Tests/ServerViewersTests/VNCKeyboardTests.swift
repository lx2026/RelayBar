import SwiftUI
import XCTest
@testable import ServerViewers

@MainActor
final class VNCKeyboardTests: XCTestCase {
    private final class Board {
        var reads = 0
        var writes: [String] = []
        var text = "Café\r\n2"
        var packets: [Data] = []

        @MainActor func makeKeyboard() -> VNCKeyboard {
            VNCKeyboard(clipboard: VNCClipboard(read: {
                self.reads += 1
                return self.text
            }, write: { self.writes.append($0) })) { self.packets.append($0) }
        }
    }

    private func pair(_ symbol: UInt32) -> Data {
        Data([4, 1, 0, 0] + bytes(symbol) + [4, 0, 0, 0] + bytes(symbol))
    }

    private func bytes(_ symbol: UInt32) -> [UInt8] {
        withUnsafeBytes(of: symbol.bigEndian) { Array($0) }
    }

    func testSendShortcutAlwaysBalancesTheModifiersAndIgnoresPendingControl() async {
        let board = Board()
        let keyboard = board.makeKeyboard()
        keyboard.sendShortcut(.controlSpace)
        XCTAssertTrue(board.packets.isEmpty)
        keyboard.activate(true)
        for shortcut in VNCShortcut.allCases {
            keyboard.nextControl = true
            keyboard.sendShortcut(shortcut)
            XCTAssertFalse(keyboard.nextControl)
        }
        let control = pair(0xffe3), command = pair(0xffeb)
        func chord(_ modifier: Data, _ key: UInt32) -> Data {
            modifier.prefix(8) + pair(key) + modifier.suffix(8)
        }
        let expected = [chord(control, 0x20), chord(command, 0x20), chord(control, 0xff09), chord(command, 0xff09)]
        XCTAssertEqual(board.packets, expected)
        keyboard.macShortcuts = true
        keyboard.command("a")
        XCTAssertEqual(board.packets.last, command.prefix(8) + pair(97) + command.suffix(8))
        keyboard.activate(false)
        keyboard.sendShortcut(.controlSpace)
        XCTAssertEqual(board.packets.count, 5)
    }

    #if os(macOS)
    func testFocusedShortcutsLeaveRoomForLiveMicAndStopAtMinimumWidth() async throws {
        _ = NSApplication.shared
        let pointer = VNCPointer()
        pointer.setSize(CGSize(width: 800, height: 600))
        pointer.setEnabled(true)
        try pointer.keyboard.capture.begin(focused: true) { {} }
        defer { pointer.keyboard.capture.release() }
        let bar = VNCSessionBar(pointer: pointer, ready: true, viewport: .constant(VNCViewport()),
                                microphone: AnyView(Color.clear.frame(width: 76, height: 24)), disconnect: {})
        let view = NSHostingView(rootView: bar.fixedSize())
        XCTAssertGreaterThan(view.fittingSize.width, 200)
        XCTAssertLessThanOrEqual(view.fittingSize.width, 420)
        XCTAssertLessThanOrEqual(view.fittingSize.height, 48)
    }

    func testCaptureRequiresFocusAndReleasesOnceOnEscapeControlOffAndDisconnect() async throws {
        let pointer = VNCPointer()
        pointer.setSize(CGSize(width: 8, height: 8))
        pointer.setEnabled(true)
        let surface = VNCSurface.MouseSurface(pointer: pointer)
        let capture = pointer.keyboard.capture
        var pushes = 0, pops = 0
        func push() -> (() -> Void)? {
            pushes += 1
            return { pops += 1 }
        }
        XCTAssertThrowsError(try capture.begin(focused: false, push: push))
        XCTAssertThrowsError(try capture.begin(focused: true, push: { nil }))
        XCTAssertEqual(pushes, 0)
        try capture.begin(focused: true, push: push)
        try capture.begin(focused: true, push: push)
        XCTAssertEqual(pushes, 1)
        func event(_ code: UInt16, _ flags: NSEvent.ModifierFlags) throws -> NSEvent {
            try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags,
                timestamp: 0, windowNumber: 0, context: nil, characters: "\0", charactersIgnoringModifiers: "\0",
                isARepeat: false, keyCode: code))
        }
        XCTAssertTrue(try surface.handleShortcut(event(49, .control)))
        XCTAssertTrue(try surface.handleShortcut(event(49, .command)))
        XCTAssertTrue(try surface.handleShortcut(event(53, [.control, .option])))
        XCTAssertFalse(capture.active)
        XCTAssertFalse(try surface.handleShortcut(event(49, .command)))
        let control = pair(0xffe3), command = pair(0xffeb)
        let first = control.prefix(8) + pair(0x20) + control.suffix(8)
        let second = command.prefix(8) + pair(0x20) + command.suffix(8)
        XCTAssertEqual(pointer.drain(), first + second)
        XCTAssertEqual(pops, 1)
        try capture.begin(focused: true, push: push)
        pointer.setEnabled(false)
        XCTAssertEqual(pops, 2)
        pointer.setEnabled(true)
        try capture.begin(focused: true, push: push)
        _ = surface.resignFirstResponder()
        XCTAssertEqual(pops, 3)
        try capture.begin(focused: true, push: push)
        pointer.finish()
        capture.release()
        XCTAssertEqual(pops, 4)
    }
    #endif

    func testControlGatesKeysAndClipboardAndOnlyOneRequestedReplyCanWrite() async {
        let board = Board()
        let keyboard = board.makeKeyboard()
        let reply = Data([0x43, 0x61, 0x66, 0xe9])
        keyboard.type("ignore")
        keyboard.press(0xff09)
        keyboard.paste()
        XCTAssertFalse(keyboard.command("c"))
        keyboard.receive(reply)
        XCTAssertTrue(board.packets.isEmpty)
        XCTAssertEqual(board.reads, 0)
        keyboard.activate(true)
        keyboard.receive(reply)
        XCTAssertTrue(board.writes.isEmpty)
        XCTAssertTrue(keyboard.command("c"))
        keyboard.receive(reply)
        keyboard.receive(Data("unrequested".utf8))
        XCTAssertEqual(board.writes, ["Café"])
        keyboard.command("x")
        keyboard.activate(false)
        keyboard.activate(true)
        keyboard.receive(reply)
        XCTAssertEqual(board.writes, ["Café"])
        XCTAssertFalse(keyboard.command("q"))
        XCTAssertFalse(keyboard.command("w"))
        keyboard.activate(false)
    }

    func testPasteNormalizesLineEndingsAndKeepsShortcutInOneTransaction() async throws {
        let board = Board()
        let keyboard = board.makeKeyboard()
        keyboard.activate(true)
        XCTAssertTrue(keyboard.command("v"))
        XCTAssertEqual(board.reads, 1)
        let control = pair(0xffe3)
        let shift = pair(0xffe1)
        let payload = Data([6, 0, 0, 0, 0, 0, 0, 6, 67, 97, 102, 233, 10, 50])
        let paste = control.prefix(8) + pair(0x76) + control.suffix(8)
        XCTAssertEqual(board.packets, [payload + paste])
        keyboard.paste(terminal: true)
        let terminal = shift.prefix(8) + pair(0x76) + shift.suffix(8)
        XCTAssertEqual(board.packets.last, payload + control.prefix(8) + terminal + control.suffix(8))
        board.text = String(repeating: "a", count: 65536)
        keyboard.paste()
        XCTAssertEqual(board.packets.last?.prefix(8), Data([6, 0, 0, 0, 0, 1, 0, 0]))
        board.text.append("a")
        keyboard.paste()
        XCTAssertEqual(board.packets.count, 3)
        XCTAssertNotNil(keyboard.notice)
        keyboard.activate(false)
    }

    func testUnicodeAndPlainTypingFallbackDoesNotSubmitNewlines() async {
        let board = Board()
        let keyboard = board.makeKeyboard()
        keyboard.activate(true)
        keyboard.type("Aé中😀\t\n")
        let letters = pair(65) + pair(233) + pair(0x01004e2d) + pair(0x0101f600)
        XCTAssertEqual(board.packets, [letters + pair(0xff09) + pair(0xff0d)])
        keyboard.paste("中")
        XCTAssertEqual(board.packets.last, pair(0x01004e2d))
        keyboard.paste("plain", asKeys: true)
        XCTAssertEqual(board.packets.last?.count, 80)
        keyboard.paste("中\n")
        keyboard.paste("a\tb", asKeys: true)
        keyboard.paste("a\nb", asKeys: true)
        XCTAssertEqual(board.packets.count, 3)
        keyboard.activate(false)
    }

    func testKeyboardAndPointerEventsStayOrderedAndResizeRevokesInput() async {
        let pointer = VNCPointer()
        let size = CGSize(width: 100, height: 80)
        pointer.setSize(size)
        pointer.setEnabled(true)
        let keyboard = pointer.keyboard
        keyboard.showing = true
        let point = CGPoint(x: 12, y: 34)
        pointer.move(point, in: size)
        keyboard.type("A")
        pointer.move(.zero, in: size)
        keyboard.nextControl = true
        keyboard.type("a")
        keyboard.type("b")
        let ctrl = pair(0xffe3)
        let expected = Data([5, 0, 0, 12, 0, 34]) + pair(65) + Data([5, 0, 0, 0, 0, 0])
        let select = ctrl.prefix(8) + pair(97) + ctrl.suffix(8)
        XCTAssertEqual(pointer.drain(), expected + select + pair(98))
        keyboard.paste(String(repeating: "x", count: 65_536))
        pointer.press(point, in: size)
        pointer.release(point, in: size)
        XCTAssertEqual(pointer.drain().count, 65536 + 8 + 32 + 12)
        keyboard.nextControl = true
        pointer.setSize(.zero)
        keyboard.type("late")
        XCTAssertTrue(pointer.drain().isEmpty)
        XCTAssertFalse(keyboard.showing)
        XCTAssertFalse(keyboard.nextControl)
        pointer.finish()
    }

    #if os(macOS)
    func testNativeMacInputCommitsOnceAndRejectsLateEvents() async throws {
        _ = NSApplication.shared
        let frame = NSRect(x: 0, y: 0, width: 600, height: 400)
        let window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let pointer = VNCPointer()
        pointer.setSize(frame.size)
        pointer.setEnabled(true)
        let surface = VNCSurface.MouseSurface(pointer: pointer)
        window.contentView = surface
        XCTAssertTrue(window.firstResponder === surface)
        func event(_ code: UInt16, _ text: String, _ flags: NSEvent.ModifierFlags = []) throws -> NSEvent {
            try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags,
                                          timestamp: 0, windowNumber: window.windowNumber, context: nil,
                                          characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: code))
        }
        surface.keyDown(with: try event(0, "a"))
        XCTAssertEqual(pointer.drain(), pair(97))
        surface.setMarkedText("unfinished", selectedRange: NSRange(), replacementRange: NSRange())
        XCTAssertTrue(pointer.drain().isEmpty)
        surface.insertText("ñ", replacementRange: NSRange())
        surface.keyDown(with: try event(51, "\u{7f}"))
        surface.keyDown(with: try event(123, "\u{f702}", .shift))
        let shift = pair(0xffe1)
        let left = shift.prefix(8) + pair(0xff51) + shift.suffix(8)
        XCTAssertEqual(pointer.drain(), pair(241) + pair(0xff08) + left)
        surface.keyDown(with: try event(0, "a", .command))
        let ctrl = pair(0xffe3)
        XCTAssertEqual(pointer.drain(), ctrl.prefix(8) + pair(97) + ctrl.suffix(8))
        NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: window)
        surface.insertText("late", replacementRange: NSRange())
        XCTAssertTrue(pointer.drain().isEmpty)
        XCTAssertFalse(pointer.enabled)
    }
    #endif
}
