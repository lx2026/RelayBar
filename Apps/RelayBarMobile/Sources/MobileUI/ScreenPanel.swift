import Composition
import HouseStyle
import MobileCore
import ServerViewers
import SwiftUI

/// The active workspace owns SSH. Direct DCV addresses also work before choosing an SSH host.
struct MobileDesktop {
  let viewer: ServerViewer
  let connection: ServerConnection
  let logins: (any VNCLoginStore)?
  let profile: Profile
  let generation: Int
  let allowsPrivateWeb: Bool
}

struct ScreenPanel: View {
  let core: MobileComposition
  let source: MobileDesktop?
  @Binding var draft: ScreenDraft?
  let sample: Bool
  var chooseHost: (() -> Void)?
  @Environment(\.dismiss) private var dismiss
  @Environment(\.scenePhase) private var phase
  @State private var dcv: Bool?
  @State private var connected = false
  @State private var desktop: ServiceAddress?
  @State private var webForm = DCVForm()
  private var client: DCVClient? { sample ? nil : core.dcvClient }
  private var showingDCV: Bool { dcv ?? (source == nil) }

  private var dcvHost: String? {
    guard let source else { return nil }
    if source.allowsPrivateWeb { return source.connection.host }
    #if targetEnvironment(simulator)
    // Show the port form on a demo host. PrivateDCV still requires a real route.
    if CommandLine.arguments.contains("--demo-dcv-form") { return source.profile.host }
    #endif
    return nil
  }

  private var provider: ServerViewer? { source?.viewer ?? core.mountedPlugins.serverViewers.first }
  private var presentingDesktop: Bool { connected || desktop != nil }
  private var service: String { showingDCV ? "Amazon DCV" : provider?.serviceName ?? "Screen" }

  var body: some View {
    NavigationStack {
      content
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
          (presentingDesktop ? Color.black : HouseColor.paper).ignoresSafeArea()
        }
        .navigationTitle(presentingDesktop ? source?.connection.host ?? service : service)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarColorScheme(presentingDesktop ? .dark : nil, for: .navigationBar)
        .toolbarBackground(presentingDesktop ? Color.black : HouseColor.paper, for: .navigationBar)
        .toolbarBackground(presentingDesktop ? .visible : .automatic, for: .navigationBar)
        #endif
        .toolbar {
          if !connected {
            ToolbarItem(placement: .cancellationAction) {
              #if os(iOS)
              if desktop != nil {
                MobileDesktopExit(host: source?.connection.host ?? service) { desktop = nil }
              } else {
                Button(role: .close) { dismiss() }.tint(HouseColor.ink).accessibilityLabel("Close Screen")
                  .accessibilityIdentifier("Close").keyboardShortcut(.cancelAction)
              }
              #else
              Button(desktop == nil ? "Close" : "Disconnect") {
                if desktop != nil { desktop = nil } else { dismiss() }
              }
              #endif
            }
          }
        }
        // Mount the menu independently so removing it never recreates the live viewer.
        .background {
          if !presentingDesktop, let provider, client != nil {
            Color.clear.toolbarTitleMenu {
              Picker("Screen type", selection: Binding(get: { showingDCV }, set: { dcv = $0 })) {
                Text(provider.serviceName).tag(false)
                Text("Amazon DCV").tag(true)
              }.pickerStyle(.inline)
            }
          }
        }
    }
    .interactiveDismissDisabled(presentingDesktop)
    #if os(iOS)
    .preferredColorScheme(presentingDesktop ? .dark : nil)
    #endif
    .onChange(of: phase) {
      guard phase == .background else { return }
      // A temporary system overlay leaves the workspace in the foreground.
      // Returning from an external browser preserves only the direct DCV draft.
      if !showingDCV { dismiss() }
      desktop = nil
    }
  }

  @ViewBuilder private var content: some View {
    if let desktop, let source, source.allowsPrivateWeb {
      PrivateDCV(core: core, source: source, address: desktop)
    } else if let client, showingDCV {
      DCVPage(client: client, prefs: core.profiles, form: $webForm, sshHost: dcvHost) {
        desktop = $0
      }
    } else if let source {
      source.viewer.render(source.connection)
        .environment(\.vncLoginStore, source.logins)
        .environment(\.screenDraft, $draft)
        .environment(\.screenSessionActive, $connected)
    } else {
      ContentUnavailableView {
        Label("Connect to an SSH host", systemImage: "display")
      } description: {
        Text("Screen Sharing and VNC use the SSH connection you open in RelayBar.")
      } actions: {
        MobilePrimaryButton(title: core.profiles.value.hosts.isEmpty ? "Add SSH Host" : "Choose SSH Host") {
          chooseHost?()
          dismiss()
        }.frame(maxWidth: 330)
        #if os(iOS)
        MobileMacSetupLink()
        #endif
      }
    }
  }

}

/// This route borrows the existing private WebKit lease, including its SSH-only
/// destination and certificate review. Do not create a website tab or save a desktop preview.
private struct PrivateDCV: View {
  let core: MobileComposition
  let source: MobileDesktop
  let address: ServiceAddress
  @StateObject private var browser = ServiceBrowser()
  @State private var attempt = UUID()
  @Environment(\.scenePhase) private var phase

  var body: some View {
    Group {
      if !browser.reason.isEmpty {
        ContentUnavailableView {
          Label("Couldn’t open the desktop", systemImage: "display")
        } description: {
          Text(browser.reason)
        } actions: {
          Button("Try again") { attempt = UUID() }
        }
      } else if let web = browser.web {
        ServiceWebView(web: web).id(ObjectIdentifier(web))
      } else {
        ProgressView("Opening over SSH…")
      }
    }
    .task(id: attempt) {
      await browser.start(core: core, profile: source.profile, address: address,
                          generation: source.generation, routes: [.privateName],
                          requested: .privateName, remembered: false, saveTitle: nil)
    }
    .modifier(ServiceReviewPanel(review: browser.review, host: source.profile.host))
    .onChange(of: phase) { if phase == .background { browser.stop() } }
    .onDisappear { browser.stop() }
  }
}
