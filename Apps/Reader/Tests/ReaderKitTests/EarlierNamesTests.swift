import AppKit
import SwiftUI
@testable import DocumentReview
import XCTest
@testable import ReaderKit
@testable import ReaderViews

/// What an earlier build wrote under the earlier app's names: comments, the archive and the split view's sizes. Each is
/// renamed in place to the current name, read where it is when that fails, and left alone when both names are there.
final class EarlierNamesTests: XCTestCase {
  private let fm = FileManager.default
  private let earlierAbout = "Review comments made in Frame on the document below. Each comment quotes the passage it is attached to. Lines are 1-based lines of the document's source as it was when this file was last written. " + CommentsFile.answerInstructions

  private func library() throws -> URL {
    let root = fm.temporaryDirectory.appendingPathComponent("ReaderEarlierNames-\(UUID())").resolvingSymlinksInPath()
    try fm.createDirectory(at: root.appendingPathComponent("notes"), withIntermediateDirectories: true)
    for name in ["report.md", "plan.md"] {
      try Data("# \(name)\n\nIn the third quarter revenue grew 40% year over year.\n".utf8)
        .write(to: root.appendingPathComponent("notes/\(name)"))
    }
    addTeardownBlock { [fm] in
      // Undo any read-only folder first, so the whole fixture can go.
      for folder in (fm.enumerator(atPath: root.path)?.allObjects as? [String] ?? []) + [""] {
        try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: root.appendingPathComponent(folder).path)
      }
      try? fm.removeItem(at: root)
    }
    return root
  }

  private func quoted(_ text: String) -> String { String(decoding: try! JSONEncoder().encode(text), as: UTF8.self) }

  /// A comments file as an earlier build wrote it.
  private func earlierFile(_ body: String, about: String? = nil) -> Data {
    let about = about ?? earlierAbout
    return Data("""
    {
      "format": "frame-comments",
      "version": 1,
      "about": \(quoted(about)),
      "document": {"name": "report.md", "path": "../../report.md"},
      "comments": [{"id": "one", "status": "open", "body": \(quoted(body)), "quote": {"exact": "revenue grew"}, "view": "rendered"}]
    }

    """.utf8)
  }

  private func write(_ data: Data, _ path: String, in root: URL) throws {
    let url = root.appendingPathComponent(path)
    try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try data.write(to: url)
  }

  private func contents(_ path: String, in root: URL) -> [String: Data] {
    let folder = root.appendingPathComponent(path)
    let names = (try? fm.contentsOfDirectory(atPath: folder.path)) ?? []
    return Dictionary(uniqueKeysWithValues: names.map { ($0, (try? Data(contentsOf: folder.appendingPathComponent($0))) ?? Data()) })
  }

  private let facts = CommentDocumentFacts(name: "report.md", sha256: "abc")
  private func comment(_ id: String) -> ReaderComment {
    ReaderComment(id: id, body: "Added", quote: CommentQuote(exact: "revenue grew"))
  }

  // MARK: The rule

  func testTheRuleUsesTheCurrentNameFirstAndRenamesOnlyAnEarlierOneThatIsAlone() {
    XCTAssertEqual(EarlierNames.step(".relaybar", present: { _ in false }), .use(".relaybar"))
    XCTAssertEqual(EarlierNames.step(".relaybar", present: { $0 == ".relaybar" }), .use(".relaybar"))
    XCTAssertEqual(EarlierNames.step(".relaybar", present: { _ in true }), .use(".relaybar"), "both: the current one")
    XCTAssertEqual(EarlierNames.step(".relaybar", present: { $0 == ".frame" }), .rename(".frame", to: ".relaybar"))
    XCTAssertEqual(EarlierNames.both(CommentsFile.folder), [".relaybar", ".frame"])
    XCTAssertEqual(EarlierNames.both(CommentsFile.format), ["relaybar-comments", "frame-comments"])
    XCTAssertEqual(EarlierNames.earlier(CommentsFile.about), earlierAbout, "the earlier default, word for word")
    XCTAssertEqual(EarlierNames.earlier(ColumnSplitView<EmptyView, EmptyView>.autosaveName), "Frame.Workspace.Sidebar.v2")
  }

  // MARK: Comments

  func testAReadOnlyFolderWithTheEarlierNameIsReadWhereItIs() throws {
    let root = try library()
    let earlier = earlierFile("Kept")
    try write(earlier, "notes/.frame/comments/report.md.json", in: root)
    for folder in ["notes", "notes/.frame", "notes/.frame/comments"] {
      try fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: root.appendingPathComponent(folder).path)
    }
    let storage = LocalCommentStorage(root: root)
    let snapshot = try storage.read(documentPath: "notes/report.md")
    XCTAssertEqual(snapshot.state.comments.map(\.body), ["Kept"])
    XCTAssertNotNil(try storage.stamp(documentPath: "notes/report.md"))
    XCTAssertEqual(contents("notes/.frame/comments", in: root), ["report.md.json": earlier], "nothing changed")
    XCTAssertFalse(fm.fileExists(atPath: root.appendingPathComponent("notes/.relaybar").path))
  }

  func testWithBothFoldersTheCurrentFileIsUsedAndTheEarlierOneLeftAlone() throws {
    let root = try library()
    let earlier = earlierFile("Earlier")
    try write(earlier, "notes/.frame/comments/report.md.json", in: root)
    var current = CommentsFile(document: facts)
    try current.apply(.add(comment("current")))
    try write(try current.encoded(), "notes/.relaybar/comments/report.md.json", in: root)
    let storage = LocalCommentStorage(root: root)
    XCTAssertEqual(try storage.read(documentPath: "notes/report.md").state.comments.map(\.id), ["current"])
    _ = try storage.apply(.add(comment("two")), documentPath: "notes/report.md", document: facts, lines: [:])
    XCTAssertEqual(contents("notes/.frame/comments", in: root), ["report.md.json": earlier], "the earlier file is untouched")
    XCTAssertEqual(try storage.read(documentPath: "notes/report.md").state.comments.map(\.id), ["current", "two"])
  }

  func testWithBothFoldersADocumentWhoseFileIsOnlyInTheEarlierOneHasItMovedAcross() throws {
    let root = try library()
    let report = earlierFile("Report"), plan = earlierFile("Plan")
    try write(report, "notes/.frame/comments/report.md.json", in: root)
    try write(plan, "notes/.frame/comments/plan.md.json", in: root)
    // The current folder is there without its comments folder.
    try fm.createDirectory(at: root.appendingPathComponent("notes/.relaybar"), withIntermediateDirectories: true)
    let storage = LocalCommentStorage(root: root)
    XCTAssertEqual(try storage.read(documentPath: "notes/plan.md").state.comments.map(\.body), ["Plan"])
    XCTAssertEqual(contents("notes/.relaybar/comments", in: root), ["plan.md.json": plan], "moved, byte for byte")
    XCTAssertEqual(contents("notes/.frame/comments", in: root), ["report.md.json": report], "the other document's file stays")
  }

  func testWithBothFoldersAFileThatCannotBeMovedIsReadWhereItIs() throws {
    let root = try library()
    let plan = earlierFile("Plan")
    try write(plan, "notes/.frame/comments/plan.md.json", in: root)
    try fm.createDirectory(at: root.appendingPathComponent("notes/.relaybar/comments"), withIntermediateDirectories: true)
    try fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: root.appendingPathComponent("notes/.frame/comments").path)
    let storage = LocalCommentStorage(root: root)
    XCTAssertEqual(try storage.read(documentPath: "notes/plan.md").state.comments.map(\.body), ["Plan"])
    XCTAssertEqual(contents("notes/.frame/comments", in: root), ["plan.md.json": plan])
    XCTAssertEqual(contents("notes/.relaybar/comments", in: root), [:])
  }

  func testALinkWithTheEarlierNameIsNeitherRenamedNorFollowed() throws {
    let root = try library()
    let elsewhere = root.appendingPathComponent("elsewhere")
    try write(earlierFile("Elsewhere"), "elsewhere/comments/report.md.json", in: root)
    try fm.createSymbolicLink(at: root.appendingPathComponent("notes/.frame"), withDestinationURL: elsewhere)
    let storage = LocalCommentStorage(root: root)
    XCTAssertThrowsError(try storage.read(documentPath: "notes/report.md"))
    XCTAssertThrowsError(try storage.apply(.add(comment("x")), documentPath: "notes/report.md", document: facts, lines: [:]))
    XCTAssertEqual(try fm.destinationOfSymbolicLink(atPath: root.appendingPathComponent("notes/.frame").path), elsewhere.path)
    XCTAssertFalse(fm.fileExists(atPath: root.appendingPathComponent("notes/.relaybar").path))
    XCTAssertEqual(Array(contents("elsewhere/comments", in: root).keys), ["report.md.json"])
  }

  func testTheEarlierFolderIsRenamedWhenReadAndASaveWritesTheCurrentFormat() throws {
    let root = try library()
    let report = earlierFile("Report"), plan = earlierFile("Plan", about: "Written by a person.")
    try write(report, "notes/.frame/comments/report.md.json", in: root)
    try write(plan, "notes/.frame/comments/plan.md.json", in: root)
    let storage = LocalCommentStorage(root: root)
    // Looking at the stamp, every second, changes nothing.
    XCTAssertNotNil(try storage.stamp(documentPath: "notes/report.md"))
    XCTAssertTrue(fm.fileExists(atPath: root.appendingPathComponent("notes/.frame").path))
    XCTAssertEqual(try storage.read(documentPath: "notes/report.md").state.comments.map(\.body), ["Report"])
    XCTAssertFalse(fm.fileExists(atPath: root.appendingPathComponent("notes/.frame").path))
    XCTAssertEqual(contents("notes/.relaybar/comments", in: root), ["report.md.json": report, "plan.md.json": plan],
                   "the same files, byte for byte")
    for (document, about) in [("report.md", CommentsFile.about), ("plan.md", "Written by a person.")] {
      _ = try storage.apply(.add(comment("added")), documentPath: "notes/\(document)",
                            document: CommentDocumentFacts(name: document), lines: [:])
      let saved = try Data(contentsOf: root.appendingPathComponent("notes/.relaybar/comments/\(document).json"))
      let json = try XCTUnwrap(JSONSerialization.jsonObject(with: saved) as? [String: Any])
      XCTAssertEqual(json["format"] as? String, "relaybar-comments")
      XCTAssertEqual(json["about"] as? String, about, "an earlier default becomes the current one; any other is kept")
      XCTAssertTrue(String(decoding: saved, as: UTF8.self).hasPrefix("{\n  \"format\": \"relaybar-comments\",\n  \"version\": 1,\n  \"about\": "))
      XCTAssertEqual((json["comments"] as? [[String: Any]])?.compactMap { $0["id"] as? String }, ["one", "added"])
    }
  }

  // MARK: Archive

  private func photo(_ name: String, in root: URL, id: UUID) throws -> PhotoItem {
    try XCTUnwrap(FileScanner.scan(rootURL: root, rootID: id).photos.first { $0.relativePath == name && $0.archiveID == nil })
  }

  /// An archive as an earlier build left it: one archived image, under the earlier marker and record names.
  private func earlierArchive() throws -> (root: URL, id: UUID, record: URL) {
    let root = try library()
    for name in ["one.png", "two.png"] { try Data("image-data".utf8).write(to: root.appendingPathComponent(name)) }
    let id = UUID()
    try ArchiveService.archive(photo("one.png", in: root, id: id), root: root)
    let archive = root.appendingPathComponent("Archive")
    try fm.removeItem(at: archive.appendingPathComponent(".relaybar-archive"))
    try Data("Frame Archive 1\n".utf8).write(to: archive.appendingPathComponent(".frame-archive"))
    let record = try XCTUnwrap(fm.contentsOfDirectory(at: archive, includingPropertiesForKeys: nil, options: .skipsHiddenFiles).first)
    try fm.moveItem(at: record.appendingPathComponent(".relaybar-asset.json"), to: record.appendingPathComponent(".frame-asset.json"))
    return (root, id, record)
  }

  func testAReadOnlyEarlierArchiveIsListedWhereItIs() throws {
    let (root, id, record) = try earlierArchive()
    let archive = root.appendingPathComponent("Archive")
    let before = contents("Archive", in: root), recordBefore = contents("Archive/\(record.lastPathComponent)", in: root)
    for folder in [archive, record] { try fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder.path) }
    let archived = try FileScanner.scan(rootURL: root, rootID: id).photos.filter { $0.archiveID != nil }
    XCTAssertEqual(archived.map(\.relativePath), ["one.png"])
    XCTAssertEqual(contents("Archive", in: root), before, "nothing changed")
    XCTAssertEqual(contents("Archive/\(record.lastPathComponent)", in: root), recordBefore)
  }

  func testWithBothMarkersAndBothRecordsTheCurrentOnesAreUsedAndTheEarlierOnesLeftAlone() throws {
    let (root, id, record) = try earlierArchive()
    let archive = root.appendingPathComponent("Archive")
    try Data("RelayBar Archive 1\n".utf8).write(to: archive.appendingPathComponent(".relaybar-archive"))
    let earlierRecord = try Data(contentsOf: record.appendingPathComponent(".frame-asset.json"))
    try earlierRecord.write(to: record.appendingPathComponent(".relaybar-asset.json"))
    XCTAssertEqual(try FileScanner.scan(rootURL: root, rootID: id).photos.filter { $0.archiveID != nil }.map(\.relativePath), ["one.png"])
    XCTAssertEqual(try Data(contentsOf: archive.appendingPathComponent(".frame-archive")), Data("Frame Archive 1\n".utf8))
    XCTAssertEqual(try Data(contentsOf: record.appendingPathComponent(".frame-asset.json")), earlierRecord)
  }

  func testAMarkerWithOtherTextIsNotTheReadersArchiveAndIsLeftAlone() throws {
    let (root, id, _) = try earlierArchive()
    let marker = root.appendingPathComponent("Archive/.frame-archive")
    try Data("Something else\n".utf8).write(to: marker)
    XCTAssertTrue(try FileScanner.scan(rootURL: root, rootID: id).photos.filter { $0.archiveID != nil }.isEmpty)
    XCTAssertThrowsError(try ArchiveService.archive(photo("two.png", in: root, id: id), root: root))
    XCTAssertEqual(try Data(contentsOf: marker), Data("Something else\n".utf8))
    XCTAssertFalse(fm.fileExists(atPath: root.appendingPathComponent("Archive/.relaybar-archive").path))
  }

  func testAnEarlierArchiveListsRestoresAndTakesNewItemsUnderTheCurrentNames() throws {
    let (root, id, record) = try earlierArchive()
    let archive = root.appendingPathComponent("Archive")
    let archived = try XCTUnwrap(FileScanner.scan(rootURL: root, rootID: id).photos.first { $0.archiveID != nil })
    XCTAssertEqual(archived.relativePath, "one.png")
    XCTAssertEqual(try Data(contentsOf: archive.appendingPathComponent(".relaybar-archive")), Data("RelayBar Archive 1\n".utf8))
    XCTAssertFalse(fm.fileExists(atPath: archive.appendingPathComponent(".frame-archive").path))
    XCTAssertEqual(try fm.contentsOfDirectory(atPath: record.path).sorted(), [".relaybar-asset.json", "one.png"])
    try ArchiveService.restore(archived, root: root)
    XCTAssertTrue(fm.fileExists(atPath: root.appendingPathComponent("one.png").path))
    XCTAssertFalse(fm.fileExists(atPath: record.path), "the record went with its last file")
    try ArchiveService.archive(photo("two.png", in: root, id: id), root: root)
    XCTAssertEqual(try FileScanner.scan(rootURL: root, rootID: id).photos.filter { $0.archiveID != nil }.map(\.relativePath), ["two.png"])
    XCTAssertEqual(try fm.contentsOfDirectory(atPath: archive.path).filter { $0.hasPrefix(".") }, [".relaybar-archive"])
  }

  // MARK: Saved sizes

  func testTheSplitViewsSavedSizesMoveToTheCurrentNameOnce() throws {
    let suite = "ReaderEarlierNames.\(UUID())"
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
    typealias Split = ColumnSplitView<EmptyView, EmptyView>
    let earlier = Split.sizesKey("Frame.Workspace.Sidebar.v2"), current = Split.sizesKey(Split.autosaveName)
    let saved = ["0.000000, 0.000000, 312.000000, 600.000000, NO, NO", "313.000000, 0.000000, 900.000000, 600.000000, NO, NO"]
    defaults.set(saved, forKey: earlier)
    EarlierNames.moveDefaults(Split.autosaveName, keys: [Split.sizesKey], in: defaults, kind: "split-view")
    XCTAssertEqual(defaults.stringArray(forKey: current), saved)
    XCTAssertNil(defaults.object(forKey: earlier))
    // Both there: the current sizes are kept and the earlier ones left alone.
    defaults.set(["earlier"], forKey: earlier)
    EarlierNames.moveDefaults(Split.autosaveName, keys: [Split.sizesKey], in: defaults, kind: "split-view")
    XCTAssertEqual(defaults.stringArray(forKey: current), saved)
    XCTAssertEqual(defaults.stringArray(forKey: earlier), ["earlier"])
  }

  /// The key the sizes are moved under is the one AppKit saves and restores them from, so the library keeps its width.
  @MainActor func testAppKitSavesAndRestoresTheColumnsUnderTheMovedKey() throws {
    let name = "ReaderEarlierNamesTest.\(UUID())"
    let key = ColumnSplitView<EmptyView, EmptyView>.sizesKey(name)
    addTeardownBlock { UserDefaults.standard.removeObject(forKey: key) }
    func split() -> NSSplitView {
      let view = NSSplitView(frame: NSRect(x: 0, y: 0, width: 1_200, height: 600))
      view.isVertical = true
      view.addArrangedSubview(NSView(frame: NSRect(x: 0, y: 0, width: 260, height: 600)))
      view.addArrangedSubview(NSView(frame: NSRect(x: 261, y: 0, width: 939, height: 600)))
      view.autosaveName = name
      return view
    }
    let first = split()
    first.setPosition(333, ofDividerAt: 0)
    XCTAssertNotNil(UserDefaults.standard.stringArray(forKey: key))
    let second = split()
    second.adjustSubviews()
    XCTAssertEqual(second.arrangedSubviews[0].frame.width, 333, accuracy: 1)
  }
}
