import CompositionFixtures
import Foundation
import HouseStyle
import PreviewSupport
import XCTest

/// Outside a shared plugin's own declarations, no shared code names one. Each app's scan reads the shared sources
/// again with the names of its own plugin list.
final class SharedPluginNameScanTests: XCTestCase {
    static let repository = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    static let shared = repository.appendingPathComponent("Packages/AppComposition/Sources")
    static let apps = ["Apps/RelayBar/Sources", "Apps/RelayBarMobile/Sources"].map { repository.appendingPathComponent($0) }

    func testOutsideItsOwnDeclarationsNoSharedCodeNamesAPlugin() throws {
        let names = try PluginNameScan.names(of: [PreviewPlugins.notebook, PreviewPlugins.table, PreviewPlugins.moreImages,
                                                  PreviewPlugins.promptSearch, PreviewPlugins.websiteLabels,
                                                  PaperAppearance.plugin], in: [Self.shared] + Self.apps)
        let hits = try PluginNameScan.hits(in: Self.shared, names: names)
        let unexplained = PluginNameScan.unexplained(hits, allowed: PluginNameScan.sharedAllowed)
        XCTAssertEqual(unexplained, [], "A plugin named outside its own declarations:\n" + unexplained.joined(separator: "\n"))
        XCTAssertEqual(PluginNameScan.unused(PluginNameScan.sharedAllowed, hits: hits), [], "allowed but no longer named")
    }
}
