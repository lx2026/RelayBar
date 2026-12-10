import AppKit
import XCTest
@testable import ReaderKit
@testable import ReaderViews

/// Keys as the keyboard sends them and the sidebar tree's rows, for tests that press keys or click rows off screen.
@MainActor
enum TreeKeys {
  static func settle(_ store: LibraryStore) async throws {
    for _ in 0..<200 {
      await Task.yield()
      if !store.fileWork.isFileOperation, !store.scans.isScanning, !store.isReadingFolder { break }
      try await Task.sleep(for: .milliseconds(5))
    }
    try await Task.sleep(for: .milliseconds(20))
  }


  /// A key as the keyboard sends it: its characters come from the key code, the modifiers and the keyboard layout.
  static func keyEvent(_ code: UInt16, _ modifiers: NSEvent.ModifierFlags) -> NSEvent? {
    guard let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: true) else { return nil }
    var flags: CGEventFlags = []
    if modifiers.contains(.command) { flags.insert(.maskCommand) }
    if modifiers.contains(.shift) { flags.insert(.maskShift) }
    if modifiers.contains(.option) { flags.insert(.maskAlternate) }
    if modifiers.contains(.control) { flags.insert(.maskControl) }
    event.flags = flags
    return NSEvent(cgEvent: event)
  }


  static func rowIndex(_ name: String, in outline: NSOutlineView) -> Int? {
    (0..<outline.numberOfRows).first { (outline.item(atRow: $0) as? FileTree.Coordinator.Node)?.name == name }
  }

  static func outline(in view: NSView) -> NSOutlineView? {
    if let outline = view as? NSOutlineView { return outline }
    for child in view.subviews { if let found = outline(in: child) { return found } }
    return nil
  }
}

}

/// An outline whose clicked row is the one a test names, for the tree's double click.
final class ClickedOutline: NSOutlineView {
  var node: Any?
  override var clickedRow: Int { node == nil ? -1 : 0 }
  override func item(atRow row: Int) -> Any? { row == 0 ? node : nil }
}
