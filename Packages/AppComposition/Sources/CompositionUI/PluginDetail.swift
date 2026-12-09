import Composition
import HouseStyle
import SwiftUI

private struct PluginDetailSupplement: EnvironmentKey {
    static let defaultValue: @MainActor (PluginDescriptor) -> AnyView = { _ in AnyView(EmptyView()) }
}
public extension View {
    /// App-owned settings shown on a plugin's page, such as the destinations a host allows.
    func pluginDetailSupplement<Content: View>(@ViewBuilder _ content: @escaping @MainActor (PluginDescriptor) -> Content) -> some View {
        environment(\.pluginSupplement, { AnyView(content($0)) })
    }
}
private extension EnvironmentValues {
    var pluginSupplement: @MainActor (PluginDescriptor) -> AnyView {
        get { self[PluginDetailSupplement.self] }
        set { self[PluginDetailSupplement.self] = newValue }
    }
}

/// A plugin's page: its switch and summary, the state of each of its features app-wide and on each host with Retry
/// and the host's own choice, the app's settings for it, and what its features need, offer and unload with it.
public struct PluginDetail: View {
    @Environment(\.pluginHostRealms) private var hostRealms
    @Environment(\.pluginSupplement) private var supplement
    @ObservedObject private var composer: PluginComposer
    private let plugin: PluginDescriptor
    private let realmTitle: (String) -> String
    /// The system switch, as in the Mac window the page opens from.
    private var nativeSwitch = false
    @Environment(\.dynamicTypeSize) private var typeSize

    public init(composer: PluginComposer, plugin: PluginDescriptor, realmTitle: @escaping (String) -> String = { $0 }) {
        self.composer = composer
        self.plugin = plugin
        self.realmTitle = realmTitle
    }

    init(composer: PluginComposer, plugin: PluginDescriptor, realmTitle: @escaping (String) -> String, nativeSwitch: Bool) {
        self.init(composer: composer, plugin: plugin, realmTitle: realmTitle)
        self.nativeSwitch = nativeSwitch
    }

    public var body: some View {
        let members = composer.members(of: plugin)
        let realms = composer.hostRealms(of: plugin)
        let report = composer.report(of: plugin)
        let heading = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading))
            : AnyLayout(HStackLayout())
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                heading {
                    PluginTile(symbol: plugin.symbol, size: 48)
                    Text(plugin.title).font(.title2.bold()).accessibilityAddTraits(.isHeader)
                    if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                    PluginSwitch(composer: composer, plugin: plugin, native: nativeSwitch)
                }
                Text(plugin.summary)
                if let message = composer.errorMessage { Text(message).foregroundStyle(HouseColor.failure) }
                // Nothing placed anywhere and on (a reader plugin while the reader is closed): nothing to report, so
                // no status at all, as no state of the runtime applies.
                if !(members.isEmpty && realms.isEmpty && composer.isEnabled(plugin)) {
                DetailSection("Status") {
                    ForEach(members.filter { $0.container == nil }) { node in
                        FeatureStatus(node: node, state: composer.state(of: node), title: "App") { composer.retry(node.id) }
                    }
                    StillInEffect(report: report, realm: nil)
                    ForEach(realms) { realm in
                        let state = composer.effectiveState(for: plugin, in: realm.id)
                        VStack(alignment: .leading, spacing: 6) {
                            Text(realmTitle(realm.id)).font(.headline)
                            let local = members.filter { $0.container == realm.id }
                            ForEach(local) { node in
                                FeatureStatus(node: node, state: composer.state(of: node)) { composer.retry(node.id) }
                            }
                            if local.isEmpty {
                                // A host whose tree does not place the plugin, or the plugin off there; on with nothing
                                // of it there, nothing to report.
                                let placed = report.places.contains { $0.realm == realm.id }
                                if !placed && composer.isChosenPerHost(plugin) {
                                    Text("Not placed on this host").font(.footnote)
                                } else if !state.isEnabled {
                                    Text("Off").font(.footnote)
                                }
                            }
                            StillInEffect(report: report, realm: realm.id)
                            if composer.supportsHostChoices {
                                HostChoiceRow(composer: composer, plugin: plugin, realm: realm.id, title: realmTitle(realm.id))
                            }
                        }
                    }
                    if members.isEmpty && realms.isEmpty { Text("Off") }
                }
                }
                supplement(plugin)
                FeatureRelations(composer: composer, nodes: members, unloads: composer.alsoUnloads(with: plugin))
            }
            .padding(20).frame(maxWidth: .infinity, alignment: .leading)
        }
        .foregroundStyle(HouseColor.ink).background(HouseColor.paper)
    }
}

/// What the plugin still does in a place while one of its features there fails, "Still in effect: Saves data", and
/// what it declares there but does not do until the feature it needs runs again.
private struct StillInEffect: View {
    let report: PluginReport
    let realm: String?

    var body: some View {
        if let place = report.places.first(where: { $0.realm == realm }), !place.failing.isEmpty {
            if !place.inEffect.isEmpty {
                Text("Still in effect: " + place.inEffect.map(\.text).joined(separator: ", "))
                    .font(.footnote).foregroundStyle(HouseColor.muted).textSelection(.enabled)
            }
            if !place.notWorking.isEmpty {
                Text("Not working until fixed: " + place.notWorking.map(\.text).joined(separator: ", "))
                    .font(.footnote).foregroundStyle(HouseColor.muted).textSelection(.enabled)
            }
        }
    }
}

private struct HostChoiceRow: View {
    @ObservedObject var composer: PluginComposer
    let plugin: PluginDescriptor
    let realm: String
    let title: String
    @State private var saving = false

    var body: some View {
        let state = composer.effectiveState(for: plugin, in: realm)
        VStack(alignment: .leading) {
            Picker("Choice for " + title, selection: Binding(
                get: { composer.hostChoice(for: plugin, in: realm) },
                set: { choice in
                    saving = true
                    Task {
                        await composer.setHostChoice(choice, for: plugin, in: realm)
                        saving = false
                    }
                }
            )) {
                ForEach(PluginHostChoice.allCases, id: \.self) { choice in
                    Text(choice.rawValue.capitalized).tag(choice)
                }
            }
            .labelsHidden().pickerStyle(.menu).disabled(saving)
            Text("\(state.isEnabled ? "On" : "Off") · \(state.source.label)").font(.caption).foregroundStyle(HouseColor.muted)
        }
    }
}

struct DetailSection<Content: View>: View {
    let title: String
    let content: Content

    let card: Bool

    init(_ title: String, card: Bool = true, @ViewBuilder content: () -> Content) {
        self.title = title
        self.card = card
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            PluginSectionTitle(title: title, inset: card ? 14 : 0)
            VStack(alignment: .leading, spacing: 10) { content }
                .padding(card ? 14 : 0).frame(maxWidth: .infinity, alignment: .leading)
                .background { if card { PluginCard() } }
        }
    }
}
