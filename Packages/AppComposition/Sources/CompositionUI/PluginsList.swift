import Composition
import HouseStyle
import SwiftUI

public extension EnvironmentValues {
    /// Saved hosts include profiles whose runtime realm is currently offline.
    @Entry var pluginHostRealms: [String]? = nil
    /// Collects what the Plugins screen draws, read at the last step before drawing; set by a test only.
    @Entry var pluginsDrawing: PluginsDrawing? = nil
}

/// What the Plugins screen drew: the groups and rows of its list, each recorded as the list draws that row, and, for
/// each plugin page or inspector, the offers it listed. A test sets one in the environment and compares it with what
/// the runtime reports.
@MainActor
public final class PluginsDrawing {
    private var drawn: [Int: (title: String, rows: [Int: PluginRow])] = [:]
    /// The offers listed under Offers, by the ids of the features they were listed for.
    public private(set) var offers: [[String]: [PluginReport.Offer]] = [:]

    public init() {}

    /// The groups as drawn, in the order the list drew them, each with the rows it drew.
    public var groups: [PluginRowGroup] {
        drawn.keys.sorted().compactMap { index in
            drawn[index].map { group in
                PluginRowGroup(title: group.title, rows: group.rows.keys.sorted().compactMap { group.rows[$0] })
            }
        }
    }

    func begin() { drawn = [:] }
    func record(_ row: PluginRow, at index: Int, inGroup group: Int, titled title: String) {
        drawn[group, default: (title, [:])].rows[index] = row
    }
    func record(offers: [PluginReport.Offer], of nodes: [String]) { self.offers[nodes] = offers }
}

/// The plugins under their groups, one row each: the plugin's tile, title, summary, the hosts whose choice differs, its
/// status with its mark, what is still in effect while it fails, Retry, and its switch. The rows are its only source:
/// each is a `PluginRow` the composer read from the runtime's placements and the plugin's report, and everything a row
/// shows is drawn from that row.
struct PluginsList: View {
    @ObservedObject var composer: PluginComposer
    /// The list as drawn (`PluginComposer.rows(hostRealms:realmTitle:)`).
    let groups: [PluginRowGroup]
    let style: PluginsStyle
    let realmTitle: (String) -> String
    /// Beside a map: the row shows the plugin there, or opens its page when it has nothing there. Nil in the stack,
    /// where the row opens the plugin's page.
    var show: ((PluginDescriptor) -> Void)?
    /// Beside a map: whether the plugin has a feature on the map as shown, so "Show on Map" can show it.
    var isShown: ((PluginDescriptor) -> Bool)?
    @Environment(\.pluginsDrawing) private var drawing
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let _ = drawing?.begin()
        if style.isWindow {
            // The Mac window: the heading stays put above the list, and a storage error below it, in sight wherever
            // the list is scrolled.
            VStack(alignment: .leading, spacing: 0) {
                header.padding(16)
                ScrollView(.vertical) {
                    rows.padding(.horizontal, 8).padding(.bottom, 8)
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
                    rows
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

    private var rows: some View {
        VStack(alignment: .leading, spacing: style.groupSpacing) {
            ForEach(Array(groups.enumerated()), id: \.element.id) { groupIndex, group in
                VStack(alignment: .leading, spacing: style.isWindow ? 2 : 5) {
                    PluginSectionTitle(title: group.title, inset: style.isWindow ? 8 : 14)
                    VStack(spacing: 0) {
                        ForEach(Array(group.rows.enumerated()), id: \.element.id) { index, row in
                            // Recorded as it is drawn: what a test reads is what the list iterates.
                            let _ = drawing?.record(row, at: index, inGroup: groupIndex, titled: group.title)
                            if style.cards, index > 0 {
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
                    .accessibilityActions { showOnMap(plugin) }
                    PluginSwitch(composer: composer, plugin: plugin, title: row.plugin.title, native: false)
                }
            }
            // Retry sits under the row, outside the button the row is, while its feature failed.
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

    /// "Show on Map", offered only beside a map and only while the plugin has a feature on it as shown: it selects that
    /// feature and never opens anything else.
    @ViewBuilder private func showOnMap(_ plugin: PluginDescriptor) -> some View {
        if let show, isShown?(plugin) == true {
            Button("Show on Map") { show(plugin) }
        }
    }

    /// The Mac window's row, as at `8e6d4d5`: the switch on the title's line; the icon, title and summary select the
    /// plugin on the map (or open its page when it has nothing there), the status lines beneath do not, so their
    /// text can be selected. VoiceOver reads the row as one element with the combined label, and the switch, named by
    /// the title, beside it.
    private func windowRow(_ row: PluginRow, show: @escaping (PluginDescriptor) -> Void) -> some View {
        let plugin = row.plugin
        let inline = row.exceptions == nil && row.status?.kind == .running
        return HStack(alignment: .top, spacing: 10) {
            PluginTile(symbol: plugin.symbol, size: style.tileSize, accent: true)
                .contentShape(Rectangle())
                .onTapGesture { show(plugin) }
            VStack(alignment: .leading, spacing: 2) {
                // The title beside the switch, laid out as at `8e6d4d5`, so a long title shrinks as it did then; the
                // line keeps the title's own height, so the switch does not make the row taller.
                HStack(spacing: 8) {
                    Text(plugin.title)
                        .font(style.titleFont)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .contentShape(Rectangle())
                        .onTapGesture { show(plugin) }
                    Spacer(minLength: 0)
                    PluginSwitch(composer: composer, plugin: plugin, title: plugin.title, native: true)
                }
                .frame(height: 16)
                // A plain Running follows the summary on its line, so every row fits the window; any other state, or a
                // host's own choice, keeps its own lines. The summary is cut at four lines, as at `8e6d4d5`; with
                // Running after it, one line more, so a four-line summary is never cut to make room for the status.
                Group {
                    if inline, let status = row.status {
                        let summary = Text(plugin.summary).foregroundStyle(HouseColor.muted)
                        let dot = Text(Image(systemName: "circle.fill")).font(.system(size: 7))
                            .foregroundStyle(HouseColor.running).baselineOffset(1)
                        let state = Text(verbatim: "\u{00A0}" + status.text).font(style.statusFont)
                            .foregroundStyle(HouseColor.muted)
                        Text("\(summary)  \(dot)\(state)")
                    } else {
                        Text(plugin.summary).foregroundStyle(HouseColor.muted)
                    }
                }
                .font(.system(size: 11))
                .lineLimit(inline ? 5 : 4)
                .fixedSize(horizontal: false, vertical: true)
                .contentShape(Rectangle())
                .onTapGesture { show(plugin) }
                if !inline {
                    states(row).padding(.top, 2)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityRepresentation {
            // One element with the combined label that shows the plugin, and the switch beside it.
            Button(row.accessibilityLabel) { show(plugin) }
                .accessibilityActions { showOnMap(plugin) }
            Toggle(plugin.title, isOn: Binding(get: { composer.isEnabled(plugin) },
                                               set: { composer.setEnabled(plugin, $0) }))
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

/// A row state's mark: each state's own mark from the legend, Refused included, and a short bar for Off.
struct PluginStatusMark: View {
    let kind: PluginRowStatus.Kind

    var body: some View {
        switch kind {
        case .running: StatusMark(kind: .running)
        case .waiting: StatusMark(kind: .waiting)
        case .changing: StatusMark(kind: .changing)
        case .failed: StatusMark(kind: .failed)
        case .refused: StatusMark(kind: .refused)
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
    var title: String?
    var native = false

    var body: some View {
        let on = composer.isEnabled(plugin)
        let binding = Binding(get: { composer.isEnabled(plugin) }, set: { composer.setEnabled(plugin, $0) })
        if native {
            Toggle(title ?? plugin.title, isOn: binding)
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
