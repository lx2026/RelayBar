import DocumentReview
import WebKit
import XCTest

/// The custom-scheme handler and policy both readers serve their pages through.
@MainActor final class DocumentSchemeHandlerTests: XCTestCase {
    private final class SchemeTask: NSObject, WKURLSchemeTask {
        let request: URLRequest
        var response: URLResponse?
        var bytes = Data()
        var finished = false
        var error: (any Error)?
        init(_ url: String) { request = URLRequest(url: URL(string: url)!) }
        func didReceive(_ response: URLResponse) { self.response = response }
        func didReceive(_ data: Data) { bytes.append(data) }
        func didFinish() { finished = true }
        func didFailWithError(_ error: any Error) { self.error = error }
    }

    private final class Handler: DocumentSchemeHandler {
        var failures = 0
        var gate: CheckedContinuation<Void, Never>?
        override func accept(_ request: URLRequest) throws -> Work {
            guard let url = request.url, url.host == "page" else { throw URLError(.badURL) }
            let policy = SchemePolicy(scheme: "test", headers: nil, metaPolicy: nil, budget: (1, 1))
            return { [self] in
                if url.path == "/wait" { await withCheckedContinuation { gate = $0 } }
                if url.path == "/missing" { throw URLError(.fileDoesNotExist) }
                if url.path == "/gone" { return nil }
                let data = Data("body".utf8)
                return (policy.response(for: url, mimeType: "text/plain", length: data.count), data)
            }
        }
        override func failed(_ error: any Error) { failures += 1 }
    }

    private func settle() async { for _ in 0..<20 { await Task.yield() } }

    func testRequestsAreAnsweredFailedOrDroppedAsAsked() async {
        let handler = Handler()
        let foreign = SchemeTask("test://other/a"), answered = SchemeTask("test://page/a"),
            missing = SchemeTask("test://page/missing"), gone = SchemeTask("test://page/gone"),
            stopped = SchemeTask("test://page/wait")
        handler.start(foreign)
        XCTAssertNotNil(foreign.error, "A request outside the page fails at once")
        for task in [answered, missing, gone, stopped] { handler.start(task) }
        handler.stop(stopped)
        await settle()
        XCTAssertTrue(answered.finished)
        XCTAssertEqual(String(decoding: answered.bytes, as: UTF8.self), "body")
        XCTAssertEqual(answered.response?.mimeType, "text/plain")
        XCTAssertEqual(answered.response?.textEncodingName, "utf-8")
        XCTAssertNotNil(missing.error)
        XCTAssertEqual(handler.failures, 1, "Only the work's failure is heard; a request refused at once is not")
        XCTAssertFalse(gone.finished || gone.error != nil, "Nil leaves a request unanswered")
        handler.gate?.resume()
        await settle()
        XCTAssertFalse(stopped.finished || stopped.error != nil || stopped.response != nil, "A stopped request is not answered")
        let waiting = SchemeTask("test://page/wait")
        handler.start(waiting)
        await settle()
        handler.cancelAll()
        handler.gate?.resume()
        await settle()
        XCTAssertFalse(waiting.finished || waiting.error != nil)
        XCTAssertEqual(handler.pending, 0)
    }

    func testAPolicyWithHeadersAnswersOverHTTPAndPrefixesItsPage() throws {
        let policy = SchemePolicy(scheme: "test", headers: ["Cache-Control": "no-store"], metaPolicy: "default-src 'none'",
                                  budget: (512, 64 << 20))
        let url = try XCTUnwrap(URL(string: "test://page/a.png"))
        let response = try XCTUnwrap(policy.response(for: url, mimeType: "image/png", length: 3) as? HTTPURLResponse)
        XCTAssertEqual(response.statusCode, 200)
        XCTAssertEqual(response.value(forHTTPHeaderField: "Content-Type"), "image/png")
        XCTAssertEqual(response.value(forHTTPHeaderField: "Cache-Control"), "no-store")
        let text = try XCTUnwrap(policy.response(for: url, mimeType: "text/html", length: 3) as? HTTPURLResponse)
        XCTAssertEqual(text.value(forHTTPHeaderField: "Content-Type"), "text/html; charset=utf-8")
        XCTAssertEqual(policy.page("<p>x</p>"),
                       "<!doctype html><meta charset=\"utf-8\"><meta http-equiv=\"Content-Security-Policy\" content=\"default-src 'none'\"><p>x</p>")
        var plain = policy
        plain.metaPolicy = nil
        XCTAssertEqual(plain.page("<p>x</p>"), "<p>x</p>")
        XCTAssertEqual(SchemePolicy.mimeType(forExtension: "png"), "image/png")
        XCTAssertEqual(SchemePolicy.mimeType(forExtension: "unknown-kind"), "application/octet-stream")
    }
}
