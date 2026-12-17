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

  func serverViewers(placement: ViewerPlacement = .standalone, beforeOpen: @escaping () -> Void = {}) -> some View {
    ServerViewerButtons(viewers: core.mountedPlugins.serverViewers, session: viewerSession,
                        selected: Binding(get: { activeViewer }, set: { viewer in
                          beforeOpen()
                          showingHome = false
                          activeViewer = viewer
                        }), placement: placement, canOpenDCV: core.dcvClient != nil)
  }

  /// Stay mounted while folding swaps the compact Home page and expanded Start page.
  var viewerPresentation: some ViewModifier {
    ViewerPresentation(core: core, profile: profile, session: viewerSession, selected: $activeViewer, draft: $screenDraft)
  }
}

extension ServerConnection {
  /// A viewer can select a port on this SSH host only. It never gets the SSH credentials.
  static func mobile(host: String, account: String? = nil, opener: any RouteStreamOpener) -> Self {
    ServerConnection(host: host, suggestedUsername: account) { port, use in
      try await opener.withRouteStream(host: "127.0.0.1", port: port) { route in
        try await use(ServerStream(read: route.receive, write: route.write))
      }
    }
  }
}

enum ViewerPlacement { case standalone, header, side, sidebar }

private struct ServerViewerButtons: View {
  let viewers: [ServerViewer]
  @ObservedObject var session: ServicePort<any HostConnection>
  @Binding var selected: ServerViewer?
  let placement: ViewerPlacement
  let canOpenDCV: Bool
  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    if let viewer = viewers.first {
      Group {
        if viewers.count == 1 {
          switch placement {
          case .side:
            Button("Open " + viewer.title, systemImage: viewer.symbol) { selected = viewer }
          case .sidebar:
            Button { selected = viewer } label: {
              sidebarLabel(viewer.title, viewer.symbol, selected: false)
            }.accessibilityLabel("Open " + viewer.title)
          case .header:
            Button { selected = viewer } label: {
              ViewThatFits(in: .horizontal) {
                Text(viewer.title).font(.subheadline.weight(.semibold)).fixedSize()
                LibraryIcon(viewer.symbol, size: 19, tint: .primary)
              }.frame(minWidth: 44, maxWidth: 62, minHeight: 44)
                .padding(.leading, 8).contentShape(Rectangle())
            }.accessibilityLabel("Open " + viewer.title)
          case .standalone:
            shortcut(viewer)
          }
        } else {
          let menu = Menu("Server viewers", systemImage: "display") {
            ForEach(viewers) { viewer in
              Button("Open " + viewer.title, systemImage: viewer.symbol) { selected = viewer }
            }
          }.labelStyle(.iconOnly)
          if placement == .standalone {
            menu.mobileControlTarget().mobileGlassSurface(in: Circle(), interactive: true)
          } else { menu.mobileControlTarget() }
        }
      }
      .disabled(session.value?.routeOpener == nil && !canOpenDCV)
    }
  }

  private func shortcut(_ viewer: ServerViewer) -> some View {
    let label = "Open " + viewer.title
    return ViewThatFits(in: .horizontal) {
      if !typeSize.isAccessibilitySize {
        Button { selected = viewer } label: {
          Label(viewer.title, systemImage: viewer.symbol)
            .font(.subheadline.weight(.semibold)).foregroundStyle(HouseColor.ink)
        }
        .accessibilityLabel(label)
        #if os(iOS)
        .buttonStyle(.glass)
        #else
        .buttonStyle(.bordered)
        #endif
        .buttonBorderShape(.capsule).controlSize(.large).fixedSize()
      }
      IconButton(label: label, symbol: viewer.symbol) { selected = viewer }
    }
  }
}

private struct ViewerPresentation: ViewModifier {
  @Environment(\.sampleWorkspace) private var sampleWorkspace
  let core: MobileComposition
  let profile: Profile
  @ObservedObject var session: ServicePort<any HostConnection>
  @Binding var selected: ServerViewer?
  @Binding var draft: ScreenDraft?

  func body(content: Content) -> some View {
    content
      .onChange(of: session.generation) { selected = nil; draft = nil }
      #if os(iOS)
      .fullScreenCover(item: $selected, content: viewerPage)
      #else
      .sheet(item: $selected, content: viewerPage)
      #endif
  }

  private func viewerPage(_ viewer: ServerViewer) -> some View {
    let opener = session.value?.routeOpener
    let source = opener.map { destination(viewer, opener: $0) }
    return ScreenPanel(core: core, source: source.map {
      MobileDesktop(viewer: viewer, connection: $0.0, logins: $0.1, profile: profile,
                    generation: session.generation, allowsPrivateWeb: !(opener is DemoHost))
    }, draft: $draft, sample: sampleWorkspace)
  }

  private func destination(_ viewer: ServerViewer, opener: any RouteStreamOpener)
    -> (ServerConnection, (any VNCLoginStore)?) {
    let channel = ServerConnection.mobile(host: profile.host, account: profile.account, opener: opener)
    if opener is DemoHost {
      #if targetEnvironment(simulator)
      if viewer.id == "vnc", CommandLine.arguments.contains("--demo-vnc-logins") {
        return (.demoLogin, core.vncLogins(for: profile))
      }
      #endif
      return (sampleWorkspace || CommandLine.arguments.contains("--demo-desktop") ? .demoDesktop : channel, nil)
    }
    return (channel, viewer.id == "vnc" ? core.vncLogins(for: profile) : nil)
  }
}
