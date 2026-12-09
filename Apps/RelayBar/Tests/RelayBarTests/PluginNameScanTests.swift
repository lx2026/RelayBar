import PreviewSupport
import ReaderCore
import HouseStyle
import CompositionFixtures
import Foundation
import XCTest
@testable import RelayBar

/// Outside a plugin's own declarations, the place RelayBar lists the plugins it mounts, the kernel and the Plugins
/// window's composer, no Mac code names a plugin: screens and features ask what a place declares.
final class PluginNameScanTests: XCTestCase {
    static let repository = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    static let sources = repository.appendingPathComponent("Apps/RelayBar/Sources")
    static let shared = repository.appendingPathComponent("Packages/AppComposition/Sources")
    /// The app's files beside its sources: its property list.
    static let packaging = repository.appendingPathComponent("Apps/RelayBar/Packaging")

    /// Where RelayBar's sources name a plugin on purpose, outside a plugin's own file, each declaration with its
    /// reason. A key is the file and the exact declaration, `Type.member`, whose extent the scan finds by its braces; a
    /// literal adds its text. A plugin's own file, under a `Plugins` folder, names it freely; the trees that place
    /// plugins name none, and no entry may allow one.
    static let allowed: [String: String] = [
        // Words a plugin's own feature uses for its store or its search source.
        "ReaderKit/Comments/CommentsFeature.swift:CommentsFeature.run:\"comments\"": "Comments' own feature names its store",
        "ReaderKit/Comments/RemoteComments.swift:RemoteCommentsFeature.run:\"comments\"":
            "Comments' own feature names its store on a host",
        "ReaderKit/Services/ReaderPromptSearch.swift:ReaderPromptSearch.source:\"prompt-search\"": "Prompt Search's own search source",
        "ReaderKit/Models/BuiltInKinds.swift:BuiltInKinds.moreImages": "More Image Formats' kind addition, listed with the reader extensions",
        // The one list of the plugins RelayBar mounts, and what is read from it as a whole.
        "RelayBar/RelayBarComposition.swift:RelayBarComposition.plugins": "the plugins RelayBar mounts",
        "RelayBar/RelayBarComposition.swift:RelayBarComposition.init": "the list is the default of the plugins input",
        "ReaderKit/Models/BuiltInKinds.swift:BuiltInKinds.extensions": "the reader extensions, More Image Formats' included",
        "RelayBar/ReaderRemoteHelper.swift:ReaderRemoteHelper.script": "the remote helper lists the kinds of the mounted plugins",
        "RelayBar/RelayPreferences.swift:RelayBarPreferences.init": "a file saved under a plugin's former id still loads",
        // Settings > Previews lists one Images row whose extensions include those More Image Formats adds.
        "ReaderKit/Services/ReaderComposition.swift:ReaderComposition.descriptors": "the Images row's extensions, More Image Formats' included",
        // Words that are also a title, used for something else.
        "ReaderViews/Views/CommentsViews.swift:CommentsButton.body:\"Comments\"": "the comments button's help, the panel's name",
        "ReaderViews/Views/CommentsViews.swift:CommentsList.body:\"Comments\"": "the comments panel's heading",
    ]

    /// The declarations that build the trees: none may be allowed to name a plugin.
    static let treeBuilders = ["RelayBarComposition.tree", "ReaderComposition.tree", "ReaderComposition.mediaNodes"]

    /// Where the shared sources name one of RelayBar's own plugins: words its ids share there.
    static let inShared: [String: String] = [
        "DocumentReview/CommentsFile.swift:CommentsFile.apply:\"comments\"": "the comments file's field",
        "DocumentReview/CommentsFile.swift:CommentsFile.init:\"comments\"": "the comments file's field",
        "DocumentReview/CommentsFile.swift:CommentsFile.update:\"comments\"": "the comments file's field",
        "DocumentReview/CommentsFile.swift:CommentsFile.folder:\"comments\"": "the folder comments files are kept in",
    ]

    /// Reads that name a plugin and can only go at a later step, with the reason and the step. Must stay short.
    static let later: [String: String] = [:]

    func testOutsideItsOwnDeclarationsTheListAndThePluginsWindowNoMacCodeNamesAPlugin() throws {
        let names = try PluginNameScan.names(of: RelayBarComposition.plugins.descriptors, in: [Self.sources, Self.shared])
        XCTAssertGreaterThan(names.ids.count, 8)
        let hits = try PluginNameScan.hits(in: Self.sources, names: names)
            + PluginNameScan.hits(in: Self.packaging, names: names)
        let all = Self.allowed.merging(Self.later) { a, _ in a }
        let unexplained = PluginNameScan.unexplained(hits, allowed: all)
        XCTAssertEqual(unexplained, [], "A plugin named outside its own declarations:\n" + unexplained.joined(separator: "\n"))
        XCTAssertEqual(PluginNameScan.unused(all, hits: hits), [], "allowed but no longer named")

        // The shared sources, read with RelayBar's own plugins' names.
        let shared = try PluginNameScan.hits(in: Self.shared, names: names)
        let sharedAllowed = PluginNameScan.sharedAllowed.merging(Self.inShared) { a, _ in a }
        let unexplainedShared = PluginNameScan.unexplained(shared, allowed: sharedAllowed)
        XCTAssertEqual(unexplainedShared, [], "A RelayBar plugin named in shared code:\n" + unexplainedShared.joined(separator: "\n"))
        XCTAssertEqual(PluginNameScan.unused(Self.inShared, hits: shared), [], "allowed but no longer named")
        XCTAssertEqual(all.keys.filter { key in Self.treeBuilders.contains { key.contains(":" + $0) } }, [],
                       "a tree builder names no plugin")
    }

    /// A plugin is constructed only in its own file, under a `Plugins` folder.
    func testNoMacCodeOutsideAPluginsFileConstructsAPlugin() throws {
        XCTAssertEqual(try PluginNameScan.constructionsOutsidePluginFiles(in: Self.sources).map(\.description), [])
    }
}
