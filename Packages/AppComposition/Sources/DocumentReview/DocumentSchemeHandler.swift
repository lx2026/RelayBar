import Foundation
import UniformTypeIdentifiers
import WebKit

/// Where a reader page's own files come from: a document's folder, reached by the custom-scheme host WebKit asks for.
/// RelayBar reads a local folder through descriptors or a host folder through the broker; the mobile app reads the
/// host folder over SFTP.
public protocol DocumentResourceSource: Sendable {
  /// The custom-scheme host the page is served from, and the only one this source answers.
  var host: String { get }
  /// The bytes of `path`, relative to the source's folder, refused over `limit` or outside the folder.
  func data(at path: String, limit: Int) async throws -> Data
}

/// What each app's reader scheme says about the pages and files it serves.
public struct SchemePolicy: Sendable {
  /// The custom scheme: `reader-document` in RelayBar, `relay-document` in the mobile app.
  public var scheme: String
  /// The header fields every answer carries besides its Content-Type, as an HTTP response; nil answers with a plain
  /// response that names only the type and its encoding.
  public var headers: [String: String]?
  /// The content security policy a page carries in a meta element ahead of its own markup; nil adds none.
  public var metaPolicy: String?
  /// How many different files one page may ask for, and how many bytes they may come to together.
  public var budget: (requests: Int, bytes: Int)

  public init(scheme: String, headers: [String: String]?, metaPolicy: String?, budget: (requests: Int, bytes: Int)) {
    self.scheme = scheme; self.headers = headers; self.metaPolicy = metaPolicy; self.budget = budget
  }

  /// A page's markup as it is served: with `metaPolicy`, after a doctype that keeps the page out of quirks mode, the
  /// UTF-8 charset and the policy, which markup the page wrote cannot relax.
  public func page(_ html: Data) -> Data {
    guard let metaPolicy else { return html }
    return Data(("<!doctype html><meta charset=\"utf-8\"><meta http-equiv=\"Content-Security-Policy\" content=\""
      + metaPolicy + "\">").utf8) + html
  }

  public func page(_ html: String) -> String { String(decoding: page(Data(html.utf8)), as: UTF8.self) }

  /// The answer for `url`, of `mimeType`, `length` bytes long; text is UTF-8.
  public func response(for url: URL, mimeType: String, length: Int) -> URLResponse {
    let text = mimeType.hasPrefix("text/")
    guard let headers else {
      return URLResponse(url: url, mimeType: mimeType, expectedContentLength: length, textEncodingName: text ? "utf-8" : nil)
    }
    var fields = headers
    fields["Content-Type"] = mimeType + (text ? "; charset=utf-8" : "")
    return HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: fields)!
  }

  /// The type a file's extension names, or `application/octet-stream`.
  public static func mimeType(forExtension ext: String) -> String {
    UTType(filenameExtension: ext)?.preferredMIMEType ?? "application/octet-stream"
  }
}

/// A reader page's custom-scheme handler in both apps: each request is checked at once, answered by work started for
/// it, and dropped unanswered when WebKit stops it or the reader cancels it. Each app's subclass says what a request
/// may ask for and how it is answered.
@MainActor open class DocumentSchemeHandler: NSObject, WKURLSchemeHandler {
  /// What answers an accepted request; nil drops it unanswered, as when the reader has gone.
  public typealias Work = @MainActor () async throws -> (response: URLResponse, data: Data)?
  private var requests: [ObjectIdentifier: Task<Void, Never>] = [:]

  public override init() { super.init() }

  /// Checks `request` before any work starts; a throw fails it at once, without `failed`.
  open func accept(_ request: URLRequest) throws -> Work { throw URLError(.unsupportedURL) }

  /// Starts `work`. RelayBar ties it to the renderer's scope; nil drops the request unanswered.
  open func spawn(_ work: @escaping @MainActor () async -> Void) -> Task<Void, Never>? { Task { await work() } }

  /// Hears an error from the work for a request that is still wanted, before WebKit does.
  open func failed(_ error: any Error) {}

  public func webView(_ webView: WKWebView, start task: any WKURLSchemeTask) { start(task) }
  public func webView(_ webView: WKWebView, stop task: any WKURLSchemeTask) { stop(task) }

  public func start(_ task: any WKURLSchemeTask) {
    let key = ObjectIdentifier(task)
    let work: Work
    do { work = try accept(task.request) } catch { task.didFailWithError(error); return }
    requests[key] = spawn { [self] in
      do {
        let answer = try await work()
        guard !Task.isCancelled, requests[key] != nil, let answer else { return }
        task.didReceive(answer.response); task.didReceive(answer.data); task.didFinish()
        requests[key] = nil
      } catch {
        guard !Task.isCancelled, requests[key] != nil else { return }
        failed(error)
        task.didFailWithError(error); requests[key] = nil
      }
    }
  }

  public func stop(_ task: any WKURLSchemeTask) {
    requests.removeValue(forKey: ObjectIdentifier(task))?.cancel()
  }

  /// Drops every request under way, as when the reader shows another page.
  public func cancelAll() {
    for request in requests.values { request.cancel() }
    requests.removeAll()
  }

  /// How many requests are under way.
  public var pending: Int { requests.count }
}
