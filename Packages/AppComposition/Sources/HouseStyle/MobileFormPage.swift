import SwiftUI

/// Keep one instance of the form while the software keyboard or a fold moves it.
/// Extra context can use the far pane. Every required control stays in the near pane.
public struct MobileFormPage<Content: View, Aside: View>: View {
    let editing: Bool
    let content: (Bool) -> Content
    let aside: Aside
    @Environment(\.mobileRailOnLeft) private var railOnLeft
    @Environment(\.dynamicTypeSize) private var type

    public init(editing: Bool, @ViewBuilder content: @escaping (Bool) -> Content, @ViewBuilder aside: () -> Aside) {
        self.editing = editing
        self.content = content
        self.aside = aside()
    }

    public var body: some View {
        GeometryReader { area in
            let panes = MobilePanes(size: area.size, division: area.activeDivision, preferLeft: railOnLeft)
            let pane = panes.controls
            let wide = pane.width >= 620
            let short = pane.height < 510 || (editing && !wide)
            let top = short || type.isAccessibilitySize ? 12 : wide ? min(92, pane.height * 0.08) : 24
            ScrollView {
                VStack(alignment: .leading, spacing: short ? 12 : 18) {
                    content(short)
                }
                .frame(maxWidth: wide ? 484 : 410, alignment: .leading)
                .padding(.horizontal, pane.width < 350 ? 14 : 20)
                .padding(.top, top).padding(.bottom, 20)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .inMobilePane(pane)
            if let other = panes.opposite {
                ScrollView {
                    aside.frame(maxWidth: 410, alignment: .leading).padding(20)
                }.inMobilePane(other)
            }
        }
    }
}

public struct MobileFormHeading: View {
    let symbol: String
    let title: String
    let subtitle: String
    let compact: Bool
    @Environment(\.dynamicTypeSize) private var type

    public init(symbol: String, title: String, subtitle: String, compact: Bool) {
        self.symbol = symbol
        self.title = title
        self.subtitle = subtitle
        self.compact = compact
    }

    public var body: some View {
        HStack(spacing: 12) {
            if !compact && !type.isAccessibilitySize {
                LibraryIcon(symbol, size: 26, tint: HouseColor.ink)
                    .frame(width: 48, height: 48)
                    .background(HouseColor.fill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: title).font(compact ? .headline : .title3.weight(.semibold))
                    .lineLimit(type.isAccessibilitySize ? nil : compact ? 1 : 2)
                    .truncationMode(.middle).textSelection(.enabled).accessibilityAddTraits(.isHeader)
                if !compact {
                    Text(subtitle).font(.subheadline).foregroundStyle(HouseColor.muted)
                }
            }
        }
    }
}
