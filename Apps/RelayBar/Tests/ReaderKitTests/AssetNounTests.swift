import AssetGrouping
import Foundation
import PreviewSupport
import ReaderCore
import XCTest
@testable import ReaderKit

/// Archive and Delete learn from the kinds which files they act on and what to call them, so the store's parts name
/// no kind. What the kinds say is what the reader said before it asked them.
@MainActor
final class AssetNounTests: XCTestCase {
  func testTheKindsAnswerWhichFilesArchiveAndDeleteActOnAsTheExtensionListDid() {
    let catalogs = [("built-in", BuiltInKinds.catalog), ("the reader's", ReaderComposition.fixture().kinds)]
    for (label, catalog) in catalogs {
      let extensions = Set(catalog.definitions.flatMap(\.extensions)).union(catalog.additions.flatMap(\.extensions))
        .union(PreviewFileTypes.coreImages).union(PreviewFileTypes.video).union(PreviewFileTypes.markdown)
        .union(PreviewFileTypes.html).union(KindAddition.shipped.flatMap(\.extensions)).union(["zip", "txt", "", "MD", "JPG"])
      XCTAssertGreaterThan(extensions.count, 30, label)
      for ext in extensions.sorted() {
        let name = ext.isEmpty ? "README" : "a." + ext
        XCTAssertEqual(catalog.archivedWithCompanions(name: name), AssetCompanionNames.isPrimary(name), "\(label): \(name)")
      }
      XCTAssertEqual(catalog.archivedExtensions, extensions.filter { !$0.isEmpty && $0 == $0.lowercased() && AssetCompanionNames.isPrimary("a." + $0) },
                     label)
    }
  }

  func testTheHelpNamesTheKindsAsItDid() {
    let kinds = ReaderComposition.fixture().kinds.definitions
    XCTAssertEqual(kinds.filter { $0.pairing == .media }.compactMap(\.assetNoun?.one), ["image", "video"])
    XCTAssertEqual(kinds.compactMap(\.assetNoun?.many), ["images", "videos", "Markdown", "HTML"])
  }

}

/// A kind no plugin ships, declaring that Archive and Delete act on its files.
enum TestOnlyKind {
  static let ext = "smpk"
  static let definition = FileKindDefinition(
    id: "test-only-sample", extensions: [ext], viewer: .page, title: "Samples", typeName: { _ in "Sample" },
    words: { _ in "sample" }, symbol: "doc", listGlyph: "doc", group: .other, archivedWithCompanions: true,
    assetNoun: AssetNoun("sample", "samples"))
}
