import Composition
import HouseStyle
import MobileCore
import RelayWebRoutes
import ServerViewers
import SwiftUI

extension HostWorkspace {
  private var viewerSession: ServicePort<any HostConnection> {
    core.runtime.port(Session.self, realm: profile.realm)
  }

  var serverViewers: some View {
    ServerViewerButtons(viewers: core.mountedPlugins.serverViewers, session: viewerSession,
                        selected: $activeViewer)
  }

  /// Stay mounted while folding swaps the compact Home page and expanded Start page.
  var viewerPresentation: some ViewModifier {
    ViewerPresentation(profile: profile, session: viewerSession, selected: $activeViewer)
  }
}

extension ServerConnection {
  /// A viewer can select a port on this SSH host only. It never gets the SSH credentials.
  static func mobile(host: String, opener: any RouteStreamOpener) -> Self {
    ServerConnection(host: host) { port, use in
      try await opener.withRouteStream(host: "127.0.0.1", port: port) { route in
        try await use(ServerStream(read: route.receive, write: route.write))
      }
    }
  }
}

private struct ServerViewerButtons: View {
  let viewers: [ServerViewer]
  @ObservedObject var session: ServicePort<any HostConnection>
  @Binding var selected: ServerViewer?

  var body: some View {
    if let viewer = viewers.first {
      Group {
        if viewers.count == 1 {
          shortcut(viewer)
        } else {
          Menu {
            ForEach(viewers) { viewer in
              Button("Open " + viewer.title, systemImage: viewer.symbol) { selected = viewer }
            }
          } label: {
            Image(systemName: "display").mobileControlTarget()
          }
          .accessibilityLabel("Server viewers").mobileGlassSurface(in: Circle(), interactive: true)
        }
      }
      .disabled(session.value?.routeOpener == nil)
    }
  }

  private func shortcut(_ viewer: ServerViewer) -> some View {
    Button { selected = viewer } label: {
      ViewThatFits(in: .horizontal) {
        Label { Text("Open " + viewer.title) } icon: { LibraryIcon(viewer.symbol, size: 20, tint: .primary) }
          .fixedSize().padding(.horizontal, 16)
        Text(viewer.title).fixedSize().padding(.horizontal, 12)
        LibraryIcon(viewer.symbol, size: 22, tint: .primary)
      }
      .mobileFont(16, .semibold).mobileControlTarget()
    }
    .accessibilityLabel("Open " + viewer.title)
    .buttonStyle(.plain).mobileGlassSurface(in: Capsule(), interactive: true)
  }
}

private struct ViewerPresentation: ViewModifier {
  let profile: Profile
  @ObservedObject var session: ServicePort<any HostConnection>
  @Binding var selected: ServerViewer?
  @Environment(\.scenePhase) private var phase

  func body(content: Content) -> some View {
    content
      .onChange(of: session.generation) { selected = nil }
      .onChange(of: phase) { if phase != .active { selected = nil } }
      #if os(iOS)
      .fullScreenCover(item: $selected, content: viewerPage)
      #else
      .sheet(item: $selected, content: viewerPage)
      #endif
  }

  @ViewBuilder private func viewerPage(_ viewer: ServerViewer) -> some View {
    if phase == .active, let opener = session.value?.routeOpener {
      let demo = opener is DemoHost && CommandLine.arguments.contains("--demo-desktop")
      NavigationStack {
        viewer.render(demo ? .demoDesktop : .mobile(host: profile.host, opener: opener))
          .navigationTitle(viewer.title)
          #if os(iOS)
          .navigationBarTitleDisplayMode(.inline)
          #endif
          .toolbar {
            ToolbarItem(placement: .cancellationAction) {
              Button("Close") { selected = nil }
            }
          }
      }
    }
  }
}
