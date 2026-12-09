import Foundation
import Network
import os

/// Asks one web address what is serving it: one GET in its own session that keeps and sends nothing, three seconds at
/// most, no more than `byteLimit` bytes of the body read, and the session torn down before it returns. RelayBar's
/// Website Labels asks loopback ports with `Policy.loopback`; the mobile app asks a website it shows, through that
/// host's proxy, with `Policy.website`. Each app reads a name from the answer in its own way.
public struct HTTPServiceProbe: Sendable {
  /// Which addresses a probe asks, the request it sends, and how far it follows the server.
  public struct Policy: Sendable {
    /// The request sent to a URL, or nil when the URL is refused and nothing is sent. Redirects are rebuilt through it.
    public var request: @Sendable (URL) -> URLRequest?
    /// How many redirects are followed, each only to the same host and port. At zero the redirect is the answer.
    public var redirectLimit: Int
    /// False: no challenge is answered, a trust challenge included, and the response that asked for credentials is
    /// the answer. True: the system's default handling, as for a website over HTTPS.
    public var answersChallenges: Bool
    /// The proxies the session goes through; none sends straight to the address.
    public var proxies: [ProxyConfiguration]

    public init(request: @escaping @Sendable (URL) -> URLRequest?, redirectLimit: Int, answersChallenges: Bool,
                proxies: [ProxyConfiguration] = []) {
      self.request = request; self.redirectLimit = redirectLimit
      self.answersChallenges = answersChallenges; self.proxies = proxies
    }

    /// RelayBar's Website Labels: plain HTTP to 127.0.0.1, localhost or ::1 only, with fixed headers and no user
    /// information, at most three redirects, and no challenge answered.
    public static let loopback = Policy(request: { HTTPServiceProbe.request(for: $0) }, redirectLimit: HTTPServiceProbe.redirectLimit,
                                        answersChallenges: false)

    /// The mobile app's website title: the page's own address through the host's proxies, with the browser's user
    /// agent when it has one; a redirect is not followed.
    public static func website(userAgent: String?, proxies: [ProxyConfiguration]) -> Policy {
      Policy(request: { url in
        var request = URLRequest(url: url)
        if let userAgent { request.setValue(userAgent, forHTTPHeaderField: "User-Agent") }
        return request
      }, redirectLimit: 0, answersChallenges: true, proxies: proxies)
    }
  }

  /// What answered: the response and at most `byteLimit` bytes of its body.
  public struct Answer: Sendable {
    public let response: HTTPURLResponse
    public let body: Data
    /// True when reading the body failed before its end or the limit.
    public let interrupted: Bool
  }

  public static let loopbackHosts: Set<String> = ["127.0.0.1", "localhost", "::1"]
  public static let byteLimit = WebsiteName.byteLimit
  public static let timeout: TimeInterval = 3
  public static let redirectLimit = 3

  public let policy: Policy
  public init(policy: Policy = .loopback) { self.policy = policy }

  /// The answer; nil when the URL is refused or nothing answered. The session is invalidated and its teardown awaited
  /// before this returns.
  public func fetch(_ url: URL) async -> Answer? {
    guard let request = policy.request(url), let target = request.url else { return nil }
    let delegate = ProbeSessionDelegate(origin: target, policy: policy)
    let session = URLSession(configuration: Self.configuration(proxies: policy.proxies), delegate: delegate, delegateQueue: nil)
    let result = await exchange(request, session: session, delegate: delegate)
    session.invalidateAndCancel()
    await delegate.invalidated()
    return result
  }

  private func exchange(_ request: URLRequest, session: URLSession, delegate: ProbeSessionDelegate) async -> Answer? {
    let bytes: URLSession.AsyncBytes
    let response: URLResponse
    do {
      (bytes, response) = try await session.bytes(for: request)
    } catch {
      // A server that asked for credentials answered, even though it was given none.
      guard let asking = delegate.challengeResponse else { return nil }
      return Answer(response: asking, body: Data(), interrupted: false)
    }
    guard let http = response as? HTTPURLResponse else { return nil }
    var body = Data(), interrupted = false
    do {
      for try await byte in bytes {
        body.append(byte)
        if body.count == Self.byteLimit { break }
      }
    } catch {
      // A body cut short still came from a server that answered.
      interrupted = true
    }
    bytes.task.cancel()
    return Answer(response: http, body: body, interrupted: interrupted)
  }

  /// The one request the loopback policy sends to `url`, or nil when the URL is not plain HTTP to loopback.
  /// It carries no user information from the URL, no cookies, and fixed headers that say nothing
  /// about this Mac, its language or this app's version. Redirects are rebuilt through this too.
  public static func request(for url: URL) -> URLRequest? {
    guard isLoopback(url), var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
      return nil
    }
    components.user = nil
    components.password = nil
    guard let target = components.url else { return nil }
    var request = URLRequest(url: target, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: timeout)
    request.httpShouldHandleCookies = false
    for (name, value) in fixedHeaders {
      request.setValue(value, forHTTPHeaderField: name)
    }
    return request
  }

  /// Sent with every loopback probe in place of the system's defaults, which name the app, its version and
  /// the person's languages.
  public static let fixedHeaders = [
    "User-Agent": "Mozilla/5.0",
    "Accept": "text/html,*/*;q=0.8",
    "Accept-Language": "en"
  ]

  /// True for a plain HTTP URL whose host is 127.0.0.1, localhost or ::1. HTTPS is refused: evaluating
  /// a certificate can fetch from addresses the certificate names, and Open Website only uses HTTP.
  public static func isLoopback(_ url: URL) -> Bool {
    guard url.scheme?.lowercased() == "http" else { return false }
    guard let host = url.host(percentEncoded: false)?.lowercased() else { return false }
    return loopbackHosts.contains(host)
  }

  /// True when both URLs name the same host and the same port.
  public static func isSameHostAndPort(_ url: URL, as origin: URL) -> Bool {
    let sameHost = url.host(percentEncoded: false)?.lowercased() == origin.host(percentEncoded: false)?.lowercased()
    return sameHost && port(of: url) == port(of: origin)
  }

  /// An ephemeral session that keeps and sends nothing: no cookies, no credentials, no cache, through `proxies` only.
  public static func configuration(proxies: [ProxyConfiguration] = []) -> URLSessionConfiguration {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.httpCookieStorage = nil
    configuration.httpCookieAcceptPolicy = .never
    configuration.httpShouldSetCookies = false
    configuration.urlCredentialStorage = nil
    configuration.urlCache = nil
    // A loopback request must never be handed to a configured proxy; a host's own proxies are given here.
    configuration.connectionProxyDictionary = [:]
    configuration.proxyConfigurations = proxies
    configuration.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
    configuration.timeoutIntervalForRequest = timeout
    configuration.timeoutIntervalForResource = timeout
    return configuration
  }

  private static func port(of url: URL) -> Int? {
    if let port = url.port { return port }
    switch url.scheme?.lowercased() {
    case "http": return 80
    case "https": return 443
    default: return nil
    }
  }
}

/// Keeps one probe on its origin: a redirect is followed only as the policy's own request to the same host and port,
/// at most `redirectLimit` times, and a challenge is answered only when the policy says so.
private final class ProbeSessionDelegate: NSObject, URLSessionTaskDelegate, Sendable {
  private let origin: URL
  private let policy: HTTPServiceProbe.Policy
  private let redirects = OSAllocatedUnfairLock(initialState: 0)
  private let refused = OSAllocatedUnfairLock<HTTPURLResponse?>(initialState: nil)
  private struct Teardown {
    var isInvalid = false
    var waiter: CheckedContinuation<Void, Never>?
  }
  private let teardown = OSAllocatedUnfairLock(initialState: Teardown())

  init(origin: URL, policy: HTTPServiceProbe.Policy) {
    self.origin = origin
    self.policy = policy
  }

  /// The response that asked for credentials, when the probe refused to give any.
  var challengeResponse: HTTPURLResponse? { refused.withLock { $0 } }

  func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                  newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
    let count = redirects.withLock { followed in
      followed += 1
      return followed
    }
    guard
      count <= policy.redirectLimit,
      let next = request.url,
      HTTPServiceProbe.isSameHostAndPort(next, as: origin),
      let rebuilt = policy.request(next)
    else {
      // The redirect response itself ends the probe; it still counts as an answer.
      completionHandler(nil)
      return
    }
    // Never the request the server proposed: the probe's own request to the new address.
    completionHandler(rebuilt)
  }

  // The async form of the challenge callback: the completion-handler form's signature differs between SDK
  // versions, and a form that does not match exactly is silently never called.
  func urlSession(_ session: URLSession, task: URLSessionTask,
                  didReceive challenge: URLAuthenticationChallenge) async -> (URLSession.AuthChallengeDisposition, URLCredential?) {
    if policy.answersChallenges { return (.performDefaultHandling, nil) }
    // No challenge is answered. Going on without a credential would send the request again, so the
    // probe stops here and keeps the response that asked. The loopback probe never speaks TLS, so a trust
    // challenge is refused as well and no certificate is evaluated.
    if challenge.protectionSpace.authenticationMethod != NSURLAuthenticationMethodServerTrust {
      let asking = challenge.failureResponse as? HTTPURLResponse
      refused.withLock { $0 = asking }
    }
    return (.cancelAuthenticationChallenge, nil)
  }

  func urlSession(_ session: URLSession, didBecomeInvalidWithError error: (any Error)?) {
    let waiter = teardown.withLock { state -> CheckedContinuation<Void, Never>? in
      state.isInvalid = true
      let waiter = state.waiter
      state.waiter = nil
      return waiter
    }
    waiter?.resume()
  }

  /// Returns once the session has finished invalidating, so a probe leaves nothing running behind it.
  func invalidated() async {
    await withCheckedContinuation { continuation in
      let isInvalid = teardown.withLock { state -> Bool in
        if !state.isInvalid { state.waiter = continuation }
        return state.isInvalid
      }
      if isInvalid { continuation.resume() }
    }
  }
}
