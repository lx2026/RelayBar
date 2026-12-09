import Composition
import HouseStyle
import SwiftUI

/// How a Plugins screen shows a feature's details: the Mac window's fixed sizes and words, or the mobile screens' text
/// styles and words. The inspector, its state and its relations are one definition; only these values differ.
struct InspectorStyle {
    var spacing: CGFloat
    var idFont: Font
    var wordFont: Font
    var reasonFont: Font
    var font: Font
    /// The Mac lets its id and reason wrap to their full height in the narrow inspector column.
    var fullHeight: Bool
    /// Mobile reads a feature's state as one element.
    var combinesState: Bool
    /// The Mac's needs, offers and unloads: plain lists in its own words.
    var isWindow: Bool

    static let window = Self(spacing: 6, idFont: .system(size: 12, weight: .semibold, design: .monospaced),
                             wordFont: .system(size: 12), reasonFont: .system(size: 11), font: .system(size: 12),
                             fullHeight: true, combinesState: false, isWindow: true)
    static let touch = Self(spacing: 3, idFont: .footnote.monospaced().bold(), wordFont: .footnote,
                            reasonFont: .footnote, font: .footnote, fullHeight: false, combinesState: true, isWindow: false)
}

/// The selected feature: its state with Retry when it failed, then what it needs and offers and, for a plugin's
/// feature, what turning it off also unloads. `link` sits between them: mobile's way to the plugin's page.
struct FeatureInspector<Link: View>: View {
    @ObservedObject var composer: PluginComposer
    let node: FeatureGraph.Node
    let style: InspectorStyle
    var displayID: (String) -> String = { $0 }
    @ViewBuilder var link: Link

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            FeatureStatus(node: node, state: composer.state(of: node), displayID: displayID(node.id), idFirst: true,
                          style: style) {
                composer.retry(node.id)
            }
            link
            FeatureRelations(composer: composer, nodes: [node],
                             unloads: composer.plugin(owning: node) == nil ? nil : composer.alsoUnloads(withFeature: node.id),
                             inspector: true, style: style, displayID: displayID)
        }
    }
}

/// A feature's state: its id, mark and word, the reason in plain words, for a refusal the technical reason beneath in
/// the node names' monospaced style, and Retry while pressing it can change the outcome. Its text can be selected.
struct FeatureStatus: View {
    let node: FeatureGraph.Node
    /// Its state as the report words it (`PluginComposer.state(of:)`).
    let state: PluginReport.NodeState
    var title: String?
    var displayID: String?
    var idFirst = false
    var style = InspectorStyle.touch
    var retry: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: style.spacing) {
            stateView
            if state.canRetry, let retry {
                // A failure: Retry loads it again. A refusal has none: the runtime tries it again by itself once the
                // other entry goes, and pressing it while that entry stands would only be refused again.
                Button("Retry", action: retry)
                    .controlSize(.small)
            }
        }
    }

    @ViewBuilder private var stateView: some View {
        let words = VStack(alignment: .leading, spacing: style.spacing) {
            if let title { Text(title).font(.headline) }
            if idFirst {
                fullHeight(Text(displayID ?? node.id).font(style.idFont).textSelection(.enabled))
            }
            HStack(spacing: 5) {
                StatusMark(kind: node.kind)
                Text(state.word)
                    .font(style.wordFont)
            }
            if let reason = state.reason {
                fullHeight(Text(reason).font(style.reasonFont).foregroundStyle(HouseColor.muted).textSelection(.enabled))
            }
            if let detail = state.detail {
                fullHeight(Text(detail).font(.caption.monospaced()).foregroundStyle(HouseColor.muted)
                    .textSelection(.enabled))
            }
            if !idFirst {
                Text(node.id).font(.caption.monospaced()).foregroundStyle(HouseColor.muted).textSelection(.enabled)
            }
        }
        .font(style.font)
        if style.combinesState {
            words.accessibilityElement(children: .combine)
        } else {
            words
        }
    }

    @ViewBuilder private func fullHeight(_ text: some View) -> some View {
        if style.fullHeight {
            text.fixedSize(horizontal: false, vertical: true)
        } else {
            text
        }
    }
}

/// What features need, with the feature that offers each, what they offer, with how many use it, and what else
/// would unload.
struct FeatureRelations: View {
    @ObservedObject var composer: PluginComposer
    let nodes: [FeatureGraph.Node]
    let unloads: [String]?
    var inspector = false
    var style = InspectorStyle.touch
    var displayID: (String) -> String = { $0 }
    @Environment(\.pluginsDrawing) private var drawing

    var body: some View {
        let needs = composer.needs(of: nodes)
        let offers = composer.offers(of: nodes)
        let _ = drawing?.record(offers: offers.map { PluginReport.Offer(provider: $0.provider, service: $0.service,
                                                                        readers: $0.consumers) },
                                of: nodes.map(\.id))
        if style.isWindow {
            WindowSection(title: "Needs", lines: needs.map { need in
                WindowLine(name: need.service, detail: need.provider.map { "from \($0)" } ?? "nothing offers this")
            })
            WindowSection(title: "Offers", lines: offers.map { offer in
                WindowLine(name: offer.service, detail: offer.consumers == 1 ? "1 consumer" : "\(offer.consumers) consumers")
            })
            if let unloads {
                VStack(alignment: .leading, spacing: 6) {
                    if unloads.isEmpty {
                        Text("Nothing else depends on this.")
                            .font(.system(size: 11))
                            .foregroundStyle(HouseColor.muted)
                    } else {
                        WindowSectionTitle(text: "Turning this off also unloads")
                        ForEach(unloads, id: \.self) { id in
                            Text(id)
                                .font(.system(size: 11, design: .monospaced))
                                .textSelection(.enabled)
                        }
                    }
                }
            }
        } else {
            DetailSection("Needs", card: !inspector) {
                if needs.isEmpty { Text("Nothing") }
                ForEach(needs) { need in
                    relation(need.service, detail: need.provider.map { "Offered by " + displayID($0) } ?? "No provider",
                             feature: need.consumer)
                }
            }
            DetailSection("Offers", card: !inspector) {
                if offers.isEmpty { Text("Nothing") }
                ForEach(offers, id: \.self) { offer in
                    relation(offer.service, detail: offer.consumers == 1 ? "1 consumer" : "\(offer.consumers) consumers",
                             feature: offer.provider)
                }
            }
            if let unloads {
                DetailSection(inspector ? "Also unloads" : "Turning it off", card: !inspector) {
                    if unloads.isEmpty { Text("Nothing else would unload.") }
                    ForEach(unloads, id: \.self) { Text(displayID($0)).font(.footnote.monospaced()).textSelection(.enabled) }
                }
            }
        }
    }

    private func relation(_ service: String, detail: String, feature: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { relationLabel(service, detail) }
                VStack(alignment: .leading, spacing: 2) { relationLabel(service, detail) }
            }
            if nodes.count > 1 { Text(feature).font(.caption.monospaced()).foregroundStyle(HouseColor.muted) }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func relationLabel(_ service: String, _ detail: String) -> some View {
        Text(service).font(.footnote.monospaced())
        Text(detail).font(.footnote).foregroundStyle(HouseColor.muted)
    }
}

private struct WindowLine: Hashable {
    let name: String
    let detail: String
}

private struct WindowSection: View {
    let title: String
    let lines: [WindowLine]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            WindowSectionTitle(text: title)
            if lines.isEmpty {
                Text("Nothing")
                    .font(.system(size: 11))
                    .foregroundStyle(HouseColor.muted)
            }
            ForEach(lines, id: \.self) { line in
                VStack(alignment: .leading, spacing: 1) {
                    Text(line.name)
                        .font(.system(size: 12))
                    Text(line.detail)
                        .font(.system(size: 11))
                        .foregroundStyle(HouseColor.muted)
                }
                .textSelection(.enabled)
            }
        }
    }
}

private struct WindowSectionTitle: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(HouseColor.muted)
    }
}
