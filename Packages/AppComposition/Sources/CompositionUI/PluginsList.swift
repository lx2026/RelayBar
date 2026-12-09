import Composition
import HouseStyle
import SwiftUI

public extension EnvironmentValues {
    /// Saved hosts include profiles whose runtime realm is currently offline.
    @Entry var pluginHostRealms: [String]? = nil
    /// Collects what the Plugins screen draws, read at the last step before drawing; set by a test only.
    @Entry var pluginsDrawing: PluginsDrawing? = nil
}

/// What the Plugins screen drew: the groups and rows of its list and, for each plugin page or inspector, the offers it
/// listed. A test sets one in the environment and compares it with what the runtime reports.
@MainActor
public final class PluginsDrawing {
    public private(set) var groups: [PluginRowGroup] = []
    /// The offers listed under Offers, by the ids of the features they were listed for.
    public private(set) var offers: [[String]: [PluginReport.Offer]] = [:]

    public init() {}

    func record(_ groups: [PluginRowGroup]) { self.groups = groups }
    func record(offers: [PluginReport.Offer], of nodes: [String]) { self.offers[nodes] = offers }
}

/// The plugins under their groups, one row each: the plugin's tile, title, summary, the hosts whose choice differs, its
/// status with its mark, what is still in effect while it fails, Retry, and its switch. Every row is a `PluginRow` the
/// composer reads from the runtime's placements and the plugin's report.
struct PluginsList: View {
    @ObservedObject var composer: PluginComposer
    let style: PluginsStyle
    let realmTitle: (String) -> String
    /// Beside a map: the row shows the plugin there, or opens its page when it has nothing there. Nil in the stack,
    /// where the row opens the plugin's page.
    var show: ((PluginDescriptor) -> Void)?
    @Environment(\.pluginHostRealms) private var hostRealms
    @Environment(\.pluginsDrawing) private var drawing
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let groups = composer.rows(hostRealms: hostRealms, realmTitle: realmTitle)
        let _ = drawing?.record(groups)
        if style.isWindow {
            // The Mac window: the heading stays put above the list, and a storage error below it, in sight wherever
            // the list is scrolled.
            VStack(alignment: .leading, spacing: 0) {
                header.padding(16)
                ScrollView(.vertical) {
                    rows(groups).padding(.horizontal, 8).padding(.bottom, 8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if let message = composer.errorMessage {
                    PluginStatusLine(status: .init(kind: .failed, text: message, retry: nil, stillInEffect: nil),
                                     font: style.statusFont)
                        .padding(16)
                }
            }
            .foregroundStyle(HouseColor.ink)
        } else {
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: style.listSpacing) {
                    header
                    if let message = composer.errorMessage {
                        Text(message).foregroundStyle(HouseColor.failure)
                    }
                    rows(groups)
                }
                .padding(style.listPadding)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .foregroundStyle(HouseColor.ink)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: style.isWindow ? 3 : 4) {
            Text("Plugins").font(style.headerFont).accessibilityAddTraits(.isHeader)
            if let sentence = style.headerSentence {
                Text(sentence)
                    .font(style.isWindow ? .system(size: 11) : .footnote)
                    .foregroundStyle(HouseColor.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func rows(_ groups: [PluginRowGroup]) -> some View {
        VStack(alignment: .leading, spacing: style.groupSpacing) {
            ForEach(groups) { group in
                VStack(alignment: .leading, spacing: style.isWindow ? 2 : 5) {
                    PluginSectionTitle(title: group.title, inset: style.isWindow ? 8 : 14)
                    VStack(spacing: style.isWindow ? 0 : 0) {
                        ForEach(group.rows) { row in
                            if style.cards, row.id != group.rows.first?.id {
                                HouseDivider().padding(.leading, 62)
                            }
                            self.row(row)
                        }
                    }
                    .background {
                        if style.cards { PluginCard() }
                    }
                }
            }
        }
    }

    private func row(_ row: PluginRow) -> some View {
        let plugin = row.plugin
        let selected = show != nil && composer.node(composer.selection).map { composer.owns(plugin, $0) } == true
        return VStack(alignment: .leading, spacing: 6) {
            if style.isWindow, let show {
                windowRow(row, show: show)
            } else {
                let layout = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                    : AnyLayout(HStackLayout(alignment: .center, spacing: 8))
                layout {
                    Group {
                        if let show {
                            Button { show(plugin) } label: { rowLabel(row) }
                        } else {
                            NavigationLink {
                                PluginDetail(composer: composer, plugin: plugin, realmTitle: realmTitle)
                            } label: { rowLabel(row) }
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(row.accessibilityLabel)
                    .accessibilityActions {
                        // A plugin that has no place in the tree has nothing on the map to show.
                        if let show, composer.isOnMap(plugin) {
                            Button("Show on Map") { show(plugin) }
                        }
                    }
                    PluginSwitch(composer: composer, plugin: plugin, native: false)
                }
            }
            // Retry sits under the row, outside the button the row is, while its feature failed or was refused.
            if let retry = row.status?.retry {
                Button("Retry") { composer.retry(retry) }
                    .controlSize(.small)
                    .padding(.leading, style.tileSize + 10 + 18)
                    .accessibilityLabel("Retry " + plugin.title)
            }
        }
        .padding(.horizontal, style.rowPadding)
        .padding(.vertical, style.rowVerticalPadding)
        .background {
            if selected { RoundedRectangle(cornerRadius: 8).fill(HouseColor.selected) }
        }
    }

    /// The Mac window's row: the switch on the title's line, the summary and status beneath. The icon, title, summary
    /// and status are one element that shows the plugin on the map; the switch sits beside them, never inside.
    private func windowRow(_ row: PluginRow, show: @escaping (PluginDescriptor) -> Void) -> some View {
        let plugin = row.plugin
        return HStack(alignment: .top, spacing: 10) {
            PluginTile(symbol: plugin.symbol, size: style.tileSize, accent: true)
            VStack(alignment: .leading, spacing: 2) {
                Text(plugin.title)
                    .font(style.titleFont)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .padding(.trailing, 48)
                // A plain Running follows the summary on its line, so every row fits the window as before the
                // groups and status lines; any other state, or a host's own choice, keeps its own lines.
                if row.exceptions == nil, let status = row.status, status.kind == .running {
                    let summary = Text(plugin.summary).foregroundStyle(HouseColor.muted)
                    let dot = Text(Image(systemName: "circle.fill")).font(.system(size: 7))
                        .foregroundStyle(HouseColor.running).baselineOffset(1)
                    let state = Text(verbatim: "\u{00A0}" + status.text).font(style.statusFont)
                        .foregroundStyle(HouseColor.muted)
                    Text("\(summary)  \(dot)\(state)")
                        .font(.system(size: 11))
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text(plugin.summary)
                        .font(.system(size: 11))
                        .foregroundStyle(HouseColor.muted)
                        .fixedSize(horizontal: false, vertical: true)
                    states(row).padding(.top, 2)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .onTapGesture { show(plugin) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(row.accessibilityLabel)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { show(plugin) }
        .accessibilityActions {
            if composer.isOnMap(plugin) { Button("Show on Map") { show(plugin) } }
        }
        .overlay(alignment: .topTrailing) {
            PluginSwitch(composer: composer, plugin: plugin, native: true)
        }
    }

    private func rowLabel(_ row: PluginRow) -> some View {
        let plugin = row.plugin
        return HStack(alignment: .center, spacing: 10) {
            PluginTile(symbol: plugin.symbol, size: style.tileSize, accent: false)
            VStack(alignment: .leading, spacing: 2) {
                Text(plugin.title).font(style.titleFont)
                if style.showsSummary {
                    Text(plugin.summary)
                        .font(.footnote)
                        .foregroundStyle(HouseColor.muted)
                        .lineLimit(typeSize > .large ? nil : 1)
                }
                states(row)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
    }

    /// The hosts whose choice differs, then the status: both when both apply.
    @ViewBuilder private func states(_ row: PluginRow) -> some View {
        if let exceptions = row.exceptions {
            Text(exceptions).font(style.statusFont).foregroundStyle(HouseColor.muted)
        }
        if let status = row.status {
            PluginStatusLine(status: status, font: style.statusFont)
        }
    }
}

/// A status with its mark on the first line of its words, and what is still in effect beneath while it fails. Failures
/// read in ink; every other state is muted.
struct PluginStatusLine: View {
    let status: PluginRowStatus
    let font: Font

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            PluginStatusMark(kind: status.kind)
                .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4 }
            VStack(alignment: .leading, spacing: 2) {
                Text(status.text)
                    .font(font)
                    .foregroundStyle(status.isTrouble ? HouseColor.ink : HouseColor.muted)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                ForEach([status.stillInEffect, status.notWorking].compactMap { $0 }, id: \.self) { line in
                    Text(line)
                        .font(font)
                        .foregroundStyle(HouseColor.muted)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

/// A row state's mark: the five states' own marks from the legend, the failed mark for a refused entry (its word says
/// which), and a short bar for Off.
struct PluginStatusMark: View {
    let kind: PluginRowStatus.Kind

    var body: some View {
        switch kind {
        case .running: StatusMark(kind: .running)
        case .waiting: StatusMark(kind: .waiting)
        case .changing: StatusMark(kind: .changing)
        case .failed, .refused: StatusMark(kind: .failed)
        case .stuck: StatusMark(kind: .stuck)
        case .off:
            Capsule().fill(HouseColor.muted).frame(width: 8, height: 1.5)
                .frame(width: 12, height: 12)
                .accessibilityHidden(true)
        }
    }
}

/// A plugin's switch: the system switch in the Mac window; on touch screens a 51 × 31 switch with a 44-point target.
/// VoiceOver reads it as a switch named with the plugin's title; the row it sits in reads the rest.
struct PluginSwitch: View {
    @ObservedObject var composer: PluginComposer
    let plugin: PluginDescriptor
    var native = false

    var body: some View {
        let on = composer.isEnabled(plugin)
        let binding = Binding(get: { composer.isEnabled(plugin) }, set: { composer.setEnabled(plugin, $0) })
        if native {
            Toggle(plugin.title, isOn: binding)
                .toggleStyle(.switch)
                .controlSize(.small)
                .labelsHidden()
        } else {
            Button { binding.wrappedValue.toggle() } label: {
                Capsule()
                    .fill(on ? HouseColor.button : HouseColor.faint.opacity(0.45))
                    .frame(width: 51, height: 31)
                    .overlay(alignment: on ? .trailing : .leading) {
                        Circle().fill(on ? HouseColor.buttonText : HouseColor.card)
                            .overlay(Circle().strokeBorder(HouseColor.line))
                            .frame(width: 27, height: 27).padding(2)
                    }
                    .frame(height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .animation(Motion.movement(Motion.state), value: on)
            .accessibilityRepresentation {
                Toggle(plugin.title, isOn: binding)
            }
        }
    }
}

struct PluginCard: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 16).fill(HouseColor.card)
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(HouseColor.line))
    }
}

/// A plugin's symbol on a rounded square: tinted with the accent colour in the Mac window, muted on touch screens.
struct PluginTile: View {
    let symbol: String
    let size: CGFloat
    var accent = false

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: accent ? size * 0.46 : size * 0.52))
            .foregroundStyle(accent ? Color.accentColor : HouseColor.muted)
            .frame(width: size, height: size)
            .background(accent ? AnyShapeStyle(Color.accentColor.opacity(0.15)) : AnyShapeStyle(HouseColor.fill),
                        in: RoundedRectangle(cornerRadius: size / 4))
            .accessibilityHidden(true)
    }
}

struct PluginSectionTitle: View {
    let title: String
    var inset: CGFloat = 14
    var body: some View {
        Text(title).font(.footnote.weight(.semibold)).foregroundStyle(HouseColor.muted)
            .padding(.leading, inset).accessibilityAddTraits(.isHeader)
    }
}
