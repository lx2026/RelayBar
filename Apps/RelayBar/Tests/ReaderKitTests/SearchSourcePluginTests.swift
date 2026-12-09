import Composition
import Foundation
import ReaderCore
import XCTest
@testable import ReaderKit

/// A search text source defined only in this test target, mounted through the reader's plugins input as RelayBar mounts
/// its list: library search finds a file by the text it gives, and no line of the app's search code names it. The mobile
/// app's tests mount the same kind of plugin and find the same file through File Search.
enum SampleSearchSource {
  static let ext = "smps"
  static let sourceID = "test-sample-search"
  static let descriptor = PluginDescriptor(
    id: "test-sample-search", title: "Sample Search", summary: "A search source only the tests define.",
    symbol: "testtube.2", isOnByDefault: true, group: PluginHeading(title: "Tests", position: 100), position: 20)
  static let plugin = Plugin(describedBy: descriptor, nodes: [
    .at(ReaderSite.self) { place in
      place == .localRoot ? [FeatureNode("test-sample-search.text") { SampleSearchSourceFeature() }] : []
    }
  ])
}

/// The plugin's feature: a source that reads files of its extension as text, through the search's own access.
struct SampleSearchSourceFeature: Feature {
  @Contribute(ReaderKeys.SearchTextSources.self) var sources
  @MainActor func run(_ context: FeatureContext) async throws {
    try sources.add(SearchTextSourceContribution(
      id: SampleSearchSource.sourceID, order: 5,
      reads: { ($0.file.name as NSString).pathExtension == SampleSearchSource.ext && !$0.file.isOnHost },
      read: { file, access in try await access.text(of: file.file).map { SearchTextResult(text: $0) } }))
  }
}

@MainActor
final class SearchSourcePluginTests: XCTestCase {
  private func names(_ store: LibraryStore) -> [String] { store.searchResults.map(\.photo.name) }

  func testATestOnlySearchSourceMountedThroughThePluginsInputIsReadByLibrarySearch() async throws {
    let root = try makeSearchLibrary(self, [
      "field." + SampleSearchSource.ext: "Notes on a quokka seen at dawn",
      "other.md": "# Other\n",
    ])
    let preferences = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).json")
    addTeardownBlock { try? FileManager.default.removeItem(at: preferences) }
    let composition = ReaderComposition(plugins: ReaderTestHost.plugins + [SampleSearchSource.plugin], preferencesURL: preferences)
    let (store, catalog) = try await openSearchStore(self, root, composition: composition)
    defer { withExtendedLifetime(catalog) {} }
    try await searchAndSettle(store, "quokka")
    XCTAssertEqual(names(store), ["field." + SampleSearchSource.ext])
    XCTAssertEqual(store.searchResults.first?.match, .text(snippet: "Notes on a quokka seen at dawn", line: 1))

    // Without the plugin in the list, the same file is found by its name only.
    let (without, other) = try await openSearchStore(self, root)
    defer { withExtendedLifetime(other) {} }
    try await searchAndSettle(without, "quokka")
    XCTAssertEqual(names(without), [])
    try await searchAndSettle(without, "field")
    XCTAssertEqual(names(without), ["field." + SampleSearchSource.ext])

    let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent().appendingPathComponent("Sources")
    let files = FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil)?
      .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" } ?? []
    XCTAssertFalse(files.isEmpty)
    for url in files {
      let text = try String(contentsOf: url, encoding: .utf8)
      for name in [SampleSearchSource.sourceID, "\"\(SampleSearchSource.ext)\"", "SampleSearchSource"] {
        XCTAssertFalse(text.contains(name), "\(url.lastPathComponent) names \(name)")
      }
    }
  }
}
