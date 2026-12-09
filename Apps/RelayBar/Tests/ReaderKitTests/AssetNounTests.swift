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
        XCTAssertEqual(catalog.facts(forName: name).definition.assetNoun != nil, AssetCompanionNames.isPrimary(name),
                       "\(label): \(name)")
      }
    }
  }

  func testTheHelpNamesTheKindsAsItDid() {
    let kinds = ReaderComposition.fixture().kinds.definitions
    XCTAssertEqual(kinds.filter { $0.pairing == .media }.compactMap(\.assetNoun?.one), ["image", "video"])
    XCTAssertEqual(kinds.compactMap(\.assetNoun?.many), ["images", "videos", "Markdown", "HTML"])
  }
}
