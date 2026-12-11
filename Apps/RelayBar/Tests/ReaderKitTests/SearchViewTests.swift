import AppKit
import SwiftData
import SwiftUI
import WebKit
import XCTest
@testable import ReaderViews
@testable import ReaderKit

/// The library column's search in the real views, in an off-screen window: the results list, its rows, the keys in
/// the field and the list, what may take the keyboard from them, and Edit's Find group.
@MainActor
final class SearchViewTests: XCTestCase {
  private func views<T: NSView>(_ type: T.Type, in view: NSView) -> [T] {
    (view as? T).map { [$0] } ?? [] + view.subviews.flatMap { views(type, in: $0) }
  }
  private func key(_ code: UInt16, _ characters: String, window: NSWindow) throws -> NSEvent {
    try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                                   context: nil, characters: characters, charactersIgnoringModifiers: characters, isARepeat: false,
                                   keyCode: code))
  }

  @MainActor private struct Hosted {
    let store: LibraryStore
    let catalog: ModelContainer
    let window: QuietWindow
    let host: NSHostingView<ReaderRootView>
    func settle() async throws {
      for _ in 0..<4 { host.layoutSubtreeIfNeeded(); try await Task.sleep(for: .milliseconds(20)) }
    }
    var field: NSTextField? { host.firstView(NSTextField.self) { $0.identifier == TypingGuard.searchFieldIdentifier } }
    var results: SearchResultsTable? { host.firstView(SearchResultsTable.self) { _ in true } }
    var tree: NSOutlineView? { host.firstView(NSOutlineView.self) { $0.identifier?.rawValue == "ReaderFileTree" } }
  }

  private func hosted(_ files: KeyValuePairs<String, String>, mode: ReaderViewMode = .inspect) async throws -> Hosted {
    let root = try makeSearchLibrary(self, files)
    let (store, catalog) = try await openSearchStore(self, root, mode: mode)
    let host = NSHostingView(rootView: ReaderRootView(store: store, modelContainer: catalog))
    let window = QuietWindow(size: NSSize(width: 1280, height: 740), styleMask: [.titled, .fullSizeContentView])
    window.contentView = host
    window.orderInOffscreen()
    addTeardownBlock { window.orderOut(nil); window.contentView = nil }
    let hosted = Hosted(store: store, catalog: catalog, window: window, host: host)
    try await hosted.settle()
    return hosted
  }

  private let library: KeyValuePairs<String, String> = [
    "notes/harbor-plan.md": "# Plan\n", "a/b/deep.md": "# Deep\n\nThe harbor keeper\nwrites.", "top.md": "# Top\n",
  ]

  func testTheResultsListReplacesTheTreeWhileAQueryIsTypedAndTheFieldStays() async throws {
    let view = try await hosted(library)
    let field = try XCTUnwrap(view.field)
    XCTAssertNotNil(view.tree)
    XCTAssertNil(view.results)
    view.store.searchState.setSearchQuery("harbor")
    try await view.settle()
    XCTAssertNil(view.tree, "The results replace the tree at once")
    XCTAssertTrue(view.field === field, "The field is not made again while someone types")
    try await settleSearch(view.store)
    try await view.settle()
    let table = try XCTUnwrap(view.results)
    XCTAssertEqual(table.numberOfRows, 2)
    let rows = (0..<table.numberOfRows).compactMap { table.view(atColumn: 0, row: $0, makeIfNecessary: true) as? NSTableCellView }
    let labels = rows.map { views(NSTextField.self, in: $0).filter { !$0.isHidden }.map(\.stringValue) }
    XCTAssertEqual(labels.first, ["harbor-plan.md", "notes"], "A name match: the name and its folder")
    XCTAssertEqual(labels.last, ["deep.md", "a/b", "The harbor keeper"], "A text match adds the line it was found on")
    let snippet = try XCTUnwrap(rows.last.flatMap { views(NSTextField.self, in: $0).last })
    let emphasis = snippet.attributedStringValue.attribute(.font, at: 4, effectiveRange: nil) as? NSFont
    XCTAssertEqual(emphasis?.fontDescriptor.symbolicTraits.contains(.bold), true, "The query's word is emphasised")
    XCTAssertEqual(table.rect(ofRow: 0).height, ResultMetrics.nameRowHeight)
    XCTAssertEqual(table.rect(ofRow: 1).height, ResultMetrics.textRowHeight)
    view.store.searchState.clearSearch()
    try await view.settle()
    XCTAssertNotNil(view.tree, "The tree comes back when the search ends")
    XCTAssertNil(view.results)
  }

  func testDownArrowEntersTheListReturnOpensTheRowAndEscapeEndsTheSearchWithTheFocusInTheField() async throws {
    let view = try await hosted(library)
    let store = view.store, window = view.window
    let field = try XCTUnwrap(view.field)
    let top = try XCTUnwrap(store.files(in: "").first { $0.name == "top.md" })
    store.showFile(top)
    XCTAssertTrue(window.makeFirstResponder(field))
    field.stringValue = "harbor"
    field.delegate?.controlTextDidChange?(Notification(name: NSControl.textDidChangeNotification, object: field))
    try await settleSearch(store)
    try await view.settle()
    let coordinator = try XCTUnwrap(field.delegate as? ReaderSearchField.Coordinator)
    let editor = try XCTUnwrap(field.currentEditor() as? NSTextView)
    XCTAssertTrue(coordinator.control(field, textView: editor, doCommandBy: #selector(NSResponder.moveDown(_:))))
    try await view.settle()
    let table = try XCTUnwrap(view.results)
    XCTAssertTrue(window.firstResponder === table, "Down Arrow from the field enters the list")
    XCTAssertEqual(table.selectedRow, 0)
    XCTAssertEqual(store.selectedPhoto?.name, "top.md", "Entering the list opens nothing")
    table.keyDown(with: try key(125, "\u{F701}", window: window))
    XCTAssertEqual(table.selectedRow, 1)
    // Keys that are shortcuts elsewhere do nothing here.
    let files = store.photos.count
    for (code, characters) in [(UInt16(51), "\u{7F}"), (3, "f"), (49, " "), (5, "g")] {
      table.keyDown(with: try key(code, characters, window: window))
    }
    XCTAssertEqual(TypingGuard.field(for: table), .results)
    XCTAssertNil(LibraryActionHost(store: store).windowKey(keyCode: 51, modifiers: [],
                                                           editingText: TypingGuard.field(for: table) != nil))
    XCTAssertEqual(store.photos.count, files)
    XCTAssertEqual(store.selectedPhoto?.name, "top.md")
    table.keyDown(with: try key(36, "\r", window: window))
    try await waitUntil { store.selectedPhoto?.name == "deep.md" }
    XCTAssertEqual(store.searchState.searchMarks, SearchMarks(words: ["harbor"], line: 3))
    try await view.settle()
    let renderer = store.documentRenderer
    try await waitUntil { renderer.displayedDocument?.path == "a/b/deep.md" && renderer.finishedLoads > 0 }
    var marked = 0
    for _ in 0..<100 where marked == 0 {
      marked = try await renderer.webView.evaluateJavaScript("CSS.highlights.get('reader-library-hit')?.size ?? 0",
        in: nil, contentWorld: .defaultClient) as? Int ?? 0
      if marked == 0 { try await Task.sleep(for: .milliseconds(20)) }
    }
    XCTAssertEqual(marked, 1)
    XCTAssertTrue(window.firstResponder === table, "Opening a row leaves the keyboard in the list")
    table.keyDown(with: try key(53, "\u{1B}", window: window))
    try await view.settle()
    XCTAssertFalse(store.searchState.isSearching, "Escape in the list ends the search")
    let responder = window.firstResponder
    XCTAssertEqual(TypingGuard.field(for: responder), .search, "and leaves the focus in the empty field")
    XCTAssertEqual(field.stringValue, "")
    XCTAssertEqual(store.selectedPhoto?.name, "deep.md")
    XCTAssertNotNil(view.tree)
    // Escape in the field ends a search too, and is taken there before the window's own Escape.
    field.stringValue = "plan"
    field.delegate?.controlTextDidChange?(Notification(name: NSControl.textDidChangeNotification, object: field))
    XCTAssertTrue(store.searchState.isSearching)
    let mode = store.viewMode
    XCTAssertTrue(coordinator.control(field, textView: editor, doCommandBy: #selector(NSResponder.cancelOperation(_:))))
    XCTAssertFalse(store.searchState.isSearching)
    XCTAssertEqual(store.viewMode, mode, "The window's Escape did not also run")
    XCTAssertEqual(field.stringValue, "")
  }

  func testKeysTypedInTheFieldOrTheListNeverRunAShortcutAndClosingEitherLeavesBackspaceHarmless() async throws {
    let root = try makeSearchLibrary(self, ["a.md": "# A"])
    let (store, catalog) = try await openSearchStore(self, root)
    defer { withExtendedLifetime(catalog) {} }
    store.showFile(try XCTUnwrap(store.files(in: "").first))
    // Focus left the results list on its own (its rows went away): Backspace is dropped and the field takes the focus.
    var typing = TypingGuard()
    XCTAssertEqual(typing.key(code: 125, focused: .results, wouldAct: false), .pass)
    XCTAssertEqual(typing.key(code: 51, focused: nil, wouldAct: true), .swallow(refocusSearch: true))
    // Escape in the list or the field keeps the guard on; the focus is then in the empty field, where Backspace
    // reaches the field and no shortcut.
    for focused in [TypingGuard.Field.results, .search] {
      var typing = TypingGuard()
      XCTAssertEqual(typing.key(code: 53, focused: focused, wouldAct: false), .pass)
      XCTAssertEqual(typing.key(code: 51, focused: .search, wouldAct: false), .pass)
      XCTAssertNil(LibraryActionHost(store: store).windowKey(keyCode: 51, modifiers: [], editingText: true))
      XCTAssertEqual(typing.key(code: 51, focused: nil, wouldAct: true), .swallow(refocusSearch: true))
    }
    XCTAssertEqual(typing.key(code: 48, focused: .results, wouldAct: false), .pass, "Tab leaves on purpose")
    XCTAssertEqual(typing.key(code: 51, focused: nil, wouldAct: true), .pass)
  }

  func testTheGridAndTheViewerLeaveTheKeyboardWithTheResults() async throws {
    let view = try await hosted(library, mode: .contactSheet)
    let store = view.store, window = view.window
    view.store.searchState.setSearchQuery("zzz")
    try await settleSearch(store)
    try await view.settle()
    let table = try XCTUnwrap(view.results)
    XCTAssertTrue(window.makeFirstResponder(table))
    // Results arriving bring the grid back; it does not take the keyboard from the list.
    store.searchState.setSearchQuery("harbor")
    try await settleSearch(store)
    try await view.settle()
    XCTAssertNotNil(view.host.firstView(MediaCollectionView.self) { _ in true })
    XCTAssertTrue(window.firstResponder === view.results)
  }

  func testPaletteShortcutKeysAndBackspaceLeaveTheFileAlone() async throws {
    let view = try await hosted(library)
    let store = view.store, window = view.window
    let file = try XCTUnwrap(store.files(in: "").first)
    store.showFile(file)
    await store.setShowsRemoteFolders(false)
    let monitor = MediaKeyboardShortcuts.Coordinator(store: store)
    store.presentOpenChooser()
    try await waitUntil { TypingGuard.field(for: window.firstResponder) == .quickOpen }
    let editor = try XCTUnwrap(window.firstResponder as? NSTextView)
    let field = try XCTUnwrap(editor.delegate as? NSTextField)
    let delegate = try XCTUnwrap(field.delegate as? ReaderSearchField.Coordinator)
    let pins = store.favorites
    for (code, characters) in [(UInt16(3), "f"), (49, " "), (123, "\u{f702}"), (124, "\u{f703}"),
                               (51, "\u{7f}"), (117, "\u{f728}")] {
      let event = try key(code, characters, window: window)
      XCTAssertTrue(monitor.handle(event, in: window) === event)
      editor.interpretKeyEvents([event])
    }
    XCTAssertEqual(store.favorites, pins)
    XCTAssertEqual(store.selectedPhoto?.id, file.id)
    XCTAssertNotNil(monitor.handle(try key(53, "\u{1b}", window: window), in: window))
    XCTAssertTrue(delegate.control(field, textView: editor, doCommandBy: #selector(NSResponder.cancelOperation(_:))))
    try await view.settle()
    // Even if the original responder has gone, Backspace cannot become a file shortcut.
    window.makeFirstResponder(nil)
    XCTAssertNil(monitor.handle(try key(51, "\u{7f}", window: window), in: window))
    XCTAssertTrue(FileManager.default.fileExists(atPath: file.url.path))
    XCTAssertEqual(store.selectedPhoto?.id, file.id)
  }

  func testFieldGeometryAtMinimumColumnWidth() async throws {
    let view = try await hosted(library)
    let split = try XCTUnwrap(view.host.firstView(NSSplitView.self) { $0.isVertical })
    let minimum = ColumnSplitView<EmptyView, EmptyView>.minimumFirst
    split.setPosition(minimum, ofDividerAt: 0)
    try await view.settle()
    XCTAssertEqual(split.subviews[0].bounds.width, minimum, accuracy: 1)
    // The column's top row, with Back in it, fits the narrowest column: nothing below it is pushed past an edge.
    let column = split.subviews[0]
    let search = try XCTUnwrap(view.host.firstView(NSTextField.self) { $0.identifier == TypingGuard.searchFieldIdentifier })
    let controlsFrame = try XCTUnwrap(search.superview).convert(try XCTUnwrap(search.superview).bounds, to: column)
    XCTAssertGreaterThanOrEqual(controlsFrame.minX, 8)
    XCTAssertLessThanOrEqual(controlsFrame.maxX, column.bounds.width - 8)
    let photo = try XCTUnwrap(view.store.files(in: "").first)
    view.store.showFile(photo)
    view.store.revealFind()
    try await view.settle()
    for appearance in [NSAppearance.Name.aqua, .darkAqua] {
      view.window.appearance = NSAppearance(named: appearance)
      for identifier in [TypingGuard.searchFieldIdentifier, TypingGuard.findFieldIdentifier] {
        let field = try XCTUnwrap(view.host.firstView(NSTextField.self) { $0.identifier == identifier })
        let controls = try XCTUnwrap(field.superview as? ReaderSearchField.Controls)
        for typed in ["", "report"] {
          if identifier == TypingGuard.searchFieldIdentifier { view.store.searchState.setSearchQuery(typed) }
          else { view.store.documentRenderer.find.setQuery(typed) }
          for focused in [false, true] {
            XCTAssertTrue(view.window.makeFirstResponder(focused ? field : nil))
            try await view.settle()
            XCTAssertEqual(controls.clear.isHidden, typed.isEmpty)
            XCTAssertGreaterThan(field.frame.width, 80)
            XCTAssertLessThan(controls.glyph.frame.maxX, field.frame.minX)
            XCTAssertLessThan(field.frame.maxX, controls.clear.frame.minX)
            if focused {
              let editor = try XCTUnwrap(field.currentEditor())
              let text = controls.convert(editor.visibleRect, from: editor)
              XCTAssertGreaterThan(text.width, 40)
              XCTAssertLessThan(controls.glyph.frame.maxX, text.minX)
              XCTAssertLessThan(text.maxX, controls.clear.frame.minX)
            }
          }
        }
      }
    }
  }

  func testFindFocusReturnsToTheDocumentOnEscape() async throws {
    let view = try await hosted(library)
    view.store.showFile(try XCTUnwrap(view.store.files(in: "").first))
    view.store.revealFind()
    try await view.settle()
    let field = try XCTUnwrap(view.host.firstView(NSTextField.self) { $0.identifier == TypingGuard.findFieldIdentifier })
    let editor = try XCTUnwrap(field.currentEditor() as? NSTextView)
    XCTAssertEqual(TypingGuard.field(for: view.window.firstResponder), .find)
    let delegate = try XCTUnwrap(field.delegate as? ReaderSearchField.Coordinator)
    XCTAssertTrue(delegate.control(field, textView: editor, doCommandBy: #selector(NSResponder.cancelOperation(_:))))
    XCTAssertFalse(view.store.documentRenderer.find.isOpen)
    XCTAssertTrue(DocumentFocus.ownsKeys(view.window.firstResponder))
  }

  func testEditHasOneFindGroupWithFindAndSearchLibrary() async throws {
    let view = try await hosted(library)
    let menus = ReaderMenus(store: view.store)
    let edit = try XCTUnwrap(menus.menus().first { $0.title == "Edit" }?.submenu)
    edit.update()
    let start = try XCTUnwrap(edit.items.firstIndex { $0.title == "Find…" })
    let items = Array(edit.items[start...])
    XCTAssertEqual(items.map(\.title), ["Find…", "Find Next", "Find Previous", "Search Library…"])
    XCTAssertEqual(items.map(\.keyEquivalent), ["f", "g", "g", "f"])
    XCTAssertEqual(items.map { $0.keyEquivalentModifierMask.intersection([.command, .shift, .option, .control]) }, [[.command], [.command], [.command, .shift], [.command, .shift]])
    XCTAssertEqual(items.map(\.isEnabled), [true, false, false, true])
    XCTAssertFalse(edit.items.contains { ["Spelling and Grammar", "Substitutions", "Transformations", "Speech"].contains($0.title) })
  }
}

extension NSView {
  /// The first view of a kind below this one, in order, that passes `test`.
  func firstView<T: NSView>(_ type: T.Type, _ test: (T) -> Bool) -> T? {
    if let view = self as? T, test(view) { return view }
    for child in subviews { if let found = child.firstView(type, test) { return found } }
    return nil
  }
}
