import Composition
import CompositionFixtures
import Foundation
import HouseStyle
import PreviewSupport
import ReaderCore
import XCTest

/// Outside a shared plugin's own file, no shared code names one, and none constructs a plugin. Each app's scan reads
/// the shared sources again with the names of its own plugin list.
final class SharedPluginNameScanTests: XCTestCase {
    static let repository = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    static let shared = repository.appendingPathComponent("Packages/AppComposition/Sources")
    static let apps = ["Apps/RelayBar/Sources", "Apps/RelayBarMobile/Sources"].map { repository.appendingPathComponent($0) }

    func testOutsideItsOwnFileNoSharedCodeNamesAPlugin() throws {
        let names = try PluginNameScan.names(of: [PreviewPlugins.notebook, PreviewPlugins.table, PreviewPlugins.moreImages,
                                                  PreviewPlugins.promptSearch, PreviewPlugins.websiteLabels,
                                                  PaperAppearance.plugin], in: [Self.shared] + Self.apps)
        let hits = try PluginNameScan.hits(in: Self.shared, names: names)
        let unexplained = PluginNameScan.unexplained(hits, allowed: PluginNameScan.sharedAllowed)
        XCTAssertEqual(unexplained, [], "A plugin named outside its own file:\n" + unexplained.joined(separator: "\n"))
        XCTAssertEqual(PluginNameScan.unused(PluginNameScan.sharedAllowed, hits: hits), [], "allowed but no longer named")
    }

    /// A plugin is constructed only in its own file: no shared code outside a `Plugins` folder builds one, except the
    /// plugin types' own definitions.
    func testNoSharedCodeOutsideAPluginsFileConstructsAPlugin() throws {
        let found = try PluginNameScan.constructionsOutsidePluginFiles(in: Self.shared, exempt: PluginNameScan.pluginTypeFiles)
        XCTAssertEqual(found.map(\.description), [])
    }

    private func constructions(_ text: String) throws -> [Int] {
        try PluginNameScan.constructions(swift: text, file: "Sample.swift").map(\.line)
    }

    /// The construction scan finds a plugin built in every spelling a builder could reach for, so an empty result means
    /// none, not a pattern that matches nothing.
    func testTheConstructionScanFindsEachSpelling() throws {
        let sample = """
        let a = Plugin(describedBy: d)
        let b = Plugin.init(builtIn: "x")
        let c: Plugin = .init(describedBy: d, nodes: [])
        typealias P = Plugin
        let e = P(builtIn: "x")
        typealias D = Composition.PluginDescriptor
        let f = D.init(id: "x", title: "X", summary: "", symbol: "", isOnByDefault: true, group: g, position: 1)
        let g = PluginDescriptor(id: "x", title: "X", summary: "", symbol: "", isOnByDefault: true, group: g, position: 1)
        extension Plugin { static let h = Self(builtIn: "x") }
        let i = SharedPlugins.paper.adding(nodes: [])
        let j = Composition . Plugin ( builtIn: "x" )
        let k: PluginDescriptor = .init(id: "x", title: "X", summary: "", symbol: "",
                                        isOnByDefault: false, group: g, position: 1)
        let l = [Plugin](arrayLiteral: .init(builtIn: "x"))
        """
        XCTAssertEqual(Set(try constructions(sample)), Set(1...14).subtracting([12]), "line 12 is found by its label on line 13")
    }

    /// What is not a construction: a plugin's type named in a signature or a list, a read of its fields, a type whose
    /// name ends in `Plugin`, and words inside comments and strings.
    func testTheConstructionScanPassesWhatIsNotAConstruction() throws {
        let sample = """
        func place(_ plugin: Plugin, _ descriptor: PluginDescriptor) -> [Plugin] { [] }
        let on = descriptor.isOnByDefault
        let node = StructuredPreviewPlugin(id: "x", extensions: [])
        // Plugin(builtIn: "x") in a comment
        let text = "Plugin(describedBy: d)"
        let list: [Plugin] = []
        """
        XCTAssertEqual(try constructions(sample), [])
    }

    /// A plugin value named with a leading dot, its type inferred, is found where a tree or a list uses it; a member of
    /// the same name on another type, and an argument label of that word, are not.
    func testAPluginNamedWithALeadingDotIsFound() throws {
        let sample = PluginDescriptor(id: "sample-saver", title: "Sample Saver", summary: "", symbol: "",
                                      isOnByDefault: true, group: PluginHeading(title: "Test", position: 100), position: 10)
        let plugin = """
        extension Plugin {
            static let saver = Plugin(describedBy: PluginDescriptor(id: "sample-saver", title: "Sample Saver",
                                      summary: "", symbol: "", isOnByDefault: true, group: g, position: 1))
        }
        """
        let tree = """
        enum Tree {
            static func tree() -> [FeatureNode] { [.saver].place(.site(Root.self), enabled: { _ in true }) }
            static func spaced() -> [FeatureNode] { [Plugin.images,
                .saver].place(.site(Root.self), enabled: { _ in true }) }
            static func other() -> Int { box.saver + call(saver: 1) }
        }
        """
        let names = try PluginNameScan.names(of: [sample], sources: [plugin, tree])
        XCTAssertTrue(names.members.contains("Plugin.saver"), "\(names.members)")
        let hits = try PluginNameScan.hits(swift: tree, file: "Tree.swift", names: names).map(\.place)
        XCTAssertEqual(hits, ["Tree.swift:Tree.tree:.saver", "Tree.swift:Tree.spaced:.saver"])

        // A list typed as plugins holds what it lists, so each use of it is found; an untyped value of the same word
        // is another type's member and is not a plugin's constant.
        let list = """
        enum App {
            static let plugins: [Plugin] = [.saver]
            static let capabilities = [.find, .saver]
        }
        enum Use { static func load() { _ = App.plugins.count; _ = App.capabilities } }
        """
        let listed = try PluginNameScan.names(of: [sample], sources: [plugin, list])
        XCTAssertTrue(listed.members.contains("App.plugins"))
        XCTAssertFalse(listed.members.contains("App.capabilities"))
        XCTAssertEqual(try PluginNameScan.hits(swift: list, file: "List.swift", names: listed).map(\.place),
                       ["List.swift:App.plugins:.saver", "List.swift:App.capabilities:.saver", "List.swift:Use.load"])

        // A word another type declares too (`Route.saver`) is not looked for with a leading dot, since `.saver` may be
        // that type's; a list typed as plugins still holds plugins, so its uses are still found.
        let route = "enum Route { case direct, saver }\nenum Browser { static func go(_ r: Route) -> Bool { r == .saver } }"
        let both = try PluginNameScan.names(of: [sample], sources: [plugin, list, route])
        XCTAssertTrue(both.ambiguous.contains("saver"))
        XCTAssertTrue(both.members.contains("App.plugins"))
        XCTAssertEqual(try PluginNameScan.hits(swift: route, file: "Route.swift", names: both).map(\.place), [])
        XCTAssertEqual(try PluginNameScan.hits(swift: list, file: "List.swift", names: both).map(\.place), ["List.swift:Use.load"])
    }

    /// A plugin's own file is one in a folder named `Plugins`; a file whose name says plugins is not one.
    func testAPluginFileIsOneInAPluginsFolder() {
        XCTAssertTrue(PluginNameScan.isPluginFile("ReaderKit/Plugins/CommentsPlugin.swift"))
        XCTAssertTrue(PluginNameScan.isPluginFile("Plugins/Paper.swift"))
        XCTAssertFalse(PluginNameScan.isPluginFile("ReaderKit/Services/ReaderPlugins.swift"))
        XCTAssertFalse(PluginNameScan.isPluginFile("RelayBar/RelayPlugins.swift"))
        XCTAssertFalse(PluginNameScan.isPluginFile("Plugins"))
    }
}
