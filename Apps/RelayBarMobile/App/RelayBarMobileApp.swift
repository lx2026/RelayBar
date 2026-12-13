import MobileUI
import SwiftUI

@main
struct RelayBarMobileApp: App {
    @StateObject private var application = MobileApplication()
    var body: some Scene {
        WindowGroup {
            MobileScreen(application: application)
                #if targetEnvironment(simulator)
                .modifier(ResizableDemo())
                #endif
        }
    }
}

#if targetEnvironment(simulator)
/// Exercise both size classes in one running scene without depending on hardware pose controls.
private struct ResizableDemo: ViewModifier {
    @State private var compact = false

    func body(content: Content) -> some View {
        if CommandLine.arguments.contains("--demo-host") && CommandLine.arguments.contains("--resize-demo") {
            VStack(spacing: 0) {
                Button("Change workspace width") { compact.toggle() }
                    .frame(height: 44)
                content
                    .environment(\.horizontalSizeClass, compact ? .compact : .regular)
                    .frame(width: compact ? 382 : nil)
            }
        } else {
            content
        }
    }
}
#endif
