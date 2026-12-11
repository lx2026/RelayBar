@testable import DocumentReview
import XCTest
@testable import ReaderKit

/// Files on this Mac whose names start with a combining mark. "/" and the mark after it are one Swift character, so a
/// root cut off by character count takes the mark with it. APFS keeps `x.md` and U+0301 `x.md` as two names (they are
/// not canonically equivalent), so a real folder can hold both.
final class LocalPathBytesTests: XCTestCase {
  private let mark = "\u{301}"

  private func library() throws -> URL {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("ReaderPathBytes-\(UUID())")
      .resolvingSymlinksInPath().standardizedFileURL
    let fm = FileManager.default
    for folder in ["d", mark + "d"] { try fm.createDirectory(at: root.appendingPathComponent(folder), withIntermediateDirectories: true) }
    for path in ["x.md", mark + "x.md", "d/x.md", mark + "d/x.md"] {
      try Data("# \(path)\n\nText.\n".utf8).write(to: root.appendingPathComponent(path))
    }
    addTeardownBlock { try? FileManager.default.removeItem(at: root) }
    return root
  }

  private func contents(_ url: URL) -> String { (try? String(contentsOf: url, encoding: .utf8)) ?? "" }

  func testAScanGivesEachFileItsOwnRelativePathNameAndIdentity() throws {
    let root = try library()
    let photos = try FileScanner.scan(rootURL: root, rootID: UUID()).photos
    XCTAssertEqual(Set(photos.map(\.relativePath.pathKey)),
                   Set(["x.md", mark + "x.md", "d/x.md", mark + "d/x.md"].map(\.pathKey)))
    XCTAssertEqual(Set(photos.map(\.id)).count, 4, "Two files shared one identity")
    for photo in photos {
      // What the reader shows and opens is the file that is there, under its own name.
      XCTAssertTrue(contents(photo.url).hasPrefix("# " + photo.relativePath + "\n"), photo.relativePath)
      XCTAssertTrue(photo.name.isSamePath((photo.relativePath as NSString).lastPathComponent), photo.relativePath)
      XCTAssertTrue(try AssetPaths.below(root, relativePath: photo.relativePath).path.isSamePath(photo.url.standardizedFileURL.path),
                    photo.relativePath)
    }
    let marked = try XCTUnwrap(photos.first { $0.relativePath.isSamePath(mark + "d/x.md") })
    XCTAssertTrue(marked.folderRelativePath.isSamePath(mark + "d"))
  }

  func testOneFolderAtATimeGivesTheSamePaths() throws {
    let root = try library(), id = UUID()
    let top = try FileScanner.directory(rootURL: root, rootID: id, path: "")
    XCTAssertEqual(Set(top.photos.map(\.relativePath.pathKey)), Set(["x.md", mark + "x.md"].map(\.pathKey)))
    XCTAssertEqual(Set(top.rootFolder.children.map(\.relativePath.pathKey)), Set(["d", mark + "d"].map(\.pathKey)))
    let below = try FileScanner.directory(rootURL: root, rootID: id, path: mark + "d")
    XCTAssertEqual(below.photos.map(\.relativePath.pathKey), [(mark + "d/x.md").pathKey])
    XCTAssertTrue(contents(try XCTUnwrap(below.photos.first).url).hasPrefix("# \(mark)d/x.md"))
  }

  func testAFolderChangeIsReportedUnderItsOwnPath() {
    let root = "/Library/Notes"
    XCTAssertEqual(LocalFolderIndex.relative(root + "/" + mark + "x.md", root: root), mark + "x.md")
    XCTAssertEqual(LocalFolderIndex.relative(root + "/" + mark + "d/x.md", root: root), mark + "d/x.md")
    XCTAssertEqual(LocalFolderIndex.relative(root, root: root), "")
    XCTAssertNil(LocalFolderIndex.relative("/Library/Notesx/x.md", root: root))
    // This Mac's file systems take two spellings of a folder's name as one folder, as these checks always have.
    XCTAssertEqual(LocalFolderIndex.relative("/Library/Note\u{301}s/x.md", root: "/Library/Not\u{e9}s"), "x.md")
  }

  func testArchiveCommentsAndTrashActOnTheFileChosen() async throws {
    let root = try library()
    let rootID = UUID()
    let photos = try FileScanner.scan(rootURL: root, rootID: rootID).photos
    for chosen in [mark + "x.md", mark + "d/x.md"] {
      let photo = try XCTUnwrap(photos.first { $0.relativePath.isSamePath(chosen) }, chosen)
      let namesake = root.appendingPathComponent(chosen.droppingPathPrefix(mark))
      try ArchiveService.archive(photo, root: root)
      XCTAssertFalse(FileManager.default.fileExists(atPath: photo.url.path), chosen)
      XCTAssertTrue(contents(namesake).hasPrefix("# " + chosen.droppingPathPrefix(mark)), "The namesake was moved")
      let archived = try XCTUnwrap(ArchiveService.load(root: root, rootID: rootID).photos.first { $0.relativePath.isSamePath(chosen) })
      try ArchiveService.restore(archived, root: root)
      XCTAssertTrue(contents(photo.url).hasPrefix("# " + chosen), chosen)
    }

    let storage = LocalCommentStorage(root: root)
    let facts = CommentDocumentFacts(name: "x.md", sha256: "abc", modified: Date(timeIntervalSince1970: 1_795_000_000))
    for chosen in [mark + "x.md", mark + "d/x.md"] {
      let photo = try XCTUnwrap(photos.first { $0.relativePath.isSamePath(chosen) })
      let comment = ReaderComment(id: chosen, created: Date(timeIntervalSince1970: 1_795_000_100), body: "Here.",
        quote: CommentQuote(exact: "Text.", prefix: "", suffix: ""), lines: CommentLineRange(start: 3, end: 3))
      _ = try storage.apply(.add(comment), documentPath: photo.relativePath, document: facts, lines: [:])
      let file = root.appendingPathComponent(CommentsFile.path(for: chosen))
      XCTAssertTrue(FileManager.default.fileExists(atPath: file.path), chosen)
    }
    XCTAssertEqual(try storage.read(documentPath: "x.md").state, .none)
    XCTAssertEqual(try storage.read(documentPath: "d/x.md").state, .none)

    let trash = FileManager.default.temporaryDirectory.appendingPathComponent("ReaderPathBytesTrash-\(UUID())")
    try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)
    addTeardownBlock { try? FileManager.default.removeItem(at: trash) }
    let chosen = try XCTUnwrap(photos.first { $0.relativePath.isSamePath(mark + "d/x.md") })
    let result = await BatchTrash.move([chosen], operation: { source in
      let destination = trash.appendingPathComponent(UUID().uuidString)
      try FileManager.default.moveItem(at: source, to: destination)
      return destination
    })
    XCTAssertEqual(result.successes.count, 1)
    for path in ["x.md", mark + "x.md", "d/x.md"] {
      XCTAssertTrue(contents(root.appendingPathComponent(path)).hasPrefix("# " + path), path)
    }
    XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent(mark + "d/x.md").path))
  }
}
