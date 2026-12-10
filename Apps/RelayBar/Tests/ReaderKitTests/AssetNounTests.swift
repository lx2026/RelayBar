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

  /// A kind declared only in this test, whose files Archive and Delete act on: the reader offers both commands for its
  /// file and archives it, names it in the help with its own word, and without the declaration offers neither. The
  /// broker's and the host helper's half is in `RemoteFileBrokerTests` and `ReaderRemoteHelperTests`.
  func testAKindThatDeclaresItIsArchivedAndDeletedWithNoChangeToTheStore() async {
    let work = FileWork(), part = FileMutations(work: work), host = FakeContext(), index = FakeFolderIndex()
    let archiving = FakeArchiving(work: work)
    index.services = LibraryServices(removal: FakeRemoval(final: false, work: work), archiving: archiving)
    let sample = FakeContext.file("a.\(TestOnlyKind.ext)"), other = FakeContext.file("b.zip")
    host.folderIndex = index; host.photos = [sample, other]; host.actionPhotos = [sample]; host.selectionID = sample.id
    host.canActOnRow = true
    part.attach(host, exports: FakeExports(), scans: FakeScans())

    XCTAssertFalse(part.canDelete || part.canArchive || part.canDelete(sample),
                   "without the declaration the built-in kinds leave it out")
    XCTAssertEqual(part.groupedActionHelp, "Archive and delete are available for images, videos, Markdown and HTML.")

    host.kinds = KindCatalog(BuiltInKinds.catalog.definitions + [TestOnlyKind.definition])
    XCTAssertTrue(part.canDelete && part.canArchive)
    XCTAssertTrue(part.canDelete(sample), "its row offers Delete too")
    XCTAssertNil(part.groupedActionHelp)
    host.actionPhotos = [sample, other]
    XCTAssertEqual(part.groupedActionHelp,
                   "Archive and delete are available for images, videos, Markdown, HTML and samples.")
    host.actionPhotos = [sample]
    await part.archiveSelection()
    XCTAssertEqual(archiving.asked.map(\.ids), [[sample.id]])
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
