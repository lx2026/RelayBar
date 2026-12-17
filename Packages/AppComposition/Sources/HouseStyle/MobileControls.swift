import SwiftUI

/// Use the same accent for a link on paper and for an enabled action on glass.
/// The latter needs its own contrasting label in both appearances.
public enum MobileAccent {
    #if os(macOS)
      public static let link = Color(
        nsColor: NSColor(name: nil) { appearance in
          let dark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
          return NSColor(
            srgbRed: dark ? 0.57 : 0.141, green: dark ? 0.72 : 0.337, blue: dark ? 0.98 : 0.651,
            alpha: 1)
        })
    #else
      public static let link = Color(
        uiColor: UIColor { traits in
          let dark = traits.userInterfaceStyle == .dark
          return UIColor(
            red: dark ? 0.57 : 0.141, green: dark ? 0.72 : 0.337, blue: dark ? 0.98 : 0.651, alpha: 1)
        })
    #endif
}

public enum MobileMetrics {
    public static let target: CGFloat = 44
    public static let row: CGFloat = 54
    public static let inset: CGFloat = 16
    public static let card: CGFloat = 18
    public static let symbol: CGFloat = 18
}

/// For a draft or pending action. Use the native Close role for informational sheets.
public struct MobileCancelButton: View {
    let label: String
    let action: () -> Void

    public init(_ label: String = "Cancel", action: @escaping () -> Void) {
        self.label = label
        self.action = action
    }

    public var body: some View {
        #if os(iOS)
        Button(role: .cancel, action: action)
            .accessibilityLabel(label)
            .tint(HouseColor.ink)
            .keyboardShortcut(.cancelAction)
        #else
        Button("Cancel", action: action).keyboardShortcut(.cancelAction)
        #endif
    }
}

public struct MobilePrimaryButton: View {
    let title: String
    let systemImage: String?
    let action: () -> Void
    @Environment(\.isEnabled) private var enabled

    public init(title: String, systemImage: String? = nil, action: @escaping () -> Void) {
        self.title = title
        self.systemImage = systemImage
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let systemImage { Image(systemName: systemImage).accessibilityHidden(true) }
                Text(title).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            }
            .font(.headline)
            .foregroundStyle(enabled ? HouseColor.buttonText : HouseColor.muted)
            .frame(maxWidth: .infinity, minHeight: 20)
        }
        .controlSize(.large)
        .buttonBorderShape(.capsule)
        #if os(iOS)
        .buttonStyle(.glassProminent)
        #else
        .buttonStyle(.borderedProminent)
        #endif
        .tint(enabled ? MobileAccent.link : HouseColor.fill)
        .frame(minHeight: 50)
    }
}

/// For a second choice on the same form, including refusing a request.
/// Keep the action large without giving it the filled primary treatment.
public struct MobileSecondaryButton: View {
    let title: String
    let role: ButtonRole?
    let action: () -> Void

    public init(_ title: String, role: ButtonRole? = nil, action: @escaping () -> Void) {
        self.title = title
        self.role = role
        self.action = action
    }

    public var body: some View {
        Button(role: role, action: action) {
            Text(title).font(.body.weight(.medium))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, minHeight: 20)
        }
        .controlSize(.large)
        .buttonBorderShape(.capsule)
        #if os(iOS)
        .buttonStyle(.glass)
        #else
        .buttonStyle(.bordered)
        #endif
        .frame(minHeight: MobileMetrics.target)
    }
}

public extension View {
    func mobileCard(_ radius: CGFloat = MobileMetrics.card) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return background(HouseColor.card, in: shape)
            .overlay { shape.strokeBorder(HouseColor.line, lineWidth: 0.5).allowsHitTesting(false) }
    }

    /// A tap in the space above or below the text still focuses the field.
    func mobileFieldTarget<Value: Hashable>(_ focus: FocusState<Value?>.Binding, equals field: Value) -> some View {
        frame(minHeight: MobileMetrics.target)
            .contentShape(Rectangle())
            .focused(focus, equals: field)
            .onTapGesture { focus.wrappedValue = field }
    }

    /// The digits and the system Return key share one keyboard. No extra bar with hardware keys.
    func mobilePortField(_ submit: SubmitLabel) -> some View {
        monospacedDigit()
            .submitLabel(submit)
            #if os(iOS)
            .keyboardType(.numbersAndPunctuation).textInputAutocapitalization(.never).autocorrectionDisabled()
            #endif
    }

    /// Give the label inside a Button or Menu the full hit area.
    func mobileControlTarget() -> some View {
        frame(minWidth: MobileMetrics.target, minHeight: MobileMetrics.target).contentShape(Rectangle())
    }
}

/// Keep empty fields readable on paper without changing the style of an entered value.
/// The full field name stays available when a narrow layout uses a shorter hint.
public extension TextField where Label == Text {
    init(mobile title: LocalizedStringKey, text: Binding<String>, hint: LocalizedStringKey? = nil) {
        self.init(title, text: text, prompt: Text(hint ?? title).foregroundStyle(HouseColor.muted))
    }
}

public extension SecureField where Label == Text {
    init(mobile title: LocalizedStringKey, text: Binding<String>, hint: LocalizedStringKey? = nil) {
        self.init(title, text: text, prompt: Text(hint ?? title).foregroundStyle(HouseColor.muted))
    }
}

public struct MobileFieldRow<Content: View>: View {
    let name: String
    let fields: Content
    @Environment(\.dynamicTypeSize) private var size

    public init(_ name: String, @ViewBuilder fields: () -> Content) {
        self.name = name
        self.fields = fields()
    }

    public var body: some View {
        let stacked = size >= .xxLarge
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 3))
                             : AnyLayout(HStackLayout(spacing: 10))
        layout {
            Text(name).font(.subheadline.weight(.medium)).foregroundStyle(HouseColor.muted)
                .frame(width: stacked ? nil : 88, alignment: .leading).accessibilityHidden(true)
            HStack(spacing: 0) { fields }.frame(minHeight: MobileMetrics.target)
        }
        .frame(minHeight: MobileMetrics.row)
        .padding(.top, stacked ? 10 : 0)
        .padding(.bottom, stacked ? 6 : 0)
    }
}
