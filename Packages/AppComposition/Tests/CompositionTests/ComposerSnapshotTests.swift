import Composition
#if os(macOS)
import AppKit
import CompositionFixtures
import CompositionUI
import SwiftUI
import XCTest

/// Writes offscreen PNGs of the composer at 2x when `COMPOSITION_SNAPSHOT_DIR` is set; skipped otherwise.
@MainActor
final class ComposerSnapshotTests: XCTestCase {
    func testWritesComposerSnapshots() throws {
        guard let path = ProcessInfo.processInfo.environment["COMPOSITION_SNAPSHOT_DIR"], !path.isEmpty else {
            throw XCTSkip("Set COMPOSITION_SNAPSHOT_DIR to write composer snapshots.")
        }
        let directory = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        QuietWindow.prepareTestProcess()
        // Render as on a trackpad Mac: overlay scrollers, so no legacy scroller corner is drawn.
        var arguments = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
        arguments["AppleShowScrollBars"] = "WhenScrolling"
        UserDefaults.standard.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
        let cases: [(name: String, selection: String?)] = [("nothing-selected", nil), ("remote-selected", "remote/source")]
        let appearances: [(name: String, appearance: NSAppearance.Name)] = [("light", .aqua), ("dark", .darkAqua)]
        for shot in cases {
            for look in appearances {
                let data = try render(selection: shot.selection, appearance: look.appearance)
                try data.write(to: directory.appendingPathComponent("composer-\(shot.name)-\(look.name).png"))
            }
        }
    }

    func testWritesMobilePluginSnapshots() async throws {
        guard let path = ProcessInfo.processInfo.environment["COMPOSITION_SNAPSHOT_DIR"], !path.isEmpty else {
            throw XCTSkip("Set COMPOSITION_SNAPSHOT_DIR to write mobile plugin snapshots.")
        }
        let directory = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        QuietWindow.prepareTestProcess()
        let runtime = try await MobilePluginFixture.runtime()
            let composer = PluginComposer(runtime: runtime, placements: MobilePluginFixture.declared,
                                      globalChoice: { $0.id != "table" }, setEnabled: { _, _ in },
                                      hostChoice: { _, realm in realm == "studio" ? .on : .inherit },
                                      setHostChoice: { _, _, _ in })
        composer.selection = "studio/routes"
        let phone = CGSize(width: 390, height: 844)
        let views: [(String, CGSize, AnyView)] = [
            ("list", phone, AnyView(NavigationStack {
                PluginsWorkspace(composer: composer, layout: .stack)
            })),
            ("detail", phone, AnyView(PluginDetail(composer: composer, plugin: MobilePluginFixture.network))),
            ("workspace", CGSize(width: 1194, height: 834),
             AnyView(PluginsWorkspace(composer: composer, layout: .columns)))
        ]
        // A plugin whose feature failed: its page and the iPad inspector offer Retry, as the Mac window does.
        let failing = PluginComposer(graph: ComposerFixture.graph, enabled: ComposerFixture.enabled,
                                     dependents: ComposerFixture.dependents)
        failing.selection = "palette"
        let failed: [(String, CGSize, AnyView)] = [
            ("failed-detail", phone, AnyView(PluginDetail(composer: failing, plugin: ComposerFixture.plugins[1]))),
            ("failed-workspace", CGSize(width: 1194, height: 834),
             AnyView(PluginsWorkspace(composer: failing, layout: .columns)))
        ]
        for (name, size, view) in views + failed {
            for (look, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
                let png = try render(view, size: size, appearance: appearance)
                try png.write(to: directory.appendingPathComponent("plugins-\(name)-\(look).png"))
            }
        }
        await runtime.shutdown()
    }

    private func render(selection: String?, appearance: NSAppearance.Name) throws -> Data {
        let composer = PluginComposer(graph: ComposerFixture.graph, enabled: ComposerFixture.enabled,
                                      dependents: ComposerFixture.dependents)
        composer.selection = selection
        return try render(PluginsWorkspace(composer: composer, layout: .window)
                              .background(Color(nsColor: .windowBackgroundColor)),
                          size: CGSize(width: 1180, height: 640), appearance: appearance)
    }

    private func render(_ view: some View, size: CGSize, appearance: NSAppearance.Name) throws -> Data {
        let bounds = NSRect(origin: .zero, size: size)
        let host = NSHostingView(rootView: view)
        let window = QuietWindow(size: bounds.size)
        window.appearance = NSAppearance(named: appearance)
        window.contentView = host
        host.frame = bounds
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        host.layoutSubtreeIfNeeded()
        let bitmap = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2),
                                                    pixelsHigh: Int(size.height * 2),
                                                    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                                    colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        bitmap.size = bounds.size
        host.cacheDisplay(in: host.bounds, to: bitmap)
        return try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
    }
}

#endif

/// A static graph shaped like the reader's tree, shared by the layout tests and the snapshots.
/// The link runs without a session, so the whole remote realm waits; one plugin feature has failed.
enum ComposerFixture {
    static let plugins = [
        PluginDescriptor(id: "prompt-search", title: "Prompt search", summary: "Find images by the prompt saved beside them.",
                         symbol: "text.magnifyingglass", isOnByDefault: true, group: PluginHeading(title: "Search", position: 100), position: 10),
        PluginDescriptor(id: "palette", title: "Palettes", summary: "Group images by their main colors.",
                         symbol: "paintpalette", isOnByDefault: true, group: PluginHeading(title: "Library", position: 100), position: 10),
        PluginDescriptor(id: "places", title: "Places", summary: "Show images that carry a location on a map.",
                         symbol: "map", isOnByDefault: false, group: PluginHeading(title: "Library", position: 100), position: 10)
    ]
    static let enabled: Set<String> = ["prompt-search", "palette"]
    static let dependents: [String: [String]] = ["prompt-search": [], "remote/prompt-search": [], "palette": []]

    static let graph: FeatureGraph = {
        let isolated: Set<String> = ["MediaSource", "Thumbnails", "Metadata", "Previews", "PlaybackPreviews"]
        let media: [(name: String, needs: [String], offers: [String])] = [
            ("thumbnails", ["MediaSource"], ["Thumbnails"]),
            ("metadata", ["MediaSource"], ["Metadata"]),
            ("previews", ["MediaSource"], ["Previews", "PlaybackPreviews"]),
            ("preview.image", ["Previews", "Thumbnails", "MediaSource"], [])
        ]
        let root: [(name: String, needs: [String], offers: [String])] = [("access", [], ["LocalAccess", "MediaSource"])]
            + media
            + [("preview.markdown", ["Previews", "Documents", "LocalAccess", "MediaSource"], []),
               ("playback", ["LocalAccess", "Metadata"], ["Playback"]),
               ("documents", [], ["Documents"]),
               ("prompt-search", ["MediaSource", "Metadata"], []),
               ("palette", ["Thumbnails"], []),
               ("relay.link", [], ["RelaySession"])]
        let remote: [(name: String, needs: [String], offers: [String])] = [("source", ["RelaySession"], ["MediaSource"])]
            + media
            + [("prompt-search", ["MediaSource", "Metadata"], [])]

        // As the runtime stamps them: a plugin's nodes carry its id.
        func stamp(_ name: String) -> String? { ["prompt-search", "palette", "places"].contains(name) ? name : nil }
        var nodes: [FeatureGraph.Node] = []
        for spec in root {
            let phase: FeaturePhase = spec.name == "palette" ? .failed("Could not open the palette index.") : .active
            nodes.append(FeatureGraph.Node(id: spec.name, name: spec.name, parent: nil, container: nil, isContainer: false,
                                           phase: phase, generation: 1, needs: spec.needs, offers: spec.offers,
                                           plugin: stamp(spec.name)))
        }
        nodes.append(FeatureGraph.Node(id: "remote", name: "remote", parent: nil, container: nil, isContainer: true,
                                       phase: .active, generation: 1, needs: [], offers: []))
        for spec in remote {
            nodes.append(FeatureGraph.Node(id: "remote/\(spec.name)", name: spec.name, parent: "remote", container: "remote",
                                           isContainer: false, phase: .pending(""), generation: 0,
                                           needs: spec.needs, offers: spec.offers, plugin: stamp(spec.name)))
        }

        func provider(of service: String, for consumer: FeatureGraph.Node) -> String? {
            let realm = consumer.container != nil && isolated.contains(service) ? consumer.container : nil
            return nodes.first { $0.container == realm && $0.offers.contains(service) }?.id
        }
        var edges: [FeatureGraph.Edge] = []
        for node in nodes {
            for service in node.needs {
                let source = provider(of: service, for: node)
                let live = source.flatMap { id in nodes.first { $0.id == id } }?.phase == .active && service != "RelaySession"
                edges.append(FeatureGraph.Edge(service: service, provider: source, consumer: node.id, isSatisfied: live))
            }
        }
        // Each waiting feature names its first unmet need, as the runtime does.
        nodes = nodes.map { node in
            guard case .pending = node.phase, let unmet = edges.first(where: { $0.consumer == node.id && !$0.isSatisfied }) else {
                return node
            }
            return FeatureGraph.Node(id: node.id, name: node.name, parent: node.parent, container: node.container,
                                     isContainer: false, phase: .pending("Needs \(unmet.service) from \(unmet.provider ?? "-")"),
                                     generation: node.generation, needs: node.needs, offers: node.offers,
                                     plugin: node.plugin)
        }
        // Where the tree places each plugin: Prompt search here and in the remote realm, the other two here.
        let placements = plugins.map { PluginPlacement(plugin: $0, realm: nil, isEnabled: enabled.contains($0.id),
                                                       isActive: enabled.contains($0.id)) }
            + [PluginPlacement(plugin: plugins[0], realm: "remote", isEnabled: true, isActive: true)]
        return FeatureGraph(nodes: nodes, edges: edges, placements: placements)
    }()
}
