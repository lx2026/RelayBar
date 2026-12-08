import CompositionFixtures
@testable import DocumentReview
import XCTest
@testable import ReaderKit

/// The comments file: its version 1 format, what the reader keeps of another program's edits, and the files it refuses.
final class CommentsFileTests: XCTestCase {
  private func library() throws -> URL {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("ReaderCommentsFile-\(UUID())")
    try FileManager.default.createDirectory(at: root.appendingPathComponent("notes"), withIntermediateDirectories: true)
    try Data("# Report\n\nIn the third quarter revenue grew 40% year over year.\n".utf8)
      .write(to: root.appendingPathComponent("notes/report.md"))
    addTeardownBlock { try? FileManager.default.removeItem(at: root) }
    return root
  }
  private let facts = CommentDocumentFacts(name: "report.md", sha256: "abc", modified: Date(timeIntervalSince1970: 1_795_000_000))
  private func comment(_ body: String = "This figure disagrees with table 2.", id: String = UUID().uuidString) -> ReaderComment {
    ReaderComment(id: id, created: Date(timeIntervalSince1970: 1_795_000_100), body: body,
                 quote: CommentQuote(exact: "revenue grew 40%", prefix: "In the third quarter ", suffix: " year over year"),
                 lines: CommentLineRange(start: 3, end: 3))
  }

  func testTheFileLivesInTheReservedFolderBesideTheDocument() {
    XCTAssertEqual(CommentsFile.path(for: "notes/report.md"), "notes/.relaybar/comments/report.md.json")
    XCTAssertEqual(CommentsFile.path(for: "report.md"), ".relaybar/comments/report.md.json")
    // A name that starts with a combining mark keeps its own part: the path is split on the byte "/".
    XCTAssertEqual(CommentsFile.path(for: "notes/\u{301}report.md"), "notes/.relaybar/comments/\u{301}report.md.json")
    XCTAssertTrue(ReaderReservedNames.isReserved(".relaybar"))
    XCTAssertFalse(ReaderReservedNames.isReserved(".relaybars"))
    XCTAssertTrue(ReaderReservedNames.isReserved(".RelayBar"))
    XCTAssertTrue(ReaderReservedNames.isReserved(path: "notes/.relaybar/comments/report.md.json"))
    XCTAssertFalse(ReaderReservedNames.isReserved(path: "notes/frame/report.md"))
  }

  func testAddingWritesVersionOneWithTheQuoteLinesAndDocument() throws {
    let root = try library()
    let storage = LocalCommentStorage(root: root)
    XCTAssertEqual(try storage.read(documentPath: "notes/report.md").state, .none)
    let added = comment(id: "8F3A")
    let snapshot = try storage.apply(.add(added), documentPath: "notes/report.md", document: facts, lines: [:])
    XCTAssertEqual(snapshot.state.comments.map(\.id), ["8F3A"])
    let url = root.appendingPathComponent("notes/.relaybar/comments/report.md.json")
    let text = try String(contentsOf: url, encoding: .utf8)
    let json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
    XCTAssertEqual(json["format"] as? String, "relaybar-comments")
    XCTAssertEqual(json["version"] as? Int, 1)
    XCTAssertEqual(json["about"] as? String, CommentsFile.about)
    let document = try XCTUnwrap(json["document"] as? [String: Any])
    XCTAssertEqual(document["name"] as? String, "report.md")
    XCTAssertEqual(document["path"] as? String, "../../report.md")
    XCTAssertEqual(document["sha256"] as? String, "abc")
    XCTAssertEqual(document["modified"] as? String, "2026-11-18T11:06:40Z")
    let saved = try XCTUnwrap((json["comments"] as? [[String: Any]])?.first)
    XCTAssertEqual(saved["status"] as? String, "open")
    XCTAssertEqual(saved["view"] as? String, "rendered")
    XCTAssertEqual((saved["quote"] as? [String: Any])?["exact"] as? String, "revenue grew 40%")
    XCTAssertEqual((saved["lines"] as? [String: Any])?["start"] as? Int, 3)
    XCTAssertNil(saved["replies"], "The reader never writes replies")
    // Indented, one field per line, with the known fields in the documented order.
    XCTAssertTrue(text.hasPrefix("{\n  \"format\": \"relaybar-comments\",\n  \"version\": 1,\n  \"about\": "))
    XCTAssertTrue(text.hasSuffix("}\n"))
    // Nothing else was left in the folder.
    XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: url.deletingLastPathComponent().path), ["report.md.json"])
  }

  /// A comment records where its passage was, after its view, in the form earlier builds keep as an unknown field.
  /// A position another program spoiled is not used and does not make the file unreadable.
  func testAPositionIsWrittenAfterTheViewAndASpoiledOneIsIgnored() throws {
    var file = CommentsFile(document: CommentDocumentFacts(name: "results.md"))
    try file.apply(.add(ReaderComment(id: "quarter", created: CommentsFile.date("2026-12-08T10:00:00Z"), body: "Check the figure.",
                                      quote: CommentQuote(exact: "Revenue grew", prefix: "Results ", suffix: " this quarter."),
                                      lines: CommentLineRange(start: 3, end: 3), position: CommentPosition(start: 8, end: 20))))
    let written = try XCTUnwrap(file.json["comments"]?.array?.first)
    let fixture = try XCTUnwrap(try CommentsFile(data: DocumentReviewFixture.positioned).json["comments"]?.array?.first)
    XCTAssertEqual(written, fixture)
    if case .object(let pairs) = written { XCTAssertEqual(pairs.map(\.key).suffix(2), ["view", "position"]) } else { XCTFail() }
    for spoiled in [#""position":{"start":20,"end":8,"matches":1,"match":0}"#, #""position":{"start":8,"end":20,"matches":2,"match":2}"#,
                    #""position":"8-20""#, #""position":{"start":8.5,"end":20,"matches":1,"match":0}"#] {
      let text = #"{"format":"relaybar-comments","version":1,"comments":[{"id":"a","status":"open","body":"b","quote":{"exact":"q"},"#
        + spoiled + "}]}"
      let read = try CommentsFile(data: Data(text.utf8))
      XCTAssertNil(read.comments.first?.position, spoiled)
      XCTAssertNotNil(read.json["comments"]?.array?.first?["position"], "kept as it was read")
    }
  }

  func testUnknownFieldsAndAnotherProgramsEditsSurviveTheReadersNextWrite() throws {
    let root = try library()
    let storage = LocalCommentStorage(root: root)
    let first = comment(id: "one"), second = comment("Second thought.", id: "two")
    _ = try storage.apply(.add(first), documentPath: "notes/report.md", document: facts, lines: [:])
    _ = try storage.apply(.add(second), documentPath: "notes/report.md", document: facts, lines: [:])
    let url = root.appendingPathComponent("notes/.relaybar/comments/report.md.json")
    // An agent rewrites the file: a reply, a resolved status and fields of its own at every level.
    var json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
    json["about"] = "Original instructions."
    json["agent"] = ["run": 7, "ratio": 0.125]
    var document = json["document"] as! [String: Any]; document["vcs"] = "git"; json["document"] = document
    var comments = json["comments"] as! [[String: Any]]
    comments[0]["replies"] = [["author": "agent", "created": "2026-11-24T21:02:00Z", "body": "Corrected to 34%.", "commit": "1a2b"]]
    comments[0]["status"] = "resolved"
    comments[1]["priority"] = 2
    json["comments"] = comments
    try JSONSerialization.data(withJSONObject: json, options: [.prettyPrinted]).write(to: url)

    let read = try storage.read(documentPath: "notes/report.md")
    XCTAssertEqual(read.state.comments.first?.status, .resolved)
    XCTAssertEqual(read.state.comments.first?.replies, [CommentReply(author: "agent", created: CommentsFile.date("2026-11-24T21:02:00Z"), body: "Corrected to 34%.")])

    // The reader's next change, made from what it showed before the agent's edit, is applied by id to the file as it is.
    _ = try storage.apply(.edit(id: "two", body: "Second thought, revised."), documentPath: "notes/report.md", document: facts,
                          lines: ["two": CommentLineRange(start: 3, end: 3)])
    let after = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
    XCTAssertEqual(after["about"] as? String, "Original instructions.")
    XCTAssertEqual((after["agent"] as? [String: Any])?["run"] as? Int, 7)
    XCTAssertEqual((after["document"] as? [String: Any])?["vcs"] as? String, "git")
    let saved = try XCTUnwrap(after["comments"] as? [[String: Any]])
    XCTAssertEqual(saved[0]["status"] as? String, "resolved")
    XCTAssertEqual((saved[0]["replies"] as? [[String: Any]])?.first?["commit"] as? String, "1a2b")
    XCTAssertEqual(saved[1]["priority"] as? Int, 2)
    XCTAssertEqual(saved[1]["body"] as? String, "Second thought, revised.")
    XCTAssertNotNil(saved[1]["edited"])
    // Numbers are written as they were read.
    XCTAssertTrue(try String(contentsOf: url, encoding: .utf8).contains("\"ratio\": 0.125"))
  }

  /// RelayBar 40 moved comments files into the reserved folder without rewriting them, so a file can still hold the
  /// `format` an earlier build wrote. It is read, and the reader's next change writes the current `format`.
  func testAFileInTheEarlierFormatIsReadAndTheNextChangeWritesTheCurrentOne() throws {
    let root = try library()
    let url = root.appendingPathComponent("notes/.relaybar/comments/report.md.json")
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data("""
    {"format": "\(CommentsFile.earlierFormat)", "version": 1, "about": "Kept.",
     "comments": [{"id": "one", "status": "open", "body": "Kept", "quote": {"exact": "revenue grew"}}]}
    """.utf8).write(to: url)
    let storage = LocalCommentStorage(root: root)
    XCTAssertEqual(try storage.read(documentPath: "notes/report.md").state.comments.map(\.body), ["Kept"])
    _ = try storage.apply(.add(comment(id: "two")), documentPath: "notes/report.md", document: facts, lines: [:])
    let saved = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
    XCTAssertEqual(saved["format"] as? String, CommentsFile.format)
    XCTAssertEqual(saved["about"] as? String, "Kept.")
    XCTAssertEqual((saved["comments"] as? [[String: Any]])?.compactMap { $0["id"] as? String }, ["one", "two"])
  }

  func testAFileReaderCannotReadIsLeftByteForByte() throws {
    let root = try library()
    let storage = LocalCommentStorage(root: root)
    let folder = root.appendingPathComponent("notes/.relaybar/comments")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let url = folder.appendingPathComponent("report.md.json")
    let cases: [String] = [
      #"{"format": "relaybar-comments", "version": 2, "comments": []}"#,
      #"{"format": "relaybar-comments", "version": 1, "comments": [ "#,
      "not json at all",
      #"{"format": "something-else", "version": 1, "comments": []}"#,
      #"{"format": "relaybar-comments", "version": 1, "comments": [{"id": "a", "body": "x", "status": "wontfix", "quote": {"exact": "q"}}]}"#,
      #"{"format": "relaybar-comments", "version": 1, "comments": [{"id": "a", "body": "x", "status": "open", "quote": {"exact": "q"}}, {"id": "a", "body": "y", "status": "open", "quote": {"exact": "q"}}]}"#,
      #"{"format": "relaybar-comments", "version": 1.0, "comments": []}"#,
    ]
    for text in cases {
      let bytes = Data(text.utf8)
      try bytes.write(to: url)
      XCTAssertEqual(try storage.read(documentPath: "notes/report.md").state, .unreadable, text)
      for change in [CommentChange.add(comment()), .delete(id: "a"), .setStatus(id: "a", .resolved)] {
        XCTAssertThrowsError(try storage.apply(change, documentPath: "notes/report.md", document: facts, lines: [:])) { error in
          XCTAssertEqual(error as? CommentsError, .unreadable)
        }
      }
      XCTAssertEqual(try Data(contentsOf: url), bytes, text)
    }
    XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), ["report.md.json"], "no temporary file is left")
  }

  /// Only `.relaybar` is looked in. Comments kept beside the document under any other folder name, such as one an
  /// earlier build wrote, show nothing and are neither moved nor changed, also when a comment is added.
  func testCommentsUnderAnotherFolderNameAreNeitherReadNorChanged() throws {
    let root = try library()
    let storage = LocalCommentStorage(root: root)
    let other = root.appendingPathComponent("notes/.earlier/comments")
    try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
    let bytes = Data(#"{"format": "relaybar-comments", "version": 1, "comments": []}"#.utf8)
    try bytes.write(to: other.appendingPathComponent("report.md.json"))
    XCTAssertEqual(try storage.read(documentPath: "notes/report.md").state, .none)
    XCTAssertNil(try storage.stamp(documentPath: "notes/report.md"))
    XCTAssertEqual(try storage.apply(.add(comment()), documentPath: "notes/report.md", document: facts, lines: [:]).state.comments.count, 1)
    XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: other.path), ["report.md.json"])
    XCTAssertEqual(try Data(contentsOf: other.appendingPathComponent("report.md.json")), bytes)
  }

  func testLinksInTheReservedFolderAreNotFollowed() throws {
    let root = try library()
    let elsewhere = root.appendingPathComponent("elsewhere")
    try FileManager.default.createDirectory(at: elsewhere, withIntermediateDirectories: true)
    try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("notes/.relaybar"), withDestinationURL: elsewhere)
    XCTAssertThrowsError(try LocalCommentStorage(root: root).apply(.add(comment()), documentPath: "notes/report.md", document: facts, lines: [:]))
    XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: elsewhere.path), [])
  }

  func testLimits() throws {
    var file = CommentsFile(document: facts)
    XCTAssertThrowsError(try file.apply(.add(comment(String(repeating: "x", count: 10_001)))))
    var long = comment(); long.quote.exact = String(repeating: "q", count: 2_001)
    XCTAssertThrowsError(try file.apply(.add(long)))
    for index in 0..<CommentsFile.maximumComments { try file.apply(.add(comment(id: "c\(index)"))) }
    XCTAssertThrowsError(try file.apply(.add(comment())))
    XCTAssertEqual(try CommentsFile(data: file.encoded()).comments.count, 500)
    XCTAssertThrowsError(try file.apply(.edit(id: "missing", body: "x"))) { XCTAssertEqual($0 as? CommentsError, .missingComment) }
    // A file over 1 MiB is not read.
    XCTAssertThrowsError(try CommentsFile(data: Data(repeating: 0x20, count: CommentsFile.maximumBytes + 1)))
  }

  func testTheJSONReaderKeepsOrderAndSpellingAndRefusesWhatIsNotJSON() throws {
    let text = #"{"b": 1e3, "a": [true, null, "\u00e9\ud83d\ude00\n"], "c": {"z": -0.50}}"#
    let value = try CommentsJSON.parse(Data(text.utf8))
    guard case .object(let pairs) = value else { return XCTFail() }
    XCTAssertEqual(pairs.map(\.key), ["b", "a", "c"])
    XCTAssertEqual(value["b"], .number("1e3"))
    XCTAssertEqual(value["a"]?.array?[2], .string("é😀\n"))
    XCTAssertEqual(try CommentsJSON.parse(value.encoded()), value)
    for bad in ["", "{", "{\"a\":1,}", "[1 2]", "{\"a\":1} x", "{\"a\":1,\"a\":2}", "\"\u{01}\"", "01", "{\"a\":\"\\ud800\"}"] {
      XCTAssertThrowsError(try CommentsJSON.parse(Data(bad.utf8)), bad)
    }
  }
}
