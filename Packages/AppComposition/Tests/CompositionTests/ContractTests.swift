import AssetGrouping
import BridgeProtocol
import CompositionFixtures
import Foundation
import XCTest

final class ContractTests: XCTestCase {
    #if os(macOS)
    func testOnlyNamedFailuresEndTheSession() throws {
        XCTAssertNoThrow(try BridgeResponse().checked())
        XCTAssertThrowsError(try BridgeResponse(error: "File missing.").checked()) { error in
            XCTAssertNil((error as? BridgeError)?.sessionFailure, "A file error leaves the session usable")
        }
        let closing = BridgeResponse(error: "Closing.", sessionFailure: .unavailable)
        XCTAssertThrowsError(try closing.checked()) { error in
            XCTAssertEqual((error as? BridgeError)?.sessionFailure, .unavailable)
            XCTAssertEqual(error.localizedDescription, "Closing.")
        }
    }

    func testTheRequestShapeIsStable() throws {
        let payload = Data(#"{"operation":"deleteBatch","targets":[{"listingID":"00000000-0000-0000-0000-000000000001","path":"/photos/a.jpg"}]}"#.utf8)
        let request = try JSONDecoder().decode(BridgeRequest.self, from: payload)
        XCTAssertEqual(request.targets?.first?.path, "/photos/a.jpg")
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(request)) as? [String: Any])
        XCTAssertEqual(json["operation"] as? String, "deleteBatch")
        XCTAssertNil(json["version"], "requests are calls in one process and carry no protocol version")
    }

    #endif

    func testGroupingKeepsDocumentsIndependentAndRejectsAmbiguousOwners() {
        let media = ["a.png", "a.jpg", "a.detail.png", "other/a.png"]
        let files = ["a.md", "a.html", "a.json", "a.png.prompt.json", "a.detail.xyz.txt", "other/a.json"]
        XCTAssertEqual(AssetCompanionNames.groups(media: media, files: files), [
            "a.png": ["a.png.prompt.json"], "a.detail.png": ["a.detail.xyz.txt"], "other/a.png": ["other/a.json"]
        ])
        for fixture in CompanionGroupingFixture.all {
            XCTAssertEqual(AssetCompanionNames.groups(media: fixture.files, files: fixture.files), fixture.groups, fixture.name)
        }
    }
}
