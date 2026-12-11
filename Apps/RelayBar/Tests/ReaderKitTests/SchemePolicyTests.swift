import DocumentReview
import PreviewSupport
import XCTest
@testable import ReaderKit

/// RelayBar's reader scheme, byte for byte: its content security policy, as a header and as the page's first meta
/// element, the headers every answer carries, and the budget a page is held to.
final class SchemePolicyTests: XCTestCase {
  static let contentSecurityPolicy = "default-src 'none'; script-src reader-document: http: https: 'unsafe-inline' 'unsafe-eval'; style-src reader-document: http: https: 'unsafe-inline'; img-src reader-document: http: https: data: blob:; font-src reader-document: http: https: data:; media-src reader-document: http: https: blob:; connect-src reader-document: http: https: ws: wss:; frame-src 'none'; object-src 'none'; worker-src blob:; base-uri 'none'; form-action 'none'"

  func testTheReadersSchemeKeepsItsPolicyHeadersAndBudget() throws {
    let policy = DocumentRenderer.schemePolicy
    XCTAssertEqual(policy.scheme, "reader-document")
    XCTAssertEqual(policy.metaPolicy, Self.contentSecurityPolicy)
    XCTAssertEqual(policy.headers, [
      "Content-Security-Policy": Self.contentSecurityPolicy, "Cache-Control": "no-store",
      "Access-Control-Allow-Origin": "*", "X-Content-Type-Options": "nosniff",
    ])
    XCTAssertEqual(policy.budget.requests, 128)
    XCTAssertEqual(policy.budget.bytes, 64 << 20)

    let url = try XCTUnwrap(URL(string: "reader-document://page/notes/a.png"))
    let image = try XCTUnwrap(policy.response(for: url, mimeType: "image/png", length: 3) as? HTTPURLResponse)
    XCTAssertEqual(image.statusCode, 200)
    XCTAssertEqual(image.allHeaderFields as? [String: String], [
      "Content-Security-Policy": Self.contentSecurityPolicy, "Cache-Control": "no-store",
      "Access-Control-Allow-Origin": "*", "X-Content-Type-Options": "nosniff", "Content-Type": "image/png",
    ])
    let page = try XCTUnwrap(policy.response(for: url, mimeType: "text/html", length: 3) as? HTTPURLResponse)
    XCTAssertEqual(page.value(forHTTPHeaderField: "Content-Type"), "text/html; charset=utf-8")
    XCTAssertEqual(policy.page("<p>x</p>"), "<!doctype html><meta charset=\"utf-8\"><meta http-equiv=\"Content-Security-Policy\" content=\""
      + Self.contentSecurityPolicy + "\"><p>x</p>")
  }
}
