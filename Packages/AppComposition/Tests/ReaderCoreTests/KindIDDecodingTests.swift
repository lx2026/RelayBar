import Foundation
import PreviewSupport
import XCTest
@testable import ReaderCore

/// A kind written under the names build 44 gave it still reads as its kind, alone or as a dictionary key.
final class KindIDDecodingTests: XCTestCase {
    func testEveryOldNameAndEveryNewIdentifierDecodes() throws {
        let names = ["JPEG", "PNG", "Image", "MP4", "MOV", "M4V", "Markdown", "HTML", "Text", "File", "PDF",
                     "markdown", "text", "json", "image", "html", "video", "notebook", "table", "pdf"]
        let expected: [FileKindID] = ["image", "image", "image", "video", "video", "video", "markdown", "html", "text",
                                      "file", "pdf", "markdown", "text", "json", "image", "html", "video", "notebook",
                                      "table", "pdf"]
        let decoded = try JSONDecoder().decode([FileKindID].self, from: JSONEncoder().encode(names))
        XCTAssertEqual(decoded, expected)
        XCTAssertEqual(try JSONEncoder().encode(FileKindID("pdf")), Data(#""pdf""#.utf8), "a kind is written by its identifier")
    }

    func testADictionaryKeyedByAnOldNameDecodes() throws {
        let decoded = try JSONDecoder().decode([FileKindID: Int].self, from: Data(#"{"PDF": 1, "Markdown": 2, "table": 3}"#.utf8))
        XCTAssertEqual(decoded, ["pdf": 1, "markdown": 2, "table": 3])
        let written = try JSONDecoder().decode([String: Int].self, from: JSONEncoder().encode(decoded))
        XCTAssertEqual(written, ["pdf": 1, "markdown": 2, "table": 3])
    }

    func testAViewerIdentifierMatchesTheClosedListWhileItRemains() {
        for viewer in ["page", "image", "video", "pdf"] {
            XCTAssertEqual(ReaderViewer(ViewerID(rawValue: viewer))?.rawValue, viewer)
        }
        XCTAssertNil(ReaderViewer(ViewerID("sample")))
    }
}
