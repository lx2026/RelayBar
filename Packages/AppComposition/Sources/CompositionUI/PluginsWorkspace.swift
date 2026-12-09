import Composition
import HouseStyle
import SwiftUI

/// How the one Plugins screen is laid out. Only the arrangement differs: every layout draws the same list, map,
/// inspector and plugin page from the same composer.
public enum PluginsLayout: Sendable {
    /// RelayBar's Plugins window: the list, the map with its legend, and the inspector, in three columns at the Mac's
    /// fixed sizes, with the system switch.
    case window
    /// The iPad: the same three columns at touch sizes, with the host filter over the map.
    case columns
    /// The iPhone: the list in the caller's navigation stack; a row opens the plugin's page.
    case stack
    /// Columns at 760 points wide or more, otherwise the stack, as the space the screen is given decides.
    case touch
}

/// The values one layout gives the shared views. Everything else is the same definition.
struct PluginsStyle {
    var isWindow = false
    var cards = false
    var showsSummary = true
    var headerFont: Font = .title2.bold()
    var headerSentence: String?
    var titleFont: Font = .body.weight(.semibold)
    var statusFont: Font = .caption
    var tileSize: CGFloat = 28
    /// Between the heading, the storage error and the groups on touch screens.
    var listSpacing: CGFloat = 8
    /// Between one group and the next.
    var groupSpacing: CGFloat = 8
    var listPadding: CGFloat = 12
    var rowPadding: CGFloat = 8
    var rowVerticalPadding: CGFloat = 2

    static let window = Self(isWindow: true, headerFont: .system(size: 13, weight: .semibold),
                             headerSentence: "Switch optional features on or off. The map shows what each one needs.",
                             titleFont: .system(size: 13, weight: .semibold), statusFont: .system(size: 11),
                             groupSpacing: 8, listPadding: 8, rowVerticalPadding: 5)
    static let columns = Self(showsSummary: false)
    static let stack = Self(cards: true, headerFont: .largeTitle.bold(),
                            headerSentence: "Built-in features you can switch off. Nothing is downloaded.",
                            tileSize: 36, listSpacing: 18, groupSpacing: 18, listPadding: 20, rowPadding: 14,
                            rowVerticalPadding: 6)
}

/// The Plugins screen of both apps: RelayBar's window, the iPhone's list and the iPad's three columns. It draws only
/// what the composer reads from the runtime (the placements, the stamped nodes, their phases, needs, offers and
/// contributions, and the reasons), so a plugin shows the same facts in both apps.
public struct PluginsWorkspace: View {
    @ObservedObject private var composer: PluginComposer
    private let layout: PluginsLayout
    private let realmTitle: (String) -> String
    @Environment(\.pluginHostRealms) private var hostRealms

    /// `realmTitle` names a realm by its full id, such as a host's name; by default its last path component.
    public init(composer: PluginComposer, layout: PluginsLayout,
                realmTitle: @escaping (String) -> String = { String($0.split(separator: "/").last ?? Substring($0)) }) {
        self.composer = composer
        self.layout = layout
        self.realmTitle = realmTitle
    }

    public var body: some View {
        switch layout {
        case .window:
            PluginColumns(composer: composer, style: .window, realmTitle: realmTitle)
        case .columns:
            PluginColumns(composer: composer, style: .columns, realmTitle: realmTitle)
        case .stack:
            stack
        case .touch:
            GeometryReader { geometry in
                if geometry.size.width >= 760 {
                    PluginColumns(composer: composer, style: .columns, realmTitle: realmTitle)
                } else {
                    stack
                }
            }
        }
    }

    private var stack: some View {
        PluginsList(composer: composer, groups: composer.rows(hostRealms: hostRealms, realmTitle: realmTitle),
                    style: .stack, realmTitle: realmTitle)
            .background(HouseColor.paper)
    }
}

/// The list, the map and the inspector side by side, with the selected feature shared with the composer.
private struct PluginColumns: View {
    @ObservedObject var composer: PluginComposer
    let style: PluginsStyle
    let realmTitle: (String) -> String
    @State private var host: String?
    @State private var detail: PluginDescriptor?
    @Environment(\.pluginHostRealms) private var hostRealms

    var body: some View {
        let graph = composer.graph.filtered(to: host)
        GeometryReader { geometry in
            HStack(spacing: 0) {
                PluginsList(composer: composer, groups: composer.rows(hostRealms: hostRealms, realmTitle: realmTitle),
                            style: style, realmTitle: realmTitle, show: { show($0, in: graph) },
                            isShown: { plugin in graph.nodes.contains { !$0.isContainer && composer.owns(plugin, $0) } })
                .frame(width: style.isWindow ? 248 : min(320, geometry.size.width * 0.27))
                .background(HouseColor.panel)
                HouseDivider()
                map(graph)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .background(HouseColor.paper)
                HouseDivider()
                inspector(graph)
                    .frame(width: style.isWindow ? 220 : min(270, geometry.size.width * 0.23))
                    .frame(maxHeight: .infinity)
                    .background(HouseColor.panel)
            }
        }
        .foregroundStyle(HouseColor.ink)
        .tint(style.isWindow ? nil : HouseColor.accent)
        .frame(minWidth: style.isWindow ? 900 : nil, minHeight: style.isWindow ? 540 : nil)
        .onReceive(composer.$graph) { next in
            if let host, !next.nodes.contains(where: { $0.id == host }) { self.host = nil }
        }
        .sheet(item: $detail) { plugin in
            PluginSheet(composer: composer, plugin: plugin, realmTitle: realmTitle, nativeSwitch: style.isWindow) {
                detail = nil
            }
        }
    }

    /// Show on Map: selects the plugin's first feature on the map as filtered; a plugin with none there opens its page.
    private func show(_ plugin: PluginDescriptor, in graph: FeatureGraph) {
        if let node = graph.nodes.first(where: { !$0.isContainer && composer.owns(plugin, $0) }) {
            composer.selection = node.id
        } else {
            detail = plugin
        }
    }

    // MARK: Map

    @ViewBuilder private func map(_ graph: FeatureGraph) -> some View {
        VStack(alignment: .leading, spacing: style.isWindow ? 0 : 12) {
            if !style.isWindow {
                Text("Feature map").font(.title2.bold())
            }
            // The host filter, where the app keeps a choice per host: "All hosts" and each host whose realm runs, "All
            // hosts" alone while none does.
            let realms = composer.graph.nodes.filter(\.isContainer)
            if composer.supportsHostChoices {
                ViewThatFits(in: .horizontal) {
                    Picker("Host", selection: hostBinding) { hostOptions(realms) }
                        .pickerStyle(.segmented).fixedSize()
                    Picker("Host", selection: hostBinding) { hostOptions(realms) }.pickerStyle(.menu)
                }
                .padding(style.isWindow ? 16 : 0)
            }
            PluginMap(composer: composer, graph: graph, style: style, realmTitle: realmTitle)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: style.isWindow ? 14 : 8) { legend }
                // Narrower: the five states on one line, the plugin's outline on the next.
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: style.isWindow ? 14 : 8) { states }
                    plugin
                }
                VStack(alignment: .leading) { legend }
            }
            .font(style.isWindow ? .system(size: 11) : .caption)
            .foregroundStyle(HouseColor.muted)
            .accessibilityElement(children: .combine)
            .padding(.horizontal, style.isWindow ? 16 : 0)
            .padding(.vertical, style.isWindow ? 12 : 0)
        }
        .padding(style.isWindow ? 0 : 12)
    }

    /// The five states, each with its mark, and the outline a plugin's feature has on the map.
    private var legend: some View {
        PhaseLegend(markSpacing: style.isWindow ? 5 : 4, font: style.isWindow ? .system(size: 11) : .caption) { plugin }
    }

    private var states: some View {
        PhaseLegend(markSpacing: style.isWindow ? 5 : 4, font: style.isWindow ? .system(size: 11) : .caption) {
            EmptyView()
        }
    }

    private var plugin: some View {
        Label("Plugin", systemImage: "rectangle")
            .font(style.isWindow ? .system(size: 11) : .caption)
            .foregroundStyle(style.isWindow ? Color.accentColor : HouseColor.accent)
    }

    private var hostBinding: Binding<String?> {
        Binding(get: { host }, set: { realm in
            host = realm
            if !composer.graph.filtered(to: realm).nodes.contains(where: { $0.id == composer.selection }) {
                composer.selection = nil
            }
        })
    }

    @ViewBuilder private func hostOptions(_ realms: [FeatureGraph.Node]) -> some View {
        Text("All hosts").tag(nil as String?)
        ForEach(realms) { realm in Text(realmTitle(realm.id)).tag(Optional(realm.id)) }
    }

    // MARK: Inspector

    @ViewBuilder private func inspector(_ graph: FeatureGraph) -> some View {
        if let node = graph.nodes.first(where: { $0.id == composer.selection }) {
            ScrollView(.vertical) {
                FeatureInspector(composer: composer, node: node, style: style.isWindow ? .window : .touch,
                                 displayID: displayID) {
                    if let plugin = composer.plugin(owning: node) {
                        DetailSection("Plugin", card: false) {
                            if style.isWindow {
                                // In the window it reads as a link: the accent colour and a chevron.
                                Button { detail = plugin } label: {
                                    HStack(spacing: 3) {
                                        Text(plugin.title)
                                        Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold))
                                    }
                                    .foregroundStyle(Color.accentColor)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .font(.system(size: 12))
                                .help("Open the plugin's page")
                            } else {
                                Button(plugin.title) { detail = plugin }.buttonStyle(.plain)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
            }
        } else {
            Text("Select a feature to see what it needs and offers.")
                .font(style.isWindow ? .system(size: 12) : nil)
                .foregroundStyle(HouseColor.muted)
                .multilineTextAlignment(style.isWindow ? .center : .leading)
                .padding(style.isWindow ? 24 : 16)
                .frame(maxWidth: .infinity, maxHeight: style.isWindow ? .infinity : nil,
                       alignment: style.isWindow ? .center : .topLeading)
                .frame(maxHeight: .infinity, alignment: .top)
        }
    }

    /// A feature's id with its host's realm id given as the host's name.
    private func displayID(_ id: String) -> String {
        let parts = id.split(separator: "/", maxSplits: 1).map(String.init)
        guard let realm = parts.first, composer.graph.nodes.contains(where: { $0.isContainer && $0.id == realm })
        else { return id }
        return ([realmTitle(realm)] + parts.dropFirst()).joined(separator: "/")
    }
}

/// The feature map: scrolls both ways, scrolls to the selection, and a tap beside the features clears it.
private struct PluginMap: View {
    @ObservedObject var composer: PluginComposer
    let graph: FeatureGraph
    let style: PluginsStyle
    let realmTitle: (String) -> String
    @Environment(\.pixelLength) private var pixelLength
    @ScaledMetric(relativeTo: .footnote) private var unit: CGFloat = 1

    var body: some View {
        GeometryReader { viewport in
            ScrollViewReader { reader in
                ScrollView([.horizontal, .vertical]) {
                    FeatureMapCanvas(composer: composer, graph: graph,
                                     style: style.isWindow ? .window(animation: Motion.movement(Motion.space))
                                                           : .touch(unit: unit, pixel: pixelLength),
                                     realmTitle: { realmTitle($0.id) })
                        .padding(style.isWindow ? 16 : 4)
                        // On touch the map keeps its own size, so it scrolls sideways only when it is wider than the
                        // pane; the clear tap then comes from the pane behind it.
                        .frame(minWidth: style.isWindow ? viewport.size.width : nil,
                               minHeight: style.isWindow ? viewport.size.height : nil, alignment: .topLeading)
                        .modifier(ClearsSelection(composer: composer, isOn: style.isWindow))
                }
                .onAppear { if let id = composer.selection { reader.scrollTo(id) } }
                .onReceive(composer.$selection) { if let id = $0 { reader.scrollTo(id) } }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// In the Mac window a click beside the features clears the selection, as it did before; touch screens keep it.
private struct ClearsSelection: ViewModifier {
    let composer: PluginComposer
    let isOn: Bool

    func body(content: Content) -> some View {
        if isOn {
            content.contentShape(Rectangle()).onTapGesture { composer.selection = nil }
        } else {
            content
        }
    }
}

/// A plugin's page in a sheet, from the inspector or a row whose plugin has nothing on the map: Done, which Escape also
/// presses, above the page. On the Mac it fits a window at its minimum height and grows to the page's height.
struct PluginSheet: View {
    @ObservedObject var composer: PluginComposer
    let plugin: PluginDescriptor
    let realmTitle: (String) -> String
    let nativeSwitch: Bool
    let done: () -> Void

    var body: some View {
        VStack(alignment: .trailing) {
            Button("Done", action: done)
                .keyboardShortcut(.cancelAction)
                .padding(.horizontal)
            PluginDetail(composer: composer, plugin: plugin, realmTitle: realmTitle, nativeSwitch: nativeSwitch)
        }
        .padding(.top)
        #if os(macOS)
        .frame(minWidth: 460, idealWidth: 460, minHeight: 420, idealHeight: 500)
        #endif
    }
}

extension FeatureGraph {
    /// Keep the app features and ancestor containers so cross-realm needs retain their providers.
    func filtered(to realm: String?) -> FeatureGraph {
        guard let realm, nodes.contains(where: { $0.isContainer && $0.id == realm }) else { return self }
        let visible = nodes.filter { node in
            guard let container = node.isContainer ? node.id : node.container else { return true }
            return container == realm || realm.hasPrefix(container + "/") || container.hasPrefix(realm + "/")
        }
        let ids = Set(visible.map(\.id))
        return FeatureGraph(nodes: visible, edges: edges.filter { ids.contains($0.consumer) }, placements: placements)
    }
}
