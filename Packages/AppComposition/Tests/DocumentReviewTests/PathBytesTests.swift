import DocumentReview
import XCTest

/// The broker's containment and equality checks on remote paths go through these. A path is bytes split on the byte
/// "/": a name that starts with a combining mark directly in the root is below it, and a root spelled in another
/// Unicode form is a different folder.
final class PathBytesTests: XCTestCase {
  private let mark = "\u{0301}"
  private let nfc = "/srv/caf\u{00E9}", nfd = "/srv/cafe\u{0301}"

  func testANameThatStartsWithACombiningMarkIsInsideItsFolder() {
    XCTAssertTrue("/a/b/\(mark)notes.md".isPath(inside: "/a/b"))
    XCTAssertTrue("/a/b/sub/\(mark)notes.md".isPath(inside: "/a/b"))
    XCTAssertTrue("/\(mark)notes.md".isPath(inside: "/"))
    XCTAssertTrue("/a/b/notes.md".isPath(inside: "/a/b"))
    // As characters "/" and the mark are one, so a `hasPrefix` check refused the first of these.
    XCTAssertFalse("/a/b/\(mark)notes.md".hasPrefix("/a/b/"))
  }

  func testARootInTheOtherUnicodeFormIsAnotherFolder() {
    XCTAssertTrue("\(nfd)/notes.md".isPath(inside: nfd))
    XCTAssertFalse("\(nfd)/notes.md".isPath(inside: nfc))
    XCTAssertFalse("\(nfc)/notes.md".isPath(inside: nfd))
    XCTAssertFalse(nfc.isSamePath(nfd))
    XCTAssertTrue(nfd.isSamePath(nfd))
    XCTAssertNotEqual(nfc.pathKey, nfd.pathKey)
    // As characters both are one path; that is what let a delete under the other spelling through.
    XCTAssertTrue("\(nfd)/notes.md".hasPrefix(nfc + "/"))
    XCTAssertEqual(nfc, nfd)
  }

  func testWhatWasRefusedStaysRefused() {
    for path in ["/a/b", "/a/b/", "/a/bc/x.md", "/a/x.md", "/a", "/", "", "a/b/x.md", "/a/b/../x.md", "/a/b/./x.md",
                 "/a/b/../\(mark)x.md", "/a/b/sub/../../x.md", "/a/b/..", "/a/b/.", "/a/b\(mark)/x.md"] {
      XCTAssertFalse(path.isPath(inside: "/a/b"), path.debugDescription)
    }
    XCTAssertFalse("/".isPath(inside: "/"))
    XCTAssertFalse("/..".isPath(inside: "/"))
    XCTAssertFalse("/../\(mark)x".isPath(inside: "/"))
  }

  /// An empty part and a trailing slash below the root were accepted by the character check and still are; the
  /// broker refuses them, where it did, by its other checks.
  func testEmptyPartsAndATrailingSlashBelowTheRootAreAsBefore() {
    for path in ["/a/b//x.md", "/a/b/x.md/", "/a/b/sub//x.md"] {
      XCTAssertTrue(path.isPath(inside: "/a/b"), path.debugDescription)
      XCTAssertTrue(path.hasPrefix("/a/b/"), path.debugDescription)
    }
  }

  /// Against the character check it replaces, over every path built from these parts: the byte check never accepts a
  /// path the old one refused, except one whose first part below the root starts with a combining mark; and whatever it
  /// accepts begins with the root's own bytes and has no "." or ".." part.
  func testTheByteCheckAcceptsNothingTheCharacterCheckRefusedButACombiningMarkName() {
    let roots = ["/", "/a", "/a/b", "/a/b/", nfc, nfd]
    let parts = ["", ".", "..", "b", "bc", "x.md", "\(mark)x", "\(mark)", "..\(mark)", "caf\u{00E9}", "cafe\u{0301}", "srv", "a"]
    var compared = 0
    for root in roots {
      let prefix = root == "/" ? "/" : root + "/"
      for first in parts { for second in parts { for third in ["", "x.md", "\(mark)y"] {
        let path = "/" + [first, second, third].joined(separator: "/")
        for candidate in [path, String(path.dropLast(third.isEmpty ? 1 : 0)), root + "/" + first + "/" + second] {
          compared += 1
          let old = candidate.hasPrefix(prefix), new = candidate.isPath(inside: root)
          if new && !old {
            let rest = String(decoding: candidate.utf8.dropFirst(prefix.utf8.count), as: UTF8.self)
            XCTAssertTrue(rest.unicodeScalars.first?.properties.canonicalCombiningClass != .notReordered,
                          "accepted only now: \(candidate.debugDescription) in \(root.debugDescription)")
          }
          if new { XCTAssertTrue(candidate.hasPathPrefix(prefix), candidate.debugDescription) }
          if new { XCTAssertFalse(candidate.pathParts().contains { $0 == "." || $0 == ".." }, candidate.debugDescription) }
        }
      } } }
    }
    XCTAssertGreaterThan(compared, 3_000)
  }
  func testCuttingARootOffKeepsALeadingCombiningMark() {
    XCTAssertEqual("/r/\(mark)x.png".droppingPathPrefix("/r/").unicodeScalars.map(\.value), "\(mark)x.png".unicodeScalars.map(\.value))
    XCTAssertEqual("/\(mark)x.png".droppingPathPrefix("/").unicodeScalars.map(\.value), "\(mark)x.png".unicodeScalars.map(\.value))
    XCTAssertEqual("/r/x.png".droppingPathPrefix("/r/"), "x.png")
    // The character cut this replaces took the mark with the "/" and named another file.
    XCTAssertEqual(String("/r/\(mark)x.png".dropFirst("/r/".count)), "x.png")
  }
}
