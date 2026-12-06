import BridgeProtocol
import Foundation
import XCTest
@testable import RelayBar

/// The start-page request is sent only after a handoff's checks, carries nothing and grants nothing; Frame's
/// Browse in RelayBar… request is accepted only in its exact form.
@MainActor final class FrameStartPageRequestTests: XCTestCase {
    private func broker(_ frame: FrameApplication, allowed: Bool, listening: Bool,
                        now: @escaping () -> Date = Date.init) throws -> FrameBridgeBroker {
        let name = "FrameStartPage-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defaults.set(allowed, forKey: "frameViewer.readAccess.v1")
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("rbs-\(UUID().uuidString.prefix(8))")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let broker = FrameBridgeBroker(catalog: RemoteServerCatalog(defaults: defaults), defaults: defaults,
                                       socketRoot: { root }, frame: frame, now: now)
        if listening { broker.start() }
        addTeardownBlock {
            await broker.shutdown()
            UserDefaults.standard.removePersistentDomain(forName: name)
            try? FileManager.default.removeItem(at: root)
        }
        return broker
    }

    func testTheRequestFollowsTheHandoffChecksAndGrantsNothing() async throws {
        let installed = try StartPageFrameFixture(self)
        var sent: [(URL, URL)] = []
        let frame = FrameApplication(locate: { installed.url }, verify: { _ in }, open: { request, application, _ in sent.append((request, application)) })

        let notListening = try broker(frame, allowed: true, listening: false)
        XCTAssertFalse(notListening.showStartPage(onFailure: { XCTFail("Unexpected launch failure") }), "Nothing is sent while the bridge does not listen")
        let notAllowed = try broker(frame, allowed: false, listening: true)
        XCTAssertFalse(notAllowed.showStartPage(onFailure: { XCTFail("Unexpected launch failure") }))
        XCTAssertFalse(notAllowed.isAllowed, "No consent is asked for and none is given")
        XCTAssertNotNil(notAllowed.handle(BridgeRequest("catalog")).error, "A Frame not yet allowed in still gets nothing")
        XCTAssertTrue(sent.isEmpty)

        let allowed = try broker(frame, allowed: true, listening: true)
        XCTAssertTrue(allowed.showStartPage(onFailure: { XCTFail("Unexpected launch failure") }))
        XCTAssertEqual(sent.count, 1)
        let nonce = try XCTUnwrap(sent.first.flatMap { FrameBridgeEnvironment.startPageNonce($0.0) })
        var redeem = BridgeRequest("startPage"); redeem.nonce = nonce
        redeem.path = "/srv"
        XCTAssertNotNil(allowed.handle(redeem).error)
        redeem.path = nil
        XCTAssertNil(allowed.handle(redeem).error)
        XCTAssertNotNil(allowed.handle(redeem).error, "The request can only be used once")
        XCTAssertEqual(sent.first?.1, installed.url, "The request goes to the Frame that was checked")
        var handoff = BridgeRequest("handoff"); handoff.nonce = UUID()
        XCTAssertNotNil(allowed.handle(handoff).error, "No handoff was created")
    }

    func testNonceExpiresAtRedemption() async throws {
        let installed = try StartPageFrameFixture(self)
        var nonce: UUID?
        let frame = FrameApplication(locate: { installed.url }, verify: { _ in }, open: { request, _, _ in
            nonce = FrameBridgeEnvironment.startPageNonce(request)
        })
        var date = Date.now
        let host = try broker(frame, allowed: true, listening: true, now: { date })
        for age in [59.0, 60.0, 61.0] {
            nonce = nil
            XCTAssertTrue(host.showStartPage(onFailure: { XCTFail("Unexpected launch failure") }))
            var request = BridgeRequest("startPage")
            request.nonce = try XCTUnwrap(nonce)
            date.addTimeInterval(age)
            XCTAssertEqual(host.handle(request).error == nil, age < 60, "Nonce age \(age) seconds")
        }
    }

    func testRemoteFilesRequestIsAcceptedOnlyInItsExactForm() throws {
        XCTAssertTrue(FrameBridgeEnvironment.isRemoteFilesRequest(try XCTUnwrap(URL(string: "relaybar://remote-files"))))
        for form in ["relaybar://remote-files/", "relaybar://remote-files/x", "relaybar://remote-files?path=/srv",
                     "relaybar://remote-files#x", "relaybar://user@remote-files", "relaybar://remote-files:22",
                     "relaybar://other", "frame-viewer://start", "RELAYBAR://remote-files"] {
            XCTAssertFalse(FrameBridgeEnvironment.isRemoteFilesRequest(try XCTUnwrap(URL(string: form))), form)
        }
    }

    func testTheBundleDeclaresTheRequestSchemeAndTheWireStaysAtSeven() throws {
        XCTAssertEqual(FrameBridgeEnvironment.protocolVersion, 7)
        let plist = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Packaging/Info.plist")
        let info = try XCTUnwrap(NSDictionary(contentsOf: plist))
        let types = try XCTUnwrap(info["CFBundleURLTypes"] as? [[String: Any]])
        XCTAssertEqual(types.flatMap { $0["CFBundleURLSchemes"] as? [String] ?? [] }, ["relaybar"])
    }
}
