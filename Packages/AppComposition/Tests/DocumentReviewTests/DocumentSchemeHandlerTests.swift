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

    /// A folder of named files on the page's host, `page`; it refuses a path with "..", and a file over its limit.
    private final class Folder: DocumentResourceSource, @unchecked Sendable {
        let host = "page"
        let files: [String: Data]
        private let lock = NSLock()
        private var _limits: [String: Int] = [:]
        var limits: [String: Int] { lock.withLock { _limits } }
        init(_ files: [String: Data]) { self.files = files }
        func path(of url: URL) throws -> String {
            guard !url.path.contains("..") else { throw URLError(.noPermissionsToReadFile) }
            return url.path
        }
        func data(at path: String, limit: Int) async throws -> Data {
            lock.withLock { _limits[path] = limit }
            guard let data = files[path] else { throw URLError(.fileDoesNotExist) }
            guard data.count <= limit else { throw URLError(.dataLengthExceedsMaximum) }
            return data
        }
    }

    private final class Handler: DocumentSchemeHandler {
        var failures = 0
        var gate: CheckedContinuation<Void, Never>?
        let folder: Folder
        init(policy: SchemePolicy = SchemePolicy(scheme: "test", headers: nil, metaPolicy: nil, budget: (128, 1 << 20)),
             folder: Folder = Folder(["/a": Data("body".utf8)])) {
            self.folder = folder
            super.init(policy: policy)
        }
        override var source: (any DocumentResourceSource)? { folder }
        override func work(for url: URL, path: String, from source: any DocumentResourceSource) throws -> Work {
            return { [self] in
                if path == "/wait" { await withCheckedContinuation { gate = $0 } }
                if path == "/gone" { return nil }
                return serve(try await read(path, limit: 1 << 20, from: source), for: url, mimeType: "text/plain")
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

    /// The policy's budget, and nothing else, is what limits a page: the same requests pass or fail as the budget says.
    func testThePolicysBudgetIsWhatLimitsAPage() async throws {
        let files = Dictionary(uniqueKeysWithValues: (0..<4).map { ("/f\($0)", Data(repeating: 1, count: 10)) })
        func outcomes(_ budget: (requests: Int, bytes: Int)) async -> [Bool] {
            let handler = Handler(policy: SchemePolicy(scheme: "test", headers: nil, metaPolicy: nil, budget: budget),
                                  folder: Folder(files))
            var results: [Bool] = []
            for path in ["/f0", "/f1", "/f0", "/f2", "/f3"] {
                let request = URLRequest(url: URL(string: "test://page" + path)!)
                results.append((try? await handler.answer(request)) != nil)
            }
            return results
        }
        var result = await outcomes((2, 1 << 20))
        XCTAssertEqual(result, [true, true, true, false, false], "Two files: a third is refused, the first again is not")
        result = await outcomes((4, 25))
        XCTAssertEqual(result, [true, true, true, false, false], "25 bytes: the third file of ten would pass it")
        result = await outcomes((128, 64 << 20))
        XCTAssertEqual(result, [true, true, true, true, true])

        let handler = Handler(policy: SchemePolicy(scheme: "test", headers: nil, metaPolicy: nil, budget: (2, 25)),
                              folder: Folder(files))
        _ = try await handler.answer(URLRequest(url: URL(string: "test://page/f0")!))
        XCTAssertEqual(handler.folder.limits["/f0"], 25, "A read may take no more than the budget left")
        _ = try await handler.answer(URLRequest(url: URL(string: "test://page/f1")!))
        do { _ = try await handler.answer(URLRequest(url: URL(string: "test://page/f2")!)); XCTFail("Over the budget") }
        catch { XCTAssertEqual((error as? PageBudgetExceeded)?.message, "This page requests too many files.") }
        handler.beginPage()
        let fresh = try await handler.answer(URLRequest(url: URL(string: "test://page/f2")!))
        XCTAssertNotNil(fresh, "A new page has its own budget")
        XCTAssertEqual(handler.folder.limits["/f2"], 25)
    }

    /// A request is answered only for the page's scheme and host, with no user, password or port, by GET, and for a
    /// path its source accepts; a refused one is never read.
    func testARequestIsCheckedAgainstThePagesSourceBeforeItIsRead() async throws {
        let handler = Handler()
        for url in ["other://page/a", "test://elsewhere/a", "test://user@page/a", "test://user:secret@page/a",
                    "test://page:8080/a", "test://page/../a"] {
            do { _ = try await handler.answer(URLRequest(url: URL(string: url)!)); XCTFail(url) } catch {}
        }
        var post = URLRequest(url: URL(string: "test://page/a")!)
        post.httpMethod = "POST"
        do { _ = try await handler.answer(post); XCTFail("POST") } catch {}
        XCTAssertTrue(handler.folder.limits.isEmpty)
        let answered = try await handler.answer(URLRequest(url: URL(string: "test://page/a")!))
        XCTAssertEqual(answered?.data, Data("body".utf8))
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
