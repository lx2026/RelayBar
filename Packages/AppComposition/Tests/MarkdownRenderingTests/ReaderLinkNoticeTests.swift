import MarkdownRendering
import XCTest

/// What both readers say for a link they do not open (Tasks 109 and 117).
final class ReaderLinkNoticeTests: XCTestCase {
    private func link(_ scheme: String, _ value: String) -> URL {
        let encoded = Data(value.utf8).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        return URL(string: "\(scheme)://open/token/\(encoded)")!
    }

    func testARefusedLinkSaysWhy() {
        XCTAssertEqual(ReaderLinkNotice.refused(link("relaybar-wiki", "Other Note")), "Wiki Link Not Opened: “Other Note”")
        XCTAssertEqual(ReaderLinkNotice.refused(link("relaybar-tag", "project")), "Tag Not Opened: “#project”")
        XCTAssertEqual(ReaderLinkNotice.refused(link("relaybar-footnote", "1")),
                       "Footnote 1: The footnote is listed at the end of this document.")
        XCTAssertEqual(ReaderLinkNotice.refused(URL(string: "relaybar-wiki://open")!), "Wiki Link Not Opened")
        XCTAssertEqual(ReaderLinkNotice.refused(URL(string: "ftp://example.invalid/file")!),
                       "Link Not Opened: RelayBar only opens absolute HTTP, HTTPS, and email links.")
        XCTAssertEqual(ReaderLinkNotice.missing("missing.md"), "Link Not Opened: “missing.md”")
        XCTAssertEqual(ReaderLinkNotice.externalSchemes, ["https", "http", "mailto"])
    }

    func testTheRenderersLinksCarryTheValueTheNoticeReads() throws {
        let page = MarkdownRenderer.page("See [[Other Note]] and #project.", options: .init(referenceToken: "token"))
        let hrefs = page.html.components(separatedBy: "href=\"").dropFirst().compactMap { $0.split(separator: "\"").first }
        let urls = hrefs.compactMap { URL(string: String($0)) }
        let wiki = try XCTUnwrap(urls.first { $0.scheme == "relaybar-wiki" })
        XCTAssertEqual(ReaderLinkNotice.refused(wiki), "Wiki Link Not Opened: “Other Note”")
    }
}
