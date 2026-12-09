import SwiftData
import XCTest
@testable import ReaderKit

/// What RelayBar 40 wrote for the reader opens unchanged: its preference document and its catalog.
@MainActor
final class RelayBar40DataTests: XCTestCase {
  private func folder() throws -> URL {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("RelayBar40Data-\(UUID())").resolvingSymlinksInPath()
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    addTeardownBlock { try? FileManager.default.removeItem(at: root) }
    return root
  }

  /// The document as RelayBar 40 wrote it gives back every value, opening it changes nothing, and a save keeps every
  /// key it had.
  func testThePreferenceDocumentOpensIntact() async throws {
    let url = try folder().appendingPathComponent("preferences.json"), rootID = UUID().uuidString
    let written = """
    {
      "preferences" : {
        "display" : {
          "layouts" : {
            "\(rootID)" : "contactSheet"
          },
          "localIncludesSubfolders" : false,
          "showsMediaInfo" : false,
          "showsRemoteFolders" : false,
          "thumbnailWidth" : 240
        },
        "importedDocumentLayouts" : true,
        "lastLibrary" : "\(rootID)",
        "previews" : {
          "markdown" : {
            "enabled" : false,
            "maximumBytes" : 1000
          }
        },
        "recentFiles" : {
          "\(rootID)" : [
            "notes/report.md",
            "a.jpg"
          ]
        }
      },
      "version" : 1
    }
    """
    try Data(written.utf8).write(to: url)
    let composition = ReaderComposition(preferencesURL: url)
    try await composition.start()
    let document = composition.preferences.store.value
    XCTAssertEqual(document.display.layouts, [rootID: .contactSheet])
    XCTAssertFalse(document.display.localIncludesSubfolders)
    XCTAssertFalse(document.display.showsMediaInfo)
    XCTAssertFalse(document.display.showsRemoteFolders)
    XCTAssertEqual(document.display.thumbnailWidth, 240)
    XCTAssertEqual(document.lastLibrary, rootID)
    XCTAssertEqual(document.recentFiles, [rootID: ["notes/report.md", "a.jpg"]])
    // Each format's switch and limit is read into that format's settings.
    XCTAssertEqual(document.preview("markdown"), .init(enabled: false, maximumBytes: 1000))
    XCTAssertEqual(document.pluginSettings.owners, ["preview.markdown"])
    XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), written, "opening it changes nothing")

    try composition.preferences.store.update { $0.display.showsMediaInfo = true }
    let saved = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
    let preferences = try XCTUnwrap(saved["preferences"] as? [String: Any])
    XCTAssertEqual(Set(preferences.keys),
                   ["display", "importedDocumentLayouts", "lastLibrary", "previews", "pluginSettings", "recentFiles"])
    // `previews` stays, empty, so build 44 and earlier still read the document; the limits are the formats' own now.
    XCTAssertEqual((preferences["previews"] as? [String: Any])?.isEmpty, true)
    let reopened = ReaderPreferences(url: url)
    try reopened.load()
    XCTAssertEqual(reopened.store.value.preview("markdown"), .init(enabled: false, maximumBytes: 1000))
    XCTAssertEqual(preferences["importedDocumentLayouts"] as? Bool, true)
    XCTAssertEqual((preferences["display"] as? [String: Any])?["showsMediaInfo"] as? Bool, true)
    await composition.stop()
  }

  /// Any plugin may keep settings in the reader's document: an owner this build does not know, or one that is not a
  /// preview format, loads and is kept as it is; only a known format's limit is checked.
  @MainActor func testSettingsOfAnyOwnerLoadAndAreKept() throws {
    struct Note: Codable, Equatable { var words: [String] }
    var document = ReaderPreferenceDocument()
    document.pluginSettings.set(Note(words: ["kept"]), owner: "comments", default: Note(words: []))
    document.pluginSettings.set("a later format", owner: "preview.future-kind", default: "")
    document.pluginSettings.set(Note(words: ["its own shape"]), owner: "preview.more-images", default: Note(words: []))
    document.pluginSettings.set(Int64(3), owner: "prompt-search", scope: "host", default: Int64(0))
    document.setPreview("markdown", .init(enabled: false, maximumBytes: 1000))
    XCTAssertNoThrow(try document.validate())
    let read = try JSONDecoder().decode(ReaderPreferenceDocument.self, from: JSONEncoder().encode(document))
    XCTAssertNoThrow(try read.validate())
    XCTAssertEqual(read.pluginSettings.value(owner: "comments", default: Note(words: [])), Note(words: ["kept"]))
    XCTAssertEqual(read.pluginSettings.value(owner: "preview.future-kind", default: ""), "a later format")
    XCTAssertEqual(read.pluginSettings.value(owner: "prompt-search", scope: "host", default: Int64(0)), 3)
    XCTAssertEqual(read.preview("markdown"), .init(enabled: false, maximumBytes: 1000))
    var broken = read
    broken.setPreview("markdown", .init(enabled: true, maximumBytes: 0))
    XCTAssertThrowsError(try broken.validate(), "a known format's limit is still checked")
  }

  /// The catalog as RelayBar 40 wrote it, with the same four models, keeps every row when the app's own code opens it,
  /// and its recent folder is listed and available.
  func testTheCatalogOpensIntact() async throws {
    let root = try folder(), url = root.appendingPathComponent("default.store")
    let studio = root.appendingPathComponent("Studio", isDirectory: true)
    try FileManager.default.createDirectory(at: studio, withIntermediateDirectories: true)
    let rootID = UUID(), bookmark = try ReaderCatalogStore.bookmark(for: studio)
    do {
      let written = try ReaderCatalogStore.open(at: url)
      let context = written.mainContext
      context.insert(LibraryRootRecord(id: rootID, displayName: "Studio", bookmarkData: bookmark,
                                       lastOpenedAt: Date(timeIntervalSince1970: 1_800_000_000)))
      context.insert(FavoriteRecord(rootID: rootID, relativePath: "a.jpg", isFavorite: true))
      context.insert(OpenedFileRecord(rootID: rootID, relativePath: "notes.md", openedAt: Date(timeIntervalSince1970: 1_800_000_100)))
      context.insert(FolderBaselineRecord(rootID: rootID, folderPath: "", baseline: Date(timeIntervalSince1970: 1_800_000_050)))
      try context.save()
    }

    let container = try ReaderCatalogStore.open(at: url)
    let context = container.mainContext
    let roots = try context.fetch(FetchDescriptor<LibraryRootRecord>())
    XCTAssertEqual(roots.map(\.id), [rootID])
    XCTAssertEqual(roots.first?.bookmarkData, bookmark)
    XCTAssertEqual(roots.first?.lastOpenedAt, Date(timeIntervalSince1970: 1_800_000_000))
    XCTAssertEqual(try context.fetch(FetchDescriptor<FavoriteRecord>()).map(\.relativePath), ["a.jpg"])
    XCTAssertEqual(try context.fetch(FetchDescriptor<OpenedFileRecord>()).map(\.openedAt), [Date(timeIntervalSince1970: 1_800_000_100)])
    XCTAssertEqual(try context.fetch(FetchDescriptor<FolderBaselineRecord>()).map(\.baseline), [Date(timeIntervalSince1970: 1_800_000_050)])

    let suite = "RelayBar40Data.\(UUID())", defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
    let store = LibraryStore(defaults: defaults)
    await store.start(modelContext: context)
    XCTAssertEqual(store.recentFolders.map(\.id), [rootID])
    XCTAssertEqual(store.recentFolders.first?.name, "Studio")
    XCTAssertEqual(store.recentFolders.first?.available, true)
    await store.shutdown()
    _ = container
  }
}
