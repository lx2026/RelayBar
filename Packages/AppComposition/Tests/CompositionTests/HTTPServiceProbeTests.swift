import CompositionFixtures
import Foundation
import PreviewSupport
import XCTest

/// The shared probe under both policies. RelayBar's own tests go through its loopback policy in detail (refused
/// addresses, redirects, challenges, limits); these check what the two policies share and where they differ.
final class HTTPServiceProbeTests: XCTestCase {
    func testTheLoopbackPolicyFollowsASameHostRedirectAndTheWebsitePolicyStopsAtIt() async throws {
        let server = try await ProbeHTTPServer()
        defer { server.stop() }
        let origin = "http://127.0.0.1:\(server.port)"
        server.serve("/moved", with: ProbeHTTPServer.response("302 Found", headers: ["Location: /titled"]))
        server.serve("/titled", with: ProbeHTTPServer.response("200 OK", body: "<title>Fixture</title>"))

        let loopback = await HTTPServiceProbe().fetch(URL(string: "\(origin)/moved")!)
        XCTAssertEqual(loopback?.response.statusCode, 200)
        XCTAssertEqual(server.paths, ["/moved", "/titled"])

        let website = await HTTPServiceProbe(policy: .website(userAgent: "Agent RelayBar/7", proxies: [])).fetch(URL(string: "\(origin)/moved")!)
        XCTAssertEqual(website?.response.statusCode, 302, "The redirect is the answer")
        XCTAssertEqual(server.paths, ["/moved", "/titled", "/moved"])
        XCTAssertTrue(server.requests.last?.contains("User-Agent: Agent RelayBar/7") == true)
        XCTAssertEqual(website?.interrupted, false)
    }

    func testTheWebsitePolicySendsToAnyAddressItIsGivenAndTheLoopbackPolicyRefusesOthers() async throws {
        let server = try await ProbeHTTPServer()
        defer { server.stop() }
        server.serve("/", with: ProbeHTTPServer.response("200 OK", body: "<title>Fixture</title>"))
        // 127.1 reaches this listener too.
        let url = URL(string: "http://127.1:\(server.port)/")!
        let refused = await HTTPServiceProbe().fetch(url)
        XCTAssertNil(refused)
        XCTAssertTrue(server.requests.isEmpty)
        let asked = await HTTPServiceProbe(policy: .website(userAgent: nil, proxies: [])).fetch(url)
        XCTAssertEqual(asked.map { String(decoding: $0.body, as: UTF8.self) }, "<title>Fixture</title>")
        XCTAssertFalse(server.requests.first?.contains("Accept-Language: en\r\n") == true, "The loopback headers are its own")
    }

    func testBothPoliciesKeepNothingAndGiveUpAfterThreeSeconds() {
        let configuration = HTTPServiceProbe.configuration(proxies: [])
        XCTAssertNil(configuration.httpCookieStorage)
        XCTAssertNil(configuration.urlCache)
        XCTAssertNil(configuration.urlCredentialStorage)
        XCTAssertEqual(configuration.timeoutIntervalForRequest, 3)
        XCTAssertEqual(configuration.timeoutIntervalForResource, 3)
        XCTAssertEqual(HTTPServiceProbe.Policy.loopback.redirectLimit, 3)
        XCTAssertEqual(HTTPServiceProbe.Policy.website(userAgent: nil, proxies: []).redirectLimit, 0)
    }
}
