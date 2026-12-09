import CompositionFixtures
import Foundation
import XCTest

/// Outside a plugin's own declarations, the place RelayBar lists the plugins it mounts, the kernel and the Plugins
/// window's composer, no Mac code names a plugin: screens and features ask what a place declares.
final class PluginNameScanTests: XCTestCase {
    static let repository = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    static let sources = repository.appendingPathComponent("Apps/RelayBar/Sources")
    static let shared = repository.appendingPathComponent("Packages/AppComposition/Sources")

    /// Where RelayBar's sources name a plugin on purpose, each declaration with its reason.
    static let allowed: [String: String] = [
        // Each plugin's own declarations and files.
        "ReaderKit/Services/ReaderPlugins.swift:notebook": "Notebook Preview's descriptor in the reader",
        "ReaderKit/Services/ReaderPlugins.swift:table": "Table Preview's descriptor in the reader",
        "ReaderKit/Services/ReaderPlugins.swift:moreImages": "More Image Formats' descriptor in the reader",
        "ReaderKit/Services/ReaderPlugins.swift:promptSearch": "Prompt Search's descriptor in the reader",
        "ReaderKit/Services/ReaderPlugins.swift:comments:\"comments\"": "Comments' id",
        "RelayBar/RelayPlugins.swift:services": "Website Labels' descriptor in RelayBar",
        "RelayBar/RelayPlugins.swift:recovery:\"recovery\"": "Recovery's id",
        "RelayBar/RelayPlugins.swift:paperAppearance": "Paper Appearance's descriptor in RelayBar",
        "RelayBar/RelayPlugins.swift:promptSearch": "Prompt Search's descriptor in RelayBar",
        "RelayBar/RelayPlugins.swift:comments": "Comments' descriptor in RelayBar",
        "RelayBar/RelayPlugins.swift:notebook": "Notebook Preview's descriptor in RelayBar",
        "RelayBar/RelayPlugins.swift:table": "Table Preview's descriptor in RelayBar",
        "RelayBar/RelayPlugins.swift:moreImages": "More Image Formats' descriptor in RelayBar",
        "ReaderKit/Comments/CommentsFeature.swift:run:\"comments\"": "Comments' own feature names its store",
        "ReaderKit/Comments/RemoteComments.swift:run:\"comments\"": "Comments' own feature names its store on a host",
        "ReaderKit/Services/ReaderPromptSearch.swift:source:\"prompt-search\"": "Prompt Search's own search source",
        "ReaderKit/Models/BuiltInKinds.swift:moreImages": "More Image Formats' kind addition, listed with the reader extensions",
        // The place RelayBar lists the plugins it mounts: its plugins, the reader's extensions and the trees.
        "RelayBar/RelayBarComposition.swift:plugins": "the plugins RelayBar mounts",
        "RelayBar/RelayBarComposition.swift:tree": "RelayBar's tree places each of its plugins' nodes",
        "RelayBar/RelayBarComposition.swift:tree:\"recovery\"": "the node id of Recovery's feature, in the tree",
        "RelayBar/RelayBarComposition.swift:tree:\"service-labels\"": "the node id of Website Labels' feature, in the tree",
        "ReaderKit/Models/BuiltInKinds.swift:extensions": "the reader extensions RelayBar mounts, each with its plugin",
        "ReaderKit/Models/BuiltInKinds.swift:extensions:\"more-images\"": "More Image Formats' reader extension id",
        "ReaderKit/Services/ReaderComposition.swift:tree": "the reader's tree places Comments' nodes",
        "ReaderKit/Services/ReaderComposition.swift:tree:\"comments\"": "the node id of Comments' feature, in the tree",
        "ReaderKit/Services/ReaderComposition.swift:mediaNodes": "the reader's tree places More Image Formats' and Prompt Search's nodes",
        "ReaderKit/Services/ReaderComposition.swift:nodes": "the reader's tree says what More Image Formats declares",
        "ReaderKit/Services/ReaderComposition.swift:structured": "the reader's tree places Notebook Preview's and Table Preview's nodes",
        "ReaderKit/Services/ReaderComposition.swift:structured:\"prompt-search\"": "the node id of Prompt Search's feature, in the tree",
        // The kernel's input: the saved choices carry each plugin's former ids.
        "RelayBar/RelayPreferences.swift:init": "a file saved under a plugin's former id still loads",
    ]

    /// Reads that name a plugin and can only go at a later step, with the reason and the step. Must stay short.
    static let later: [String: String] = [:]

    func testOutsideItsOwnDeclarationsTheListAndThePluginsWindowNoMacCodeNamesAPlugin() throws {
        let names = try PluginNameScan.names(in: [Self.sources, Self.shared])
        XCTAssertGreaterThan(names.ids.count, 8)
        let hits = try PluginNameScan.hits(in: Self.sources, names: names)
        let all = Self.allowed.merging(Self.later) { a, _ in a }
        let unexplained = PluginNameScan.unexplained(hits, allowed: all)
        XCTAssertEqual(unexplained, [], "A plugin named outside its own declarations:\n" + unexplained.joined(separator: "\n"))
        XCTAssertEqual(PluginNameScan.unused(all, hits: hits), [], "allowed but no longer named")
    }
}
