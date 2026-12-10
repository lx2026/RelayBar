import AppKit
import Composition
import Foundation
import SwiftData
import XCTest
@testable import ReaderKit

/// A library opened on a temporary folder, as a person opens one, for tests in more than one file: the reader's
/// plugin tests and the Notebook and Table tests.
@MainActor
extension XCTestCase {
  /// Opens a temporary folder holding `files` as a library, with `plugins`, and answers the store and the folder.
  func openLibraryFolder(_ files: [String: Data], plugins: [Plugin] = ReaderTestHost.plugins) async throws
    -> (store: LibraryStore, root: URL) {
    let temporary = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let root = temporary.appendingPathComponent("Tables")
    addTeardownBlock { try? FileManager.default.removeItem(at: temporary) }
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    for (name, data) in files { try data.write(to: root.appendingPathComponent(name)) }
    let model = try ModelContainer(for: LibraryRootRecord.self, FavoriteRecord.self,
      configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    addTeardownBlock { withExtendedLifetime(model) {} }
    let id = UUID()
    let bookmark = try root.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
    model.mainContext.insert(LibraryRootRecord(id: id, displayName: root.lastPathComponent, bookmarkData: bookmark))
    try model.mainContext.save()
    let suite = "ReaderTables.\(UUID())"
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
    let store = LibraryStore(defaults: defaults, previews: ReaderComposition(plugins: plugins).startingWith(subfolders: false))
    await store.start(modelContext: model.mainContext)
    addTeardownBlock { await store.shutdown() }
    await store.openRecent(id)
    return (store, root)
  }

  /// The listed file `name` of the open library.
  func listedFile(_ name: String, in store: LibraryStore) throws -> PhotoItem {
    try XCTUnwrap(store.visiblePhotos.first { $0.name == name })
  }

  /// Shows `photo` as the file view does and waits until its page is drawn, failing with the reader's error if it is
  /// not; answers the error and the text of the page's `article pre`, nil for a page that has none.
  func showSettled(_ photo: PhotoItem, in store: LibraryStore) async throws -> (error: String?, text: String?) {
    let renderer = store.documentRenderer
    let window = QuietWindow(size: NSSize(width: 700, height: 500), styleMask: [.titled])
    window.contentView = renderer.webView
    defer { window.contentView = nil }
    store.showFile(photo)
    let path = store.documentPath(photo), location = store.documentLocation
    store.previews.showDocument(photo, path: path, location: try XCTUnwrap(location))
    try await waitUntil(seconds: 10, failing: "\(photo.name) is drawn: \(renderer.error ?? "no error")") {
      renderer.isShowing(path: path, location: location)
    }
    let text = try await renderer.webView.evaluateJavaScript("document.querySelector('article pre')?.textContent ?? null") as? String
    return (renderer.error, text)
  }
}
