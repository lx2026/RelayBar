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

    /// Where RelayBar's sources name a plugin on purpose, each declaration with its reason. A key is the file and the
    /// exact declaration, `Type.member`, whose extent the scan finds by its braces; a literal adds its text.
    static let allowed: [String: String] = [
        // Each plugin's own declarations: its descriptor, its id and title.
        "ReaderKit/Services/ReaderPlugins.swift:ReaderPlugins.notebook": "Notebook Preview's descriptor in the reader",
        "ReaderKit/Services/ReaderPlugins.swift:ReaderPlugins.table": "Table Preview's descriptor in the reader",
        "ReaderKit/Services/ReaderPlugins.swift:ReaderPlugins.moreImages": "More Image Formats' descriptor in the reader",
        "ReaderKit/Services/ReaderPlugins.swift:ReaderPlugins.promptSearch": "Prompt Search's descriptor in the reader",
        "ReaderKit/Services/ReaderPlugins.swift:ReaderPlugins.comments": "Comments' descriptor",
        "ReaderKit/Services/ReaderPlugins.swift:ReaderPlugins.comments:\"comments\"": "Comments' id",
        "ReaderKit/Services/ReaderPlugins.swift:ReaderPlugins.comments:\"Comments\"": "Comments' title",
        "RelayBar/RelayPlugins.swift:RelayPlugins.recovery": "Reconnect on Wake's descriptor",
        "RelayBar/RelayPlugins.swift:RelayPlugins.recovery:\"recovery\"": "Reconnect on Wake's id",
        "RelayBar/RelayPlugins.swift:RelayPlugins.recovery:\"Reconnect on Wake\"": "Reconnect on Wake's title",
        "RelayBar/RelayPlugins.swift:RelayPlugins.services": "Website Labels' descriptor in RelayBar",
        "RelayBar/RelayPlugins.swift:RelayPlugins.paperAppearance": "Paper Appearance's descriptor in RelayBar",
        "RelayBar/RelayPlugins.swift:RelayPlugins.promptSearch": "Prompt Search's descriptor in RelayBar",
        "RelayBar/RelayPlugins.swift:RelayPlugins.comments": "Comments' descriptor in RelayBar",
        "RelayBar/RelayPlugins.swift:RelayPlugins.notebook": "Notebook Preview's descriptor in RelayBar",
        "RelayBar/RelayPlugins.swift:RelayPlugins.table": "Table Preview's descriptor in RelayBar",
        "RelayBar/RelayPlugins.swift:RelayPlugins.moreImages": "More Image Formats' descriptor in RelayBar",
        "ReaderKit/Comments/CommentsFeature.swift:CommentsFeature.run:\"comments\"": "Comments' own feature names its store",
        "ReaderKit/Comments/RemoteComments.swift:RemoteCommentsFeature.run:\"comments\"":
            "Comments' own feature names its store on a host",
        "ReaderKit/Services/ReaderPromptSearch.swift:ReaderPromptSearch.source:\"prompt-search\"": "Prompt Search's own search source",
        "ReaderKit/Models/BuiltInKinds.swift:BuiltInKinds.moreImages": "More Image Formats' kind addition, listed with the reader extensions",
        // The place RelayBar lists the plugins it mounts: its plugins, the reader's extensions and the trees.
        "RelayBar/RelayPlugins.swift:RelayPlugins.all": "the plugins RelayBar mounts",
        "RelayBar/RelayBarComposition.swift:RelayBarComposition.plugins": "the plugins RelayBar mounts",
        "RelayBar/RelayBarComposition.swift:RelayBarComposition.readerPlugins": "the reader plugins RelayBar mounts",
        "RelayBar/RelayBarComposition.swift:RelayBarComposition.makeReader": "the reader is mounted with RelayBar's reader plugins",
        "RelayBar/RelayBarComposition.swift:RelayBarComposition.tree": "RelayBar's tree places each of its plugins' nodes",
        "RelayBar/RelayBarComposition.swift:RelayBarComposition.tree:\"recovery\"": "the node id of Reconnect on Wake's feature",
        "RelayBar/RelayBarComposition.swift:RelayBarComposition.tree:\"service-labels\"": "the node id of Website Labels' feature",
        "ReaderKit/Models/BuiltInKinds.swift:BuiltInKinds.extensions": "the reader extensions RelayBar mounts, each with its plugin",
        "ReaderKit/Models/BuiltInKinds.swift:BuiltInKinds.extensions:\"more-images\"": "More Image Formats' reader extension id",
        "ReaderKit/Models/BuiltInKinds.swift:BuiltInKinds.plugins": "the reader extensions as the plugins RelayBar mounts",
        "ReaderKit/Services/ReaderComposition.swift:ReaderComposition.tree": "the reader's tree places Comments' nodes",
        "ReaderKit/Services/ReaderComposition.swift:ReaderComposition.tree:\"comments\"": "the node id of Comments' feature",
        "ReaderKit/Services/ReaderComposition.swift:ReaderComposition.mediaNodes":
            "the reader's tree places More Image Formats', Notebook Preview's, Table Preview's and Prompt Search's nodes",
        "ReaderKit/Services/ReaderComposition.swift:ReaderComposition.mediaNodes:\"prompt-search\"": "the node id of Prompt Search's feature",
        // Settings > Previews lists one Images row whose extensions include those More Image Formats adds.
        "ReaderKit/Services/ReaderComposition.swift:ReaderComposition.descriptors": "the Images row's extensions, More Image Formats' included",
        // The remote helper and the broker read the kinds of the reader plugins RelayBar mounts, made once here.
        "RelayBar/RelayBarComposition.swift:RelayBarComposition.readerKinds":
            "the remote helper lists, and the broker acts on, the kinds of the mounted reader plugins",
        // The kernel's input: the saved choices carry each plugin's former ids.
        "RelayBar/RelayPreferences.swift:RelayBarPreferences.init": "a file saved under a plugin's former id still loads",
        // Words that are also a title, used for something else.
        "ReaderViews/Views/CommentsViews.swift:CommentsButton.body:\"Comments\"": "the comments button's help, the panel's name",
        "ReaderViews/Views/CommentsViews.swift:CommentsList.body:\"Comments\"": "the comments panel's heading",
    ]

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
        let names = try PluginNameScan.names(of: RelayPlugins.all, in: [Self.sources, Self.shared])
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
    }
}
