import CompositionFixtures
import Foundation
import XCTest

/// Outside a plugin's own declarations and the kernel, no shared code names a plugin of either app.
final class SharedPluginNameScanTests: XCTestCase {
    static let repository = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    static let shared = repository.appendingPathComponent("Packages/AppComposition/Sources")
    static let apps = ["Apps/RelayBar/Sources", "Apps/RelayBarMobile/Sources"].map { repository.appendingPathComponent($0) }

    /// Where the shared sources name a plugin on purpose, each declaration with its reason.
    static let allowed: [String: String] = [
        // Each shared plugin's own declarations.
        "PreviewSupport/PreviewPolicy.swift:notebook:\"notebook-preview\"": "Notebook Preview's id",
        "PreviewSupport/PreviewPolicy.swift:table:\"table-preview\"": "Table Preview's id",
        "PreviewSupport/PreviewPolicy.swift:moreImages:\"more-images\"": "More Image Formats' id",
        "PreviewSupport/PreviewPolicy.swift:promptSearch:\"prompt-search\"": "Prompt Search's id",
        "PreviewSupport/PreviewPolicy.swift:websiteLabels:\"service-labels\"": "Website Labels' id",
        "PreviewSupport/PreviewPolicy.swift:websiteLabels:\"services\"": "Website Labels' former id, so saved choices still load",
        "HouseStyle/PaperAppearance.swift:plugin:\"paper\"": "Paper Appearance's id",
        "ReaderCore/FileKinds.swift:moreImages": "More Image Formats' kind addition, with its extensions",
        // Words that are also an id, used for something else.
        "HouseStyle/HousePalette.swift:paper:\"paper\"": "the paper colour's name",
        "PreviewSupport/HTTPServiceProbe.swift:loopbackHosts:\"localhost\"": "the host name localhost",
        "DocumentReview/CommentsFile.swift:apply:\"comments\"": "the comments file's field",
        "DocumentReview/CommentsFile.swift:init:\"comments\"": "the comments file's field",
        "DocumentReview/CommentsFile.swift:update:\"comments\"": "the comments file's field",
        "DocumentReview/CommentsFile.swift:subfolder:\"comments\"": "the folder comments files are kept in",
        "CompositionFixtures/DocumentReviewFixture.swift:DocumentReviewFixture:\"comments\"": "a test fixture's comments file",
    ]

    func testOutsideItsOwnDeclarationsNoSharedCodeNamesAPlugin() throws {
        let names = try PluginNameScan.names(in: [Self.shared] + Self.apps)
        let hits = try PluginNameScan.hits(in: Self.shared, names: names)
        let unexplained = PluginNameScan.unexplained(hits, allowed: Self.allowed)
        XCTAssertEqual(unexplained, [], "A plugin named outside its own declarations:\n" + unexplained.joined(separator: "\n"))
        XCTAssertEqual(PluginNameScan.unused(Self.allowed, hits: hits), [], "allowed but no longer named")
    }
}
