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
            // The Duo cover reserves 84 points for its status strip. Use the remaining
            // 382 points and the full inner display when checking Home on a large simulator.
            let duo = CommandLine.arguments.contains("--demo-duo")
            let landscape = CommandLine.arguments.contains("--demo-duo-landscape")
            VStack(spacing: 0) {
                Button("Change workspace width") { compact.toggle() }
                    .frame(height: 44)
                content
                    .environment(\.horizontalSizeClass, compact ? .compact : .regular)
                    .frame(width: compact ? 382 : landscape ? 867 : (duo ? 669 : nil),
                           height: compact && (duo || landscape) ? 678 : landscape ? 611 : (duo ? 951 : nil))
            }
        } else {
            content
        }
    }
}
#endif
