import Composition
import HouseStyle
import SwiftUI

/// How a Plugins screen draws its map: the Mac window's fixed metrics, or the mobile screens' metrics that follow
/// Dynamic Type. The canvas, its realms, edges and nodes are one definition; only these values differ.
struct FeatureMapStyle {
    /// Applied to the layout's frames: the mobile map is taller per row and grows with the text size.
    var scale = CGAffineTransform.identity
    /// The width of an edge at rest; a focused edge is half as wide again.
    var edgeWidth: CGFloat = 1
    /// Whether a focused edge is drawn in the accent colour even while it waits, in place of the retrying colour.
    var focusedEdgesUseAccent = false
    var realmStroke = HouseColor.muted.opacity(0.5)
    var realmDash: [CGFloat] = [4, 3]
    var realmFont = Font.system(size: 11)
    var realmTracking: CGFloat = 0.6
    var realmUppercased = true
    var realmLabelInsets = EdgeInsets(top: 8, leading: FeatureMapLayout.containerPadding, bottom: 0, trailing: 0)
    var nodeCorner: CGFloat = 8
    var nodeSpacing: CGFloat = 4
    var nodePadding: CGFloat = 7
    var nodeFont = Font.system(size: 11, weight: .medium, design: .monospaced)
    var accent = Color.accentColor
    /// The Mac marks a selected node with a ring around it and tints plugin nodes; mobile tints and borders the
    /// selected node instead.
    var selectionRing = true
    /// Mobile nodes are buttons; the Mac's take a tap and describe themselves to VoiceOver.
    var nodesAreButtons = false
    /// The layout's own changes move with this animation, if any.
    var layoutAnimation: Animation?

    /// The Plugins window on the Mac.
    static func window(animation: Animation?) -> Self {
        Self(layoutAnimation: animation)
    }

    /// The mobile Plugins screens. `unit` follows Dynamic Type; `pixel` is one device pixel.
    static func touch(unit: CGFloat, pixel: CGFloat) -> Self {
        Self(scale: CGAffineTransform(scaleX: unit, y: unit * 1.5), edgeWidth: pixel, focusedEdgesUseAccent: true,
             realmStroke: HouseColor.faint, realmDash: [4, 4], realmFont: .caption.bold(), realmTracking: 0,
             realmUppercased: false, realmLabelInsets: EdgeInsets(top: 4, leading: 8, bottom: 0, trailing: 8),
             nodeCorner: 10, nodeSpacing: 5, nodePadding: 8, nodeFont: .footnote.monospaced(), accent: HouseColor.accent,
             selectionRing: false, nodesAreButtons: true)
    }
}

/// The feature map of a Plugins screen: realms as dashed containers, need edges from provider to consumer, and one
/// node per feature, with everything off the selected feature's paths dimmed.
struct FeatureMapCanvas: View {
    @ObservedObject var composer: PluginComposer
    let graph: FeatureGraph
    let style: FeatureMapStyle
    /// The words on a realm's outline.
    let realmTitle: (FeatureGraph.Node) -> String

    var body: some View {
        let layout = FeatureMapLayout(graph)
        let scale = style.scale
        let focus = composer.selection.map { graph.neighbourhood(of: $0) }
        ZStack(alignment: .topLeading) {
            ForEach(graph.nodes.filter { layout.containers[$0.id] != nil }) { realm in
                if let frame = layout.containers[realm.id]?.applying(scale) {
                    RealmOutline(title: realmTitle(realm), style: style)
                        .frame(width: frame.width, height: frame.height)
                        .position(x: frame.midX, y: frame.midY)
                }
            }
            ForEach(FeatureMapLink.group(graph.edges, focus: focus?.edges)) { link in
                if let ends = layout.endpoints(provider: link.provider, consumer: link.consumer) {
                    EdgeCurve(start: ends.start.applying(scale), end: ends.end.applying(scale))
                        .stroke(style.focusedEdgesUseAccent && link.isFocused ? HouseColor.accent : link.color,
                                style: StrokeStyle(lineWidth: style.edgeWidth * (link.isFocused ? 1.5 : 1),
                                                   lineCap: .round, dash: link.stroke.dash))
                        .opacity(focus == nil || link.isFocused ? 1 : 0.35)
                        .accessibilityHidden(true)
                }
            }
            PlacedFrames {
                ForEach(graph.nodes.filter { layout.nodes[$0.id] != nil }) { node in
                    FeatureMapNode(node: node, isPlugin: composer.plugin(owning: node) != nil,
                                   isSelected: composer.selection == node.id, style: style) {
                        composer.selection = node.id
                    }
                    .opacity(focus?.nodes.contains(node.id) == false ? 0.35 : 1)
                    .id(node.id)
                    .layoutValue(key: PlacedFrame.self, value: layout.nodes[node.id]?.applying(scale) ?? .zero)
                }
            }
        }
        .frame(width: layout.size.width * scale.a, height: layout.size.height * scale.d, alignment: .topLeading)
        .animation(Motion.fade(Motion.state), value: composer.selection)
        .animation(style.layoutAnimation, value: layout)
    }
}

/// A realm: a dashed, labelled container behind its features.
private struct RealmOutline: View {
    let title: String
    let style: FeatureMapStyle

    var body: some View {
        RoundedRectangle(cornerRadius: 12)
            .strokeBorder(style.realmStroke, style: StrokeStyle(lineWidth: 1, dash: style.realmDash))
            .overlay(alignment: .topLeading) {
                Text(style.realmUppercased ? title.uppercased() : title)
                    .font(style.realmFont)
                    .tracking(style.realmTracking)
                    .foregroundStyle(HouseColor.muted)
                    .padding(style.realmLabelInsets)
            }
            .allowsHitTesting(false)
            .accessibilityElement()
            .accessibilityLabel(Text(title))
    }
}

/// One feature on the map: its state mark and name on a card. A plugin's feature carries the accent colour.
private struct FeatureMapNode: View {
    let node: FeatureGraph.Node
    let isPlugin: Bool
    let isSelected: Bool
    let style: FeatureMapStyle
    let select: () -> Void

    var body: some View {
        if style.nodesAreButtons {
            Button(action: select) { face }
                .buttonStyle(.plain)
                .accessibilityLabel([node.id, isPlugin ? "Plugin" : nil, node.kind.word, node.phase.reason]
                    .compactMap { $0 }.joined(separator: ", "))
                .accessibilityAddTraits(isSelected ? .isSelected : [])
        } else {
            face
                .contentShape(shape)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text("\(node.id), \(node.kind.word)\(node.phase.reason.map { ", \($0)" } ?? "")"))
                .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
                .onTapGesture(perform: select)
        }
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: style.nodeCorner) }

    private var face: some View {
        // The Mac tints a plugin's card beneath its name and rings the selection; mobile tints the selection over it.
        let tintUnder = style.selectionRing && isPlugin ? 0.08 : 0
        let tintOver = !style.selectionRing && isSelected ? 0.08 : 0
        let marked = isPlugin || (!style.selectionRing && isSelected)
        let width: CGFloat = !style.selectionRing && isSelected ? 2 : (isPlugin ? 1.5 : 1)
        return HStack(spacing: style.nodeSpacing) {
            StatusMark(kind: node.kind)
            Text(node.name)
                .font(style.nodeFont)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .padding(.horizontal, style.nodePadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(
            ZStack {
                shape.fill(HouseColor.card)
                shape.fill(style.accent.opacity(tintUnder))
            }
        )
        .overlay(shape.fill(style.accent.opacity(tintOver)))
        .overlay(shape.strokeBorder(marked ? style.accent : HouseColor.line, lineWidth: width))
        .overlay {
            if style.selectionRing {
                RoundedRectangle(cornerRadius: style.nodeCorner + 3)
                    .strokeBorder(style.accent, lineWidth: 2)
                    .padding(-3)
                    .opacity(isSelected ? 1 : 0)
            }
        }
    }
}

/// The states a feature can be in, each with its mark, as the map and the rows draw them: the runtime's five and
/// Refused. The caller lays the entries out; `extra` follows them.
struct PhaseLegend<Extra: View>: View {
    var markSpacing: CGFloat
    var font: Font
    @ViewBuilder var extra: Extra

    var body: some View {
        ForEach(PhaseKind.allCases, id: \.self) { kind in
            HStack(spacing: markSpacing) {
                StatusMark(kind: kind)
                Text(kind.word)
                    .font(font)
                    .foregroundStyle(HouseColor.muted)
            }
        }
        extra
    }
}
