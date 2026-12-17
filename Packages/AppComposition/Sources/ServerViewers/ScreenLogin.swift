import SwiftUI

public extension EnvironmentValues {
    @Entry var screenSessionActive: Binding<Bool>?
}

#if os(macOS)
/// Optional chrome for a stream hosted inside the Mac's Screen window.
public struct ScreenLogin: Sendable {
    public let name: String
    public let macUser: Bool
    public let chooseLogin: @MainActor @Sendable (Bool) -> Void
    public let microphone: (@MainActor @Sendable (String?) -> AnyView)?
    public let edit: @MainActor @Sendable () -> Void

    public init(name: String, macUser: Bool, chooseLogin: @escaping @MainActor @Sendable (Bool) -> Void,
                microphone: (@MainActor @Sendable (String?) -> AnyView)? = nil,
                edit: @escaping @MainActor @Sendable () -> Void) {
        self.name = name
        self.macUser = macUser
        self.chooseLogin = chooseLogin
        self.microphone = microphone
        self.edit = edit
    }
}

public extension EnvironmentValues {
    @Entry var screenLogin: ScreenLogin?
}

public struct DesktopHeading: View {
    let name: String
    let address: String
    let tint: Color

    public init(name: String, address: String, tint: Color) {
        self.name = name
        self.address = address
        self.tint = tint
    }

    public var body: some View {
        VStack(spacing: 4) {
            DesktopIllustration(tint: tint).padding(.bottom, 7)
            Text(name).font(.title2.bold()).lineLimit(2)
            Text(address).font(.body).foregroundStyle(.secondary).textSelection(.enabled)
        }
        .multilineTextAlignment(.center)
    }
}

struct DesktopIllustration: View {
    let tint: Color

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                LinearGradient(colors: [tint, .white.opacity(0.8)], startPoint: .topLeading, endPoint: .bottomTrailing)
                ForEach(0..<4, id: \.self) { layer in
                    Path { path in
                        let y = CGFloat(layer) * 13
                        path.move(to: CGPoint(x: 0, y: y + 9))
                        path.addCurve(to: CGPoint(x: 140, y: 6 + y / 2),
                                      control1: CGPoint(x: 54, y: 16 + y * 2),
                                      control2: CGPoint(x: 72, y: 97 - y))
                        path.addLine(to: CGPoint(x: 140, y: 80))
                        path.addLine(to: CGPoint(x: 0, y: 80))
                    }
                    .fill(LinearGradient(colors: [tint, .black.opacity(0.45), tint],
                                          startPoint: .topLeading, endPoint: .bottomTrailing))
                    .hueRotation(.degrees(Double(layer - 1) * 13))
                }
            }
            .frame(width: 140, height: 80).clipShape(RoundedRectangle(cornerRadius: 4))
            .padding(4).background(Color(white: 0.09), in: RoundedRectangle(cornerRadius: 7))
            .overlay(RoundedRectangle(cornerRadius: 7).stroke(Color.gray, lineWidth: 0.8))
            Rectangle().fill(.linearGradient(colors: [.gray, .gray.opacity(0.55)], startPoint: .top, endPoint: .bottom))
                .frame(width: 25, height: 11)
            Capsule().fill(.gray).frame(width: 45, height: 2)
        }.accessibilityHidden(true)
    }
}
#endif
