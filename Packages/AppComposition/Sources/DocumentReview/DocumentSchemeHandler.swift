import Foundation
import UniformTypeIdentifiers
import WebKit

/// Where a reader page's own files come from: a document's folder, reached by the custom-scheme host WebKit asks for.
/// RelayBar reads a local folder through descriptors or a host folder through the broker; the mobile app reads the
/// host folder over SFTP. The shared handler reads every file a page asks for through it, within the page's budget.
public protocol DocumentResourceSource: Sendable {
  /// The custom-scheme host the page is served from, and the only one this source answers.
  var host: String { get }
  /// The path `url` names within the source, checked before the request counts against the page's budget; a throw
  /// refuses the request at once.
  func path(of url: URL) throws -> String
  /// The bytes of `path`, as `path(of:)` gave it, refused over `limit` or outside the folder.
  func data(at path: String, limit: Int) async throws -> Data
}

/// A page asked for more files, or more bytes, than its policy's budget allows.
public struct PageBudgetExceeded: LocalizedError, Equatable {
  public let message: String
  public var errorDescription: String? { message }
  static let files = PageBudgetExceeded(message: "This page requests too many files.")
  static func bytes(_ budget: Int) -> PageBudgetExceeded {
    PageBudgetExceeded(message: "Page resources exceed \(budget >> 20) MiB.")
  }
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

/// A reader page's custom-scheme handler in both apps: each request is checked at once against the page's source,
/// answered by work started for it, and dropped unanswered when WebKit stops it or the reader cancels it. Every file
/// the page asks for is read through its `DocumentResourceSource` within the policy's budget, and every answer carries
/// the policy's headers. Each app's subclass says which source the page reads and how a checked request is answered.
@MainActor open class DocumentSchemeHandler: NSObject, WKURLSchemeHandler {
  public typealias Answer = (response: URLResponse, data: Data)
  /// What answers an accepted request; nil drops it unanswered, as when the reader has gone.
  public typealias Work = @MainActor () async throws -> Answer?
  /// The app's scheme, headers, page policy and budget.
  public let policy: SchemePolicy
  private var requests: [ObjectIdentifier: Task<Void, Never>] = [:]
  /// The files the page has asked for, and the bytes each came to, since `beginPage()`.
  private var asked: Set<String> = []
  private var served: [String: Int] = [:]
  private var servedBytes = 0
  private var page = UUID()

  public init(policy: SchemePolicy) { self.policy = policy; super.init() }

  /// The source of the page on show; nil refuses every request.
  open var source: (any DocumentResourceSource)? { nil }

  /// The work that answers a request for `path` of `source`, once the request has been checked.
  open func work(for url: URL, path: String, from source: any DocumentResourceSource) throws -> Work {
    throw URLError(.unsupportedURL)
  }

  /// Checks `request` before any work starts; a throw fails it at once, without `failed`. A request is answered only
  /// for the page's own scheme and source host, with no user, password or port, by GET, and for a path the source
  /// accepts.
  open func accept(_ request: URLRequest) throws -> Work {
    guard let source, let url = request.url, url.scheme == policy.scheme, url.host == source.host, url.user == nil,
          url.password == nil, url.port == nil, request.httpMethod == nil || request.httpMethod == "GET"
    else { throw URLError(.badURL) }
    return try work(for: url, path: source.path(of: url), from: source)
  }

  /// A new page: its budget starts afresh.
  public func beginPage() {
    asked.removeAll(); served.removeAll(); servedBytes = 0; page = UUID()
  }

  /// The bytes of `path`, read through `source` within `limit` and the page's budget: at most the policy's number of
  /// different files, and of bytes together. A file asked for again counts once, by its latest size.
  public func read(_ path: String, limit: Int, from source: any DocumentResourceSource) async throws -> Data {
    if !asked.contains(path) {
      guard asked.count < policy.budget.requests else { throw PageBudgetExceeded.files }
      asked.insert(path)
    }
    let token = page, room = policy.budget.bytes - servedBytes + (served[path] ?? 0)
    let data = try await source.data(at: path, limit: min(limit, room))
    guard token == page else { throw CancellationError() }
    let before = served[path] ?? 0
    guard servedBytes - before + data.count <= policy.budget.bytes else { throw PageBudgetExceeded.bytes(policy.budget.bytes) }
    servedBytes += data.count - before
    served[path] = data.count
    return data
  }

  /// A file's answer: its bytes as the type its extension names.
  public func serve(_ data: Data, for url: URL, mimeType: String) -> Answer {
    (policy.response(for: url, mimeType: mimeType, length: data.count), data)
  }

  /// A page's answer: its markup as the policy serves a page.
  public func servePage(_ html: Data, for url: URL) -> Answer {
    let delivered = policy.page(html)
    return (policy.response(for: url, mimeType: "text/html", length: delivered.count), delivered)
  }

  /// What `request` would be answered with, without WebKit, for a test or a check.
  public func answer(_ request: URLRequest) async throws -> Answer? { try await accept(request)() }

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
