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

    /// A plugin's own file is one directly in a known plugin folder, by its full path; a file whose name says plugins,
    /// or a file in another folder named `Plugins`, is not one.
    func testAPluginFileIsOneInAKnownPluginFolder() {
        XCTAssertTrue(PluginNameScan.isPluginFile("ReaderKit/Plugins/CommentsPlugin.swift"))
        XCTAssertTrue(PluginNameScan.isPluginFile("MobileCore/Plugins/DataSaverPlugin.swift"))
        XCTAssertFalse(PluginNameScan.isPluginFile("Plugins/Paper.swift"))
        XCTAssertFalse(PluginNameScan.isPluginFile("ReaderKit/Services/ReaderPlugins.swift"))
        XCTAssertFalse(PluginNameScan.isPluginFile("RelayBar/RelayPlugins.swift"))
        XCTAssertFalse(PluginNameScan.isPluginFile("Plugins"))
    }

    /// The two ways round the construction rule the fifth review found: a folder named `Plugins` somewhere else, and a
    /// plugin made to fail with `failing`. Both are found.
    func testAPluginsFolderElsewhereAndAFailingPluginAreFound() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let hidden = folder.appendingPathComponent("ReaderKit/Views/Plugins")
        try FileManager.default.createDirectory(at: hidden, withIntermediateDirectories: true)
        try "let p = Plugin(builtIn: \"x\")\n".write(to: hidden.appendingPathComponent("Fake.swift"), atomically: true, encoding: .utf8)
        XCTAssertEqual(try PluginNameScan.constructionsOutsidePluginFiles(in: folder).map(\.place),
                       ["ReaderKit/Views/Plugins/Fake.swift:p"])

        let failing = """
        enum Tree {
          static let one = Plugin.comments.failing(node: "comments")
          static let all = plugins.failing(ReaderPlugins.comments, node: "comments", reason: "x")
        }
        """
        XCTAssertEqual(try PluginNameScan.constructions(swift: failing, file: "Tree.swift").map(\.place),
                       ["Tree.swift:Tree.one", "Tree.swift:Tree.all"])
    }

    /// An app's scan reads every plugin of its list, built in or switchable: its id, its kinds' and Settings rows'
    /// ids and its node ids, so a tree builder that names a built-in plugin's node or kind is found.
    @MainActor
    func testEveryPluginOfAListIsNamedByItsIdItsKindsAndItsNodes() throws {
        let kind = FileKindDefinition(id: "sample-kind", extensions: ["smp"], viewer: .page, title: "Sample",
                                      typeName: { _ in "Sample" }, words: { $0 }, symbol: "doc", listGlyph: "doc", group: .other)
        let builtIn = Plugin(builtIn: "sample-built-in",
                             parts: [ReaderExtension(id: "sample-built-in", settings: [PreviewSetting(
                                id: "sample-row", title: "Sample", maximumBytes: 1, order: 0)], kinds: [kind])],
                             nodes: [.at(PluginSites.AppRoot.self) { _ in FeatureNode("preview.sample") { ScanSampleFeature() } }])
        let tree = """
        enum Tree {
          static func build() -> [String] { ["preview.sample", "sample-kind", "sample-built-in", "sample-row"] }
        }
        """
        let names = try PluginNameScan.names(of: [builtIn], sites: [.site(PluginSites.AppRoot.self)], sources: [tree])
        let hits = try PluginNameScan.hits(swift: tree, file: "Tree.swift", names: names).map(\.place)
        XCTAssertEqual(Set(hits), ["Tree.swift:Tree.build:\"preview.sample\"", "Tree.swift:Tree.build:\"sample-kind\"",
                                   "Tree.swift:Tree.build:\"sample-built-in\"", "Tree.swift:Tree.build:\"sample-row\""])

        // A site the scan is not given would hide that plugin's nodes there: the scan refuses to run.
        let hosted = Plugin(builtIn: "sample-hosted",
                            nodes: [.at(PluginSites.EachHost.self) { _ in FeatureNode("sample.host") { ScanSampleFeature() } }])
        XCTAssertThrowsError(try PluginNameScan.names(of: [hosted], sites: [.site(PluginSites.AppRoot.self)], sources: []))
    }

    /// A listed hit is allowed, a hit not listed is reported, and an entry that matches no hit is reported as unused:
    /// the `later` lists can only shrink.
    func testALaterListFailsOnANewHitAndOnAStaleEntry() throws {
        let names = try PluginNameScan.names(of: [ScanSample.descriptor], sources: [])
        let text = """
        enum Screen {
          static func a() -> String { "scan-sample" }
          static func b() -> String { "scan-sample" }
        }
        """
        let hits = try PluginNameScan.hits(swift: text, file: "Screen.swift", names: names)
        let later = ["Screen.swift:Screen.a:\"scan-sample\"": "a stage", "Screen.swift:Screen.gone:\"scan-sample\"": "a stage"]
        XCTAssertEqual(PluginNameScan.unexplained(hits, allowed: later).count, 1, "the hit in b is not listed")
        XCTAssertEqual(PluginNameScan.unused(later, hits: hits), ["Screen.swift:Screen.gone:\"scan-sample\""])
    }
}

private struct ScanSampleFeature: Feature { func run(_ context: FeatureContext) async throws {} }

private enum ScanSample {
    static let descriptor = PluginDescriptor(id: "scan-sample", title: "Scan Sample", summary: "", symbol: "leaf",
                                             isOnByDefault: true, group: PluginHeading(title: "Test", position: 100), position: 1)
}
