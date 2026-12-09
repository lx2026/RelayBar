import DocumentReview
import XCTest

/// The byte rules both apps check a host's paths and names by.
final class RemotePathRuleTests: XCTestCase {
    func testPathsAreCheckedByByte() {
        let mark = "\u{0301}"
        for path in ["/", "/space here/照片", "/\(mark)notes.md", "/srv/été/a..b.png", "//double"] {
            XCTAssertTrue(path.isValidRemotePath, path)
        }
        for path in ["relative", "\(mark)/notes.md", "/a/../secret", "/a/./b", "/a\nb", "/a\0b", "/x/\u{0007}",
                     "/library/..\(mark)/../outside", "/" + String(repeating: "a", count: 16_384)] {
            XCTAssertFalse(path.isValidRemotePath, path)
        }
    }

    func testNamesAreCheckedByByte() {
        for name in ["résumé e\u{0301}.md", "..hidden", "a"] { XCTAssertTrue(name.isValidRemoteName, name) }
        for name in ["", ".", "..", "a/b", "a/\u{0301}b", "a\tb", String(repeating: "a", count: 4_097)] {
            XCTAssertFalse(name.isValidRemoteName, name)
        }
        XCTAssertTrue("a\u{0007}b".containsControlCharacter)
        XCTAssertFalse("plain".containsControlCharacter)
    }
}
