#if os(macOS)
  import CompositionFixtures
  import Foundation
  import Testing

  @testable import MobileCore

  /// The website title the service browser shows, asked of a loopback fixture: only a whole 2xx HTML answer names
  /// the page, a redirect is not followed, and a title naming the app's own user agent is not taken as the page's.
  @Test func aWebsiteTitleComesOnlyFromAWholeSuccessfulHTMLAnswer() async throws {
    let server = try await ProbeHTTPServer()
    defer { server.stop() }
    let origin = "http://127.0.0.1:\(server.port)"
    let agent = "Mozilla/5.0 RelayBar/Fixture"
    server.serve("/titled", with: ProbeHTTPServer.response("200 OK", body: "<title>Notebook Home</title>"))
    server.serve("/moved", with: ProbeHTTPServer.response("302 Found", headers: ["Location: /titled"]))
    server.serve("/missing", with: ProbeHTTPServer.response("404 Not Found", body: "<title>Not Found</title>"))
    server.serve("/own", with: ProbeHTTPServer.response("200 OK", body: "<title>Fixture start page</title>"))
    server.serve(
      "/plain",
      with: Data("HTTP/1.1 200 OK\r\nContent-Type: text/plain\r\nContent-Length: 19\r\nConnection: close\r\n\r\n<title>Text</title>".utf8))
    server.serve(
      "/partial",
      with: Data("HTTP/1.1 200 OK\r\nContent-Type: text/html\r\nContent-Length: 4096\r\n\r\n<title>Partial</title>".utf8),
      keepingOpen: true)
    func title(_ path: String) async -> String? { await fetchTitle(URL(string: origin + path)!, [], agent) }

    #expect(await title("/titled") == "Notebook Home")
    #expect(server.requests.last?.contains("User-Agent: \(agent)") == true)
    #expect(await title("/moved") == nil)
    #expect(server.paths.last == "/moved", "the redirect is not followed")
    #expect(await title("/missing") == nil)
    #expect(await title("/own") == nil, "a page naming the app's own user agent token is not the website's title")
    #expect(await title("/plain") == nil)
    #expect(await title("/partial") == nil, "a body cut short does not name the page")
    #expect(await fetchTitle(URL(string: origin + "/titled")!, [], nil) == "Notebook Home")
  }
#endif
