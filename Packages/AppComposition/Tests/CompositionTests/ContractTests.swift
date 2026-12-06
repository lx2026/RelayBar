import AssetGrouping
import CompositionFixtures
import Foundation
import XCTest

final class ContractTests: XCTestCase {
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
