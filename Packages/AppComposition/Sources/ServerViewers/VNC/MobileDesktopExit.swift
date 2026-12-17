#if os(iOS)
import SwiftUI

/// Keep the live exit apart from the two frequently used tools. An explicit
/// confirmation matters most when all three controls share the Duo side rail.
public struct MobileDesktopExit: View {
    let host: String
    let usesSSH: Bool
    let disconnect: () -> Void
    @State private var confirming = false

    public init(host: String, usesSSH: Bool = true, disconnect: @escaping () -> Void) {
        self.host = host
        self.usesSSH = usesSSH
        self.disconnect = disconnect
    }

    public var body: some View {
        Button(role: .close) { confirming = true }
            .accessibilityLabel("Disconnect from \(host)")
            .accessibilityIdentifier("screen.disconnect")
            .accessibilityHint("Asks before ending the desktop session.")
            .confirmationDialog("Disconnect from \(host)?", isPresented: $confirming, titleVisibility: .visible) {
                Button("Disconnect", role: .destructive, action: disconnect)
                Button("Cancel", role: .cancel) {}
            } message: {
                if usesSSH { Text("Your SSH connection stays open.") }
            }
    }
}
#endif
