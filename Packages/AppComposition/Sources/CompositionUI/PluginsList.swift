import Composition
import HouseStyle
import SwiftUI

public extension EnvironmentValues {
    /// Saved hosts include profiles whose runtime realm is currently offline.
    @Entry var pluginHostRealms: [String]? = nil
}

/// The plugins under their groups, one row each: the plugin's tile, title, summary and status line, Retry while one of
/// its features has failed, and its switch. Every row comes from the composer, which reads the runtime's placements.
struct PluginsList: View {
    @ObservedObject var composer: PluginComposer
    let style: PluginsStyle
    let realmTitle: (String) -> String
    /// Beside a map: the row shows the plugin there, or opens its page when it has nothing there. Nil in the stack,
    /// where the row opens the plugin's page.
    var show: ((PluginDescriptor) -> Void)?
    @Environment(\.pluginHostRealms) private var hostRealms
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: style.listSpacing) {
                header
                if let message = composer.errorMessage {
                    PluginStatusLine(kind: .failed, message: message, font: style.statusFont)
                }
                ForEach(composer.groups) { group in
                    VStack(alignment: .leading, spacing: 5) {
                        PluginSectionTitle(title: group.title, inset: style.isWindow ? style.rowPadding : 14)
                        VStack(spacing: style.isWindow ? 4 : 0) {
                            ForEach(group.plugins) { plugin in
                                if style.cards, plugin.id != group.plugins.first?.id {
                                    HouseDivider().padding(.leading, 62)
                                }
                                row(plugin)
                            }
                        }
                        .background {
                            if style.cards { PluginCard() }
                        }
                    }
                }
            }
            .padding(style.listPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .foregroundStyle(HouseColor.ink)
    }

    @ViewBuilder private var header: some View {
        VStack(alignment: .leading, spacing: style.isWindow ? 3 : 4) {
            Text("Plugins").font(style.headerFont).accessibilityAddTraits(.isHeader)
            if let sentence = style.headerSentence {
                Text(sentence)
                    .font(style.isWindow ? .system(size: 11) : .footnote)
                    .foregroundStyle(HouseColor.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, style.isWindow ? 8 : 0)
        .padding(.top, style.isWindow ? 8 : 0)
    }

    private func row(_ plugin: PluginDescriptor) -> some View {
        let status = composer.statusText(plugin, hostRealms: hostRealms, realmTitle: realmTitle)
        let on = composer.isEnabled(plugin)
        let source = composer.effectiveState(for: plugin, in: nil).source.label
        let selected = show != nil && composer.node(composer.selection).map { composer.owns(plugin, $0) } == true
        let trouble = composer.trouble(of: plugin)
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout(alignment: style.isWindow ? .top : .center, spacing: 8))
        return VStack(alignment: .leading, spacing: 6) {
            if style.isWindow, let show {
                windowRow(plugin, status: trouble == nil ? status : nil, switchStatus: status, show: show)
            } else {
            layout {
                Group {
                    if let show {
                        Button { show(plugin) } label: { rowLabel(plugin, status: trouble == nil ? status : nil) }
                    } else {
                        NavigationLink {
                            PluginDetail(composer: composer, plugin: plugin, realmTitle: realmTitle)
                        } label: { rowLabel(plugin, status: trouble == nil ? status : nil) }
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel([plugin.title, on ? "On" : "Off", source, plugin.summary, status]
                    .compactMap { $0 }.joined(separator: ", "))
                .accessibilityActions {
                    // A plugin that has no place in the tree has nothing on the map to show.
                    if let show, composer.isOnMap(plugin) {
                        Button("Show on Map") { show(plugin) }
                    }
                }
                PluginSwitch(composer: composer, plugin: plugin, status: status, native: style.isWindow)
            }
            }
            // A feature in trouble: its mark, the status line with the reason, and Retry while it has failed.
            if let trouble, let status {
                PluginStatusLine(kind: trouble.phase.kind, message: status, font: style.statusFont,
                                 retry: trouble.phase.kind == .failed ? { composer.retry(trouble.id) } : nil)
                    .padding(.leading, style.tileSize + 10)
            }
        }
        .padding(.horizontal, style.rowPadding)
        .padding(.vertical, style.cards ? 6 : style.isWindow ? 8 : 2)
        .background {
            if selected { RoundedRectangle(cornerRadius: 8).fill(HouseColor.selected) }
        }
    }

    /// The Mac window's row: the switch on the title's line, the summary beneath both. The icon, title and summary show
    /// the plugin on the map; the switch sits beside them, never inside.
    private func windowRow(_ plugin: PluginDescriptor, status: String?, switchStatus: String?,
                           show: @escaping (PluginDescriptor) -> Void) -> some View {
        HStack(alignment: .top, spacing: 10) {
            PluginTile(symbol: plugin.symbol, size: style.tileSize, accent: true)
                .contentShape(Rectangle()).onTapGesture { show(plugin) }
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text(plugin.title)
                        .font(style.titleFont)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .contentShape(Rectangle()).onTapGesture { show(plugin) }
                    Spacer(minLength: 0)
                    PluginSwitch(composer: composer, plugin: plugin, status: switchStatus, native: true)
                }
                Group {
                    Text(plugin.summary)
                        .font(.system(size: 11))
                        .foregroundStyle(HouseColor.muted)
                        .lineLimit(4)
                        .fixedSize(horizontal: false, vertical: true)
                    if let status {
                        Text(status).font(style.statusFont).foregroundStyle(HouseColor.muted)
                    }
                }
                .contentShape(Rectangle()).onTapGesture { show(plugin) }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityActions {
            if composer.isOnMap(plugin) { Button("Show on Map") { show(plugin) } }
        }
    }

    private func rowLabel(_ plugin: PluginDescriptor, status: String?) -> some View {
        HStack(alignment: style.isWindow ? .top : .center, spacing: 10) {
            PluginTile(symbol: plugin.symbol, size: style.tileSize, accent: style.isWindow)
            VStack(alignment: .leading, spacing: 2) {
                Text(plugin.title)
                    .font(style.titleFont)
                    .lineLimit(style.isWindow ? 1 : nil)
                    .minimumScaleFactor(style.isWindow ? 0.85 : 1)
                if style.showsSummary {
                    Text(plugin.summary)
                        .font(style.isWindow ? .system(size: 11) : .footnote)
                        .foregroundStyle(HouseColor.muted)
                        .lineLimit(style.isWindow ? 4 : typeSize > .large ? nil : 1)
                        .fixedSize(horizontal: false, vertical: style.isWindow)
                }
                if let status {
                    Text(status).font(style.statusFont).foregroundStyle(HouseColor.muted)
                }
            }
        }
        .frame(maxWidth: .infinity, minHeight: style.isWindow ? nil : 44, alignment: .leading)
        .contentShape(Rectangle())
    }
}

extension PluginComposer {
    /// The line under a plugin's title: the hosts whose own choice differs from the global one, otherwise the state of
    /// its feature in trouble, a running one or its first, with the host it runs on and the reason.
    func statusText(_ plugin: PluginDescriptor, hostRealms: [String]?, realmTitle: (String) -> String) -> String? {
        let global = isEnabled(plugin)
        let realms = hostRealms ?? graph.nodes.filter(\.isContainer).map(\.id)
        let exceptions = realms.filter { hostChoice(for: plugin, in: $0) == (global ? .off : .on) }.map(realmTitle)
        if !exceptions.isEmpty {
            return (global ? "Off for " : "On for ") + exceptions.formatted() + " only"
        }
        let members = members(of: plugin)
        guard let node = trouble(in: members) ?? members.first(where: { $0.phase.kind == .running }) ?? members.first else {
            return nil
        }
        let host = node.container.map { " on " + realmTitle($0) } ?? ""
        let failing = node.phase.kind == .failed || node.phase.kind == .stuck
        // A plugin whose node failed while what it declares still counts says what it is still doing.
        let effects = failing ? report(of: plugin).stillInEffect : nil
        return [node.phase.kind.word + host, node.phase.reason, effects].compactMap { $0 }.joined(separator: " · ")
    }
}

/// A status mark centred on the first line of its message, with an optional Retry button beneath the message.
struct PluginStatusLine: View {
    let kind: PhaseKind
    let message: String
    let font: Font
    var retry: (() -> Void)?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            StatusMark(kind: kind)
                .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4 }
            VStack(alignment: .leading, spacing: 6) {
                Text(message)
                    .font(font)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                if let retry {
                    Button("Retry", action: retry)
                        .controlSize(.small)
                }
            }
        }
    }
}

/// A plugin's switch: the system switch in the Mac window; on touch screens a 51 × 31 switch with a 44-point target.
/// Either reads, to VoiceOver, as a switch named with the plugin, where its state comes from and its status.
struct PluginSwitch: View {
    @ObservedObject var composer: PluginComposer
    let plugin: PluginDescriptor
    let status: String?
    var native = false

    var body: some View {
        let on = composer.isEnabled(plugin)
        let binding = Binding(get: { composer.isEnabled(plugin) }, set: { composer.setEnabled(plugin, $0) })
        let source = composer.effectiveState(for: plugin, in: nil).source.label
        let label = [plugin.title, source, status].compactMap { $0 }.joined(separator: ", ")
        if native {
            Toggle(label, isOn: binding)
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
                Toggle(label, isOn: binding)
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
                        in: RoundedRectangle(cornerRadius: accent ? size / 4 : size / 4))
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
