import Composition
import HouseStyle
import MobileCore
import SwiftUI

@MainActor public final class MobileApplication: ObservableObject {
  let core: MobileComposition?
  let demo: DemoHost?
  let error: String?
  public init(sampleFiles: Bool = false) {
    do {
      let empty = !sampleFiles && CommandLine.arguments.contains("--demo-empty")
      if sampleFiles || CommandLine.arguments.contains("--demo-host") || empty {
        let host = try DemoHost()
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        let fixture = try MobileComposition(
          directory: folder, cache: folder.appending(path: "cache"), plugins: MobileComposition.plugins, keys: DemoKeys()
        ) {
          profile, auth, _ in
          empty ? host.checking(auth, accept: profile.account != "typo", promptForPassword: profile.method == .password) : host
        }
        if empty, CommandLine.arguments.contains("--demo-saved-typo") {
          let saved = Profile(host: "workstation.research.example.net", account: "typo", port: 2222)
          try fixture.profiles.update { $0.hosts = [saved] }
          try fixture.trust.update { $0[saved.id.uuidString] = DemoHost.identity }
        }
        core = fixture
        demo = empty ? nil : host
      } else {
        core = try MobileComposition(
          directory: .applicationSupportDirectory,
          cache: URL.cachesDirectory.appending(path: "Documents"), plugins: MobileComposition.plugins)
        demo = nil
      }
      error = nil
    } catch {
      self.error = error.localizedDescription
      core = nil
      demo = nil
    }
  }
}
public struct MobileScreen: View {
  @ObservedObject var application: MobileApplication
  @State private var ready = false
  @State private var message = ""
  public init(application: MobileApplication) { self.application = application }
  public var body: some View {
    Group {
      if ready, let core = application.core {
        let screen = SceneScreen(core: core, profiles: core.profiles, states: core.states)
        #if os(iOS)
        if application.demo != nil && CommandLine.arguments.contains("--demo-sidebar") {
          screen.environment(\.horizontalSizeClass, .regular).environment(\.verticalSizeClass, .regular)
        } else { screen }
        #else
        screen
        #endif
      } else {
        Text(application.error ?? message).task {
          guard let core = application.core else { return }
          do {
            if let profile = try await application.demo?.install(
              in: core, recentMedia: CommandLine.arguments.contains("--demo-recent-media")
            ), CommandLine.arguments.contains("--demo-sidebar") {
              try core.profiles.update {
                $0.hosts[0].host = "workstation.research.example.net"
                $0.pinnedServices?[profile.id] = []
                $0.pinnedPlaces?[profile.id] = []
              }
            }
            await core.runtime.settled()
            ready = true
          } catch { message = error.localizedDescription }
        }
      }
    }.foregroundStyle(HouseColor.ink).tint(MobileAccent.link).buttonStyle(.plain).textFieldStyle(
      .plain)
  }
}

/// The Mac's confirmation, in its words, before a saved host and what the app keeps for it are removed.
struct RemoveHostConfirmation: View {
  let profile: Profile
  let cancel: () -> Void
  let confirm: () -> Void
  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 16) {
        Text("Remove this saved host?").font(.title2.bold())
        Text(profile.account + "@" + profile.host + (profile.port == 22 ? "" : ":" + String(profile.port)))
          .font(.body.monospaced())
        Text(
          "Its pinned places, recent files, website tabs, saved password and cached copies are removed from this device. Files on the host do not change."
        ).secondaryText()
        MobileSecondaryButton("Remove Saved Host", role: .destructive, action: confirm)
        MobileSecondaryButton("Cancel", role: .cancel, action: cancel)
      }.frame(maxWidth: 484, alignment: .leading).padding(20).frame(maxWidth: .infinity)
    }.background(HouseColor.paper)
  }
}

/// One window of the app: each has its own workspace and its own questions, whichever host it shows.
struct SceneScreen: View {
  @Environment(\.sampleWorkspace) private var sampleWorkspace
  @Environment(\.dismiss) private var dismiss
  let core: MobileComposition
  @ObservedObject var profiles: PreferenceStore<Preferences>
  @ObservedObject var states: HostStates
  /// Told the questions of each workspace the window shows, as it appears: for a check that two windows never share
  /// them. Nil in the app.
  var showsWorkspace: ((ActionQuestions) -> Void)? = nil
  @Environment(\.scenePhase) var phase
  @State private var scene = UUID()
  /// The questions this window's workspace asks, its own whichever host it shows.
  @StateObject private var questions = ActionQuestions()
  @State private var selected: Profile?
  @State private var initialRoute: Route?
  @State private var query = ""
  @State private var editing: HostEndpoint?
  @State private var showingScreen = false
  @State private var focusHostAfterScreen = false
  @State private var hostFocusRequest: UUID?
  @State private var draft: Profile?
  private var target: Profile? { draft ?? selected }
  private enum Sheet: String, Identifiable {
    case connection, settings
    var id: String { rawValue }
  }
  @State private var sheet: Sheet?
  @State private var requestedConnection = false
  @State private var message = ""
  private var screenLauncher: some View {
    ScreenPanel(core: core, source: nil, draft: .constant(nil), sample: false,
                chooseHost: { focusHostAfterScreen = true })
  }

  private func screenDismissed() {
    if focusHostAfterScreen { hostFocusRequest = UUID() }
    focusHostAfterScreen = false
  }

  var body: some View {
    VStack(spacing: 0) {
      if let selected {
        if !message.isEmpty { Text(message).mobileFont(13).foregroundStyle(HouseColor.failure) }
        let workspace = HostWorkspace(
          core: core, profile: selected, profiles: profiles, initialRoute: initialRoute,
          switchService: { host, route in
            select(host)
            initialRoute = route
          }, choose: select,
          resume: { profile, path in
            select(profile)
            initialRoute =
              profiles.value.history.first { $0.profile == profile.id && $0.path == path }.map(
                Route.recent) ?? .document(path)
          },
          add: {
            query = $0
            prepare()
          }, settings: { sheet = .settings }, hosts: {
            if sampleWorkspace { dismiss() } else { cancelConnection() }
          }, questions: questions
        )
        workspace.id(selected.id).onAppear { showsWorkspace?(workspace.placeQuestions) }
      } else {
        HostsPage(
          hosts: profiles.value.hosts, history: profiles.value.history, states: states.values,
          query: $query, error: message, connect: prepare, settings: { sheet = .settings }, choose: select,
          openScreen: core.dcvClient == nil ? nil : { showingScreen = true },
          focusRequest: hostFocusRequest, edit: editUsername,
          remove: { profile in
            Task {
              do { try await core.removeHost(profile.id) } catch { message = error.localizedDescription }
            }
          })
      }
    }.frame(maxWidth: .infinity, maxHeight: .infinity).background(HouseColor.paper)
      .onAppear {
        selected = profiles.value.hosts.first { $0.id == profiles.value.lastHost }
        requestedConnection = false
        demand()
      }
      #if os(iOS)
      .fullScreenCover(isPresented: $showingScreen, onDismiss: screenDismissed) { screenLauncher }
      #else
      .sheet(isPresented: $showingScreen, onDismiss: screenDismissed) { screenLauncher }
      #endif
      .onChange(of: query) { message = "" }
      .onChange(of: target) { demand() }.onChange(of: phase) { demand() }
      // A host removed in another window leaves this one too.
      .onChange(of: profiles.value.hosts) {
        if let selected, !profiles.value.hosts.contains(where: { $0.id == selected.id }) { cancelConnection() }
      }
      .onDisappear { core.demand.show(nil, in: scene) }
      .background {
        if let target {
          AuthPortView(port: core.runtime.port(AuthenticationPort.self, realm: target.realm)) { auth in
            Color.clear.onChange(of: auth?.prompt, initial: true) { _, prompt in
              guard prompt != nil, target.id == self.target?.id else { return }
              requestedConnection = true
              sheet = .connection
            }.onChange(of: auth?.state, initial: true) { _, state in
              guard target.id == self.target?.id, requestedConnection else { return }
              switch state {
              case .connected:
                selected = target
                draft = nil
                requestedConnection = false
                if sheet == .connection { sheet = nil }
                if auth?.passwordSaveFailed == true { message = "Connected. Could not save the password." }
              case .failed:
                sheet = .connection
              default: break
              }
            }
          }.id(target.id)
        }
      }
      // Read both values in the presenting body. A bare host can set editing and present in one turn.
      .sheet(item: $sheet) { [editing, target] panel in
        switch panel {
        case .settings:
          SettingsScreen(core: core, profiles: profiles, done: { sheet = nil })
        case .connection:
          NavigationStack {
            Group {
              if let editing {
                connection(editing, nil, nil)
              } else if let target {
                AuthPortView(port: core.runtime.port(AuthenticationPort.self, realm: target.realm)) { auth in
                  connection(HostEndpoint(target), target, auth)
                }.id(target.id)
              }
            }
          }.interactiveDismissDisabled()
        }
      }
  }

  private func connection(_ endpoint: HostEndpoint, _ profile: Profile?, _ auth: SignIn?) -> ConnectionSheet {
    ConnectionSheet(
      host: endpoint.address, account: profile?.account ?? "", prompt: auth?.prompt,
      status: auth?.state == .connecting && profile != nil && draft == nil ? "Reconnecting…" : "Connecting…",
      error: message, suggestedName: endpoint.account ?? "", state: auth?.state ?? .connecting,
      offline: profile.map { saved in
        profiles.value.history.contains { $0.profile == saved.id }
      } == true ? { requestedConnection = false; sheet = nil } : nil,
      edit: { if let profile { editUsername(profile) } },
      retry: { if let profile { retry(profile) } },
      submitAccount: { connect(endpoint, account: $0) },
      trust: { method in
        do {
          if method == .automatic || profile?.method == method {
            try auth?.trust()
          } else if let profile {
            try auth?.pinForNewMethod()
            if draft != nil {
              draft?.method = method
            } else {
              try profiles.update { prefs in
                if let index = prefs.hosts.firstIndex(where: { $0.id == profile.id }) {
                  prefs.hosts[index].method = method
                }
              }
            }
          }
        } catch { message = error.localizedDescription }
      },
      submitPassword: { p, keep in
        do { try auth?.submit(p, remember: keep) } catch { message = error.localizedDescription }
      },
      copyKey: {
        Task {
          do {
            if let key = try await core.keyProvider.existingKey()?.authorizedKey {
              HouseClipboard.copy(key)
            } else { message = "No device key exists yet. Use Create Key in Settings." }
          } catch { message = error.localizedDescription }
        }
      },
      cancel: cancelConnection)
  }
  private func demand() {
    core.demand.show(phase == .background ? nil : target?.id, in: scene, draft: draft)
  }
  private func cancelConnection() {
    sheet = nil
    requestedConnection = false
    editing = nil
    draft = nil
    selected = nil
    message = ""
    demand()
  }
  private func editUsername(_ profile: Profile) {
    let endpoint = HostEndpoint(profile)
    cancelConnection()
    query = endpoint.address
    editing = endpoint
    sheet = .connection
  }
  private func prepare() {
    do {
      let endpoint = try HostEndpoint(query)
      message = ""
      if let account = endpoint.account {
        connect(endpoint, account: account)
      } else {
        let matches = profiles.value.hosts.filter(endpoint.matches)
        editing = matches.count == 1 ? HostEndpoint(matches[0], folder: endpoint.folder) : endpoint
        sheet = .connection
      }
    } catch { message = error.localizedDescription }
  }
  private func connect(_ endpoint: HostEndpoint, account: String) {
    guard HostEndpoint.validUsername(account) else { return }
    editing = nil
    message = ""
    requestedConnection = true
    sheet = .connection
    if let saved = profiles.value.hosts.first(where: { endpoint.matches($0) && $0.account == account }) {
      select(saved)
    } else {
      selected = nil
      draft = Profile(host: endpoint.host, account: account, port: endpoint.port)
    }
    initialRoute = endpoint.folder.map(Route.folder)
  }
  private func retry(_ profile: Profile) {
    message = ""
    do { try core.retry(profile.id) } catch { message = error.localizedDescription }
  }
  private func select(_ profile: Profile) {
    do {
      try profiles.update { $0.lastHost = profile.id }
      message = ""
      initialRoute = nil
      requestedConnection = true
      if case .failed = states.values[profile.id] { try core.retry(profile.id) }
      selected = profile
      if states.values[profile.id] == .connected {
        requestedConnection = false
        if sheet == .connection { sheet = nil }
      }
    } catch {
      requestedConnection = false
      sheet = nil
      message = error.localizedDescription
    }
  }
}

private struct AuthPortView<Content: View>: View {
  @ObservedObject var port: ServicePort<SignIn>
  let content: (SignIn?) -> Content
  var body: some View {
    if let auth = port.value { ObservedAuth(auth: auth, content: content) } else { content(nil) }
  }
}
private struct ObservedAuth<Content: View>: View {
  @ObservedObject var auth: SignIn
  let content: (SignIn?) -> Content
  var body: some View { content(auth) }
}

struct HostRow: View {
  let profile: Profile
  let state: HostState
  let lastVisit: Visit?
  var edit: (() -> Void)? = nil
  let choose: () -> Void
  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 6) {
        Button(action: choose) {
          HStack(spacing: 12) {
            StatusMark(state: state)
            VStack(alignment: .leading, spacing: 3) {
              Text(HostEndpoint(profile).address).mobileFont(17, .semibold)
                .lineLimit(1).truncationMode(.middle)
              Text(profile.account + " · " + (lastVisit?.title ?? state.label))
                .secondaryText().lineLimit(2)
            }.frame(maxWidth: .infinity, alignment: .leading)
            if case .failed = state {
              Text("Retry").mobileFont(15, .medium).foregroundStyle(MobileAccent.link)
            } else if edit == nil {
              Glyph("chevron.right").font(.caption).foregroundStyle(HouseColor.faint)
            }
          }.frame(minHeight: 68).contentShape(Rectangle())
        }.buttonStyle(.plain)
        if let edit {
          IconButton(label: "Edit username", symbol: "pencil", circle: false, action: edit)
            .accessibilityValue(profile.account + "@" + HostEndpoint(profile).address)
        }
      }
    }
  }
}
