#if os(macOS)
import RemoteHostContracts
import XCTest

final class RemotePathValidationTests: XCTestCase {
    /// A slash followed by a combining mark is one `Character`, but the file system still splits the path there.
    func testASlashIsFoundEvenWhenACombiningMarkFollowsIt() {
        let mark = "\u{0301}"
        XCTAssertFalse(RemoteFileRules.validName("a/\(mark)b"))
        XCTAssertFalse(RemoteFileRules.validName("/\(mark)"))
        // The only `..` here ends at a slash that a combining mark follows, so a split by Character never sees it.
        XCTAssertFalse(RemoteFileRules.validPath("/library/../\(mark)outside"))
        XCTAssertFalse(RemoteFileRules.validPath("/library/./\(mark)file"))
        XCTAssertFalse(RemoteFileRules.validPath("/library/..\(mark)/../outside"))
        XCTAssertFalse(RemoteFileRules.validPath("/library/x/\(mark)/../../outside"))
        XCTAssertFalse(RemoteFileRules.validPath("/library/./file"))
    }

    /// A name at the host root that starts with a combining mark still starts the path with the byte "/"; as characters
    /// "/" and the mark are one, so it was refused before. Nothing else that was refused is now valid.
    func testANameAtTheHostRootThatStartsWithACombiningMarkIsValid() {
        let mark = "\u{0301}"
        XCTAssertTrue(RemoteFileRules.validPath("/\(mark)notes.md"))
        XCTAssertTrue(RemoteFileRules.validPath("/\(mark)folder/\(mark)notes.md"))
        XCTAssertFalse(RemoteFileRules.validPath("\(mark)/notes.md"))
        XCTAssertFalse(RemoteFileRules.validPath("/../\(mark)notes.md"))
        XCTAssertFalse(RemoteFileRules.validPath("/./\(mark)notes.md"))
        XCTAssertFalse(RemoteFileRules.validPath("/\(mark)x/\u{0007}"))
    }

    func testOrdinaryNamesAndPathsStayValid() {
        XCTAssertTrue(RemoteFileRules.validName("résumé e\u{0301}.md"))
        XCTAssertTrue(RemoteFileRules.validName("..hidden"))
        XCTAssertTrue(RemoteFileRules.validPath("/srv/photos/2026/été/a..b.png"))
        XCTAssertTrue(RemoteFileRules.validPath("/"))
        XCTAssertFalse(RemoteFileRules.validName(".."))
        XCTAssertFalse(RemoteFileRules.validPath("relative/path"))
    }
}
#endif
