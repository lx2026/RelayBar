import AppKit
import SwiftData
import XCTest
@testable import ReaderKit

/// The comment editor is its own kind of field: every key typed in it stays there, Return adds a line, and
/// Command-Z undoes typing, never the last Trash.
@MainActor
final class CommentEditorKeysTests: XCTestCase {
  private var catalogs: [ModelContainer] = []

  private func key(_ code: UInt16, _ characters: String, _ modifiers: NSEvent.ModifierFlags = [], window: NSWindow) throws -> NSEvent {
    try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0,
      windowNumber: window.windowNumber, context: nil, characters: characters, charactersIgnoringModifiers: characters,
      isARepeat: false, keyCode: code))
  }

  private func listing(_ root: URL) -> [String] {
    let names = FileManager.default.enumerator(atPath: root.path)?.allObjects as? [String] ?? []
    return names.sorted()
  }

  func testTypingEveryShortcutKeyChangesNoFileAndUndoStaysInTheEditor() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("ReaderCommentKeys-\(UUID())")
    let trash = FileManager.default.temporaryDirectory.appendingPathComponent("ReaderCommentKeysTrash-\(UUID())")
    for folder in [root, trash] { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
    addTeardownBlock { try? FileManager.default.removeItem(at: root); try? FileManager.default.removeItem(at: trash) }
    for name in ["a.md", "b.md", "c.png"] { try Data("fixture".utf8).write(to: root.appendingPathComponent(name)) }
    // Trash moves into a folder of the test's own, so Undo Trash has something it could restore.
    var operations = ReaderLocalFileOperations()
    operations.trash = { photos, progress in
      await BatchTrash.move(photos, operation: { source in
        let destination = trash.appendingPathComponent(source.lastPathComponent)
        try FileManager.default.moveItem(at: source, to: destination)
        return destination
      }, progress: progress)
    }
    let restores = Counter()
    operations.restore = { files in restores.increment(); return BatchTrash.restore(files) }
    let suite = "ReaderCommentKeys.\(UUID())", defaults = UserDefaults(suiteName: suite)!
    addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
    let model = try ModelContainer(for: LibraryRootRecord.self, FavoriteRecord.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    catalogs.append(model)
    let store = LibraryStore(defaults: defaults, previews: ReaderComposition(fileFeatures: ReaderFileFeatures(operations: operations)))
    await store.start(modelContext: model.mainContext)
    await store.openRoot(root)
    for _ in 0..<400 where store.visiblePhotos.count < 3 || store.isScanning { try await Task.sleep(for: .milliseconds(5)) }
    store.selectFile(try XCTUnwrap(store.visiblePhotos.first { $0.name == "a.md" }))
    store.deleteSelected()
    for _ in 0..<400 where !store.canUndoTrash { try await Task.sleep(for: .milliseconds(5)) }
    XCTAssertTrue(store.canUndoTrash)
    let before = listing(root)

    let window = QuietWindow(size: NSSize(width: 400, height: 200), styleMask: [.titled])
    let (scroll, editor) = CommentTextView.make()
    scroll.frame = NSRect(x: 0, y: 0, width: 400, height: 200)
    window.contentView = scroll
    defer { window.contentView = nil }
    XCTAssertTrue(window.makeFirstResponder(editor))
    var cancelled = false, saved = false
    editor.onCancel = { cancelled = true }
    editor.onSave = { saved = true }
    XCTAssertEqual(TypingGuard.field(for: editor), .comment)

    var guardState = TypingGuard()
    // Every key that is a shortcut outside a text control: Backspace, Command-Backspace and Forward Delete delete,
    // F pins, Space selects, the arrows move between files; and Return, which leaves an ordinary field.
    let shortcuts: [(UInt16, String, NSEvent.ModifierFlags)] = [
      (51, "\u{7f}", []), (117, "\u{F728}", []), (51, "\u{7f}", [.command]), (117, "\u{F728}", [.command]),
      (3, "f", []), (49, " ", []), (5, "g", []), (123, "\u{F702}", []), (124, "\u{F703}", []), (3, "F", [.shift]),
      (0, "a", []), (36, "\r", []), (7, "x", []),
    ]
    for (code, characters, modifiers) in shortcuts {
      // While the editor has the keyboard nothing is a shortcut, and the guard lets the key through to it.
      XCTAssertNil(MediaKeyAction.resolve(keyCode: code, modifiers: modifiers, viewing: true,
                                          editingText: TypingGuard.field(for: window.firstResponder) != nil, selecting: true))
      XCTAssertEqual(guardState.key(code: code, focused: .comment, wouldAct: true), .pass)
      editor.keyDown(with: try key(code, characters, modifiers, window: window))
    }
    XCTAssertEqual(editor.string, "f gFa\nx", "every key was typed into the editor, and Return added a line")
    // Had the editor lost the keyboard on its own, the next shortcut would be dropped, not run.
    XCTAssertEqual(guardState.key(code: 51, focused: nil, wouldAct: true), .swallow(refocusSearch: false))

    let typed = editor.string
    editor.keyDown(with: try key(51, "\u{7f}", window: window))
    XCTAssertEqual(editor.string.count, typed.count - 1, "Backspace deletes a character")
    XCTAssertTrue(editor.performKeyEquivalent(with: try key(6, "z", .command, window: window)), "the editor answers Command-Z itself")
    XCTAssertNotEqual(editor.string, String(typed.dropLast()), "Command-Z undid typing")
    XCTAssertTrue(editor.performKeyEquivalent(with: try key(6, "z", [.command, .shift], window: window)))
    XCTAssertTrue(editor.performKeyEquivalent(with: try key(36, "\r", .command, window: window)))
    XCTAssertTrue(saved, "Command-Return saves")
    editor.keyDown(with: try key(53, "\u{1b}", window: window))
    XCTAssertTrue(cancelled, "Escape cancels")
    var leaving = TypingGuard()
    _ = leaving.key(code: 36, focused: .comment, wouldAct: false)
    XCTAssertEqual(leaving.key(code: 51, focused: nil, wouldAct: true), .swallow(refocusSearch: false), "Return does not leave the editor")
    _ = leaving.key(code: 53, focused: .comment, wouldAct: false)
    XCTAssertEqual(leaving.key(code: 51, focused: nil, wouldAct: true), .pass, "Escape leaves it")

    XCTAssertEqual(listing(root), before, "no file in the library changed")
    XCTAssertEqual(restores.value, 0, "Undo Trash never ran")
    XCTAssertTrue(store.canUndoTrash)
    await store.shutdown()
  }
}

private final class Counter: @unchecked Sendable {
  private let lock = NSLock()
  private var count = 0
  var value: Int { lock.withLock { count } }
  func increment() { lock.withLock { count += 1 } }
}
