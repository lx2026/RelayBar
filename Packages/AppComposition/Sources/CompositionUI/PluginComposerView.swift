#if os(macOS)
import AppKit
import Composition
import HouseStyle
import SwiftUI

/// The Plugins window: the plugin switches, the live feature map and an inspector for the selected feature.
public struct PluginComposerView: View {
    @ObservedObject private var composer: PluginComposer

    /// Shows a composer.
    public init(composer: PluginComposer) {
        self.composer = composer
    }

    public var body: some View {
        HStack(spacing: 0) {
            PluginList(composer: composer)
                .frame(width: 248)
                .background(HouseColor.panel)
            HouseDivider()
            FeatureMap(composer: composer, animation: Motion.movement(Motion.space))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(HouseColor.paper)
            HouseDivider()
            Inspector(composer: composer)
                .frame(width: 220)
                .frame(maxHeight: .infinity)
                .background(HouseColor.panel)
        }
        .foregroundStyle(HouseColor.ink)
        .frame(minWidth: 900, minHeight: 540)
    }
}

// MARK: - Plugins column

private struct PluginList: View {
    @ObservedObject var composer: PluginComposer

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Plugins")
                    .font(.system(size: 13, weight: .semibold))
                Text("Switch optional features on or off. The map shows what each one needs.")
                    .font(.system(size: 11))
                    .foregroundStyle(HouseColor.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(16)
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(composer.plugins) { plugin in
                        PluginRow(composer: composer, plugin: plugin)
                    }
                }
                .padding(.horizontal, 8)
            }
            if let message = composer.errorMessage {
                StatusLine(kind: .failed, message: message)
                    .padding(16)
            }
        }
    }
}

private struct PluginRow: View {
    @ObservedObject var composer: PluginComposer
    let plugin: PluginDescriptor

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            selecting(
                RoundedRectangle(cornerRadius: 7)
                    .fill(Color.accentColor.opacity(0.15))
                    .frame(width: 28, height: 28)
                    .overlay(
                        Image(systemName: plugin.symbol)
                            .font(.system(size: 13))
                            .foregroundStyle(Color.accentColor)
                    )
            )
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    selecting(
                        Text(plugin.title)
                            .font(.system(size: 13, weight: .semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                    )
                    Spacer(minLength: 0)
                    Toggle(plugin.title, isOn: Binding(
                        get: { composer.isEnabled(plugin) },
                        set: { composer.setEnabled(plugin, $0) }
                    ))
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .labelsHidden()
                }
                selecting(
                    Text(plugin.summary)
                        .font(.system(size: 11))
                        .foregroundStyle(HouseColor.muted)
                        .lineLimit(4)
                        .fixedSize(horizontal: false, vertical: true)
                )
                if let node = composer.trouble(of: plugin) {
                    StatusLine(kind: node.phase.kind, message: "\(node.phase.kind.word): \(node.phase.reason ?? "")",
                               retry: node.phase.kind == .failed ? { composer.retry(node.id) } : nil)
                        .padding(.top, 6)
                }
            }
        }
        .padding(8)
        .accessibilityElement(children: .contain)
        .accessibilityActions {
            // A plugin that contributes no feature has nothing on the map to show.
            if composer.isOnMap(plugin) {
                Button("Show on Map") { composer.reveal(plugin) }
            }
        }
    }

    /// The icon, title and summary select the plugin's first feature. The switch sits beside them, never inside.
    private func selecting(_ content: some View) -> some View {
        content
            .contentShape(Rectangle())
            .onTapGesture { composer.reveal(plugin) }
    }
}

/// A status mark centred on the first line of its message, with an optional Retry button beneath the message.
private struct StatusLine: View {
    let kind: PhaseKind
    let message: String
    var retry: (() -> Void)?
    private static let firstLineHeight = NSLayoutManager().defaultLineHeight(for: .systemFont(ofSize: 11))

    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            StatusMark(kind: kind)
                .frame(height: Self.firstLineHeight)
            VStack(alignment: .leading, spacing: 6) {
                Text(message)
                    .font(.system(size: 11))
                    .fixedSize(horizontal: false, vertical: true)
                if let retry {
                    Button("Retry", action: retry)
                        .controlSize(.small)
                }
            }
        }
    }
}

// MARK: - Map

private struct FeatureMap: View {
    @ObservedObject var composer: PluginComposer
    let animation: Animation?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            GeometryReader { viewport in
                ScrollViewReader { reader in
                    ScrollView([.horizontal, .vertical]) {
                        FeatureMapCanvas(composer: composer, graph: composer.graph, style: .window(animation: animation),
                                         realmTitle: \.name)
                            .padding(16)
                            .frame(minWidth: viewport.size.width, minHeight: viewport.size.height, alignment: .topLeading)
                            .contentShape(Rectangle())
                            .onTapGesture { composer.selection = nil }
                    }
                    .onAppear { reveal(composer.selection, with: reader) }
                    .onChange(of: composer.selection) { _, selection in reveal(selection, with: reader) }
                }
            }
            Legend()
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
        }
    }

    private func reveal(_ id: String?, with reader: ScrollViewProxy) {
        guard let id else { return }
        reader.scrollTo(id)
    }
}

private struct Legend: View {
    var body: some View {
        HStack(spacing: 14) {
            ForEach(PhaseKind.allCases, id: \.self) { kind in
                HStack(spacing: 5) {
                    StatusMark(kind: kind)
                    Text(kind.word)
                        .font(.system(size: 11))
                        .foregroundStyle(HouseColor.muted)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Marks

// MARK: - Inspector

private struct Inspector: View {
    @ObservedObject var composer: PluginComposer

    var body: some View {
        if let node = composer.node(composer.selection) {
            ScrollView(.vertical) {
                details(node)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
            }
        } else {
            Text("Select a feature to see what it needs and offers.")
                .font(.system(size: 12))
                .foregroundStyle(HouseColor.muted)
                .multilineTextAlignment(.center)
                .padding(24)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func details(_ node: FeatureGraph.Node) -> some View {
        let edges = composer.graph.edges
        return VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text(node.id)
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 5) {
                    StatusMark(kind: node.phase.kind)
                    Text(node.phase.kind.word)
                        .font(.system(size: 12))
                }
                if let reason = node.phase.reason {
                    Text(reason)
                        .font(.system(size: 11))
                        .foregroundStyle(HouseColor.muted)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if node.phase.kind == .failed {
                    Button("Retry") { composer.retry(node.id) }
                        .controlSize(.small)
                }
            }
            InspectorSection(title: "Needs", lines: edges.filter { $0.consumer == node.id }.map { edge in
                InspectorLine(name: edge.service, detail: edge.provider.map { "from \($0)" } ?? "nothing offers this")
            })
            InspectorSection(title: "Offers", lines: node.offers.map { service in
                let count = edges.filter { $0.provider == node.id && $0.service == service }.count
                return InspectorLine(name: service, detail: count == 1 ? "1 consumer" : "\(count) consumers")
            })
            if composer.plugin(owning: node) != nil {
                let dependents = composer.alsoUnloads(withFeature: node.id)
                VStack(alignment: .leading, spacing: 6) {
                    if dependents.isEmpty {
                        Text("Nothing else depends on this.")
                            .font(.system(size: 11))
                            .foregroundStyle(HouseColor.muted)
                    } else {
                        SectionTitle(text: "Turning this off also unloads")
                        ForEach(dependents, id: \.self) { id in
                            Text(id)
                                .font(.system(size: 11, design: .monospaced))
                                .textSelection(.enabled)
                        }
                    }
                }
            }
        }
    }
}

private struct InspectorLine: Hashable {
    let name: String
    let detail: String
}

private struct InspectorSection: View {
    let title: String
    let lines: [InspectorLine]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionTitle(text: title)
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

private struct SectionTitle: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(HouseColor.muted)
    }
}
#endif
