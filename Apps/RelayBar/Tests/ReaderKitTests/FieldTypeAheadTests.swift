import AppKit
import XCTest
@testable import ReaderKit

/// Letters typed after Find… and before the find field has the focus reach the field. The window is never shown.
@MainActor
final class FieldTypeAheadTests: XCTestCase {
  private func key(_ characters: String, in window: NSWindow, modifiers: NSEvent.ModifierFlags = []) -> NSEvent {
    NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0,
                     windowNumber: window.windowNumber, context: nil, characters: characters,
                     charactersIgnoringModifiers: characters, isARepeat: false, keyCode: 0)!
  }

  func testLettersTypedBeforeTheFieldHasTheFocusArePutIntoIt() throws {
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 100), styleMask: [.titled],
                          backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    let other = NSView(frame: NSRect(x: 0, y: 0, width: 10, height: 10))
    let field = NSTextField(frame: NSRect(x: 20, y: 20, width: 200, height: 24))
    field.identifier = TypingGuard.findFieldIdentifier
    window.contentView?.addSubview(other)
    window.contentView?.addSubview(field)
    let typeAhead = FieldTypeAhead(field: TypingGuard.findFieldIdentifier)
    typeAhead.begin(in: window)
    XCTAssertTrue(typeAhead.isHolding)
    for letter in "rel" { XCTAssertNil(typeAhead.take(key(String(letter), in: window)), "\(letter) is held") }
    let command = key("g", in: window, modifiers: .command)
    XCTAssertTrue(typeAhead.take(key("x", in: NSWindow())) != nil, "a key for another window goes on")
    XCTAssertTrue(window.makeFirstResponder(field))
    typeAhead.tick()
    XCTAssertFalse(typeAhead.isHolding, "the hold ends once the field has the focus")
    XCTAssertEqual(field.currentEditor()?.string, "rel")
    XCTAssertTrue(typeAhead.take(command) === command, "nothing is held once the hold ended")

    // With the field already focused nothing is held; a command key ends a hold and goes on.
    typeAhead.begin(in: window)
    XCTAssertFalse(typeAhead.isHolding)
    window.makeFirstResponder(nil)
    typeAhead.begin(in: window)
    XCTAssertTrue(typeAhead.take(command) === command)
    XCTAssertFalse(typeAhead.isHolding)
  }
}
