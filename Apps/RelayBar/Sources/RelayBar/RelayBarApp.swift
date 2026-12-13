import AppKit
import ServerViewers
import Composition
import ReaderKit
import HouseStyle
import SwiftUI
import UniformTypeIdentifiers

/// RelayBar's entry point. `--check-remote-files` runs the headless check and never starts the app;
/// `--check-interface` starts a copy of the app and drives it. Any other arguments start the app as before.
@main
@MainActor
enum RelayBarMain {
    static func main() {
        let arguments = CommandLine.arguments
        if arguments.count > 1, arguments[1] == RemoteFilesCheck.flag {
            RemoteFilesCheck.runAndExit(Array(arguments.dropFirst(2)))
        }
        if arguments.count > 1, arguments[1] == InterfaceCheck.flag {
            InterfaceCheck.runAndExit(Array(arguments.dropFirst(2)))
        }
        if arguments.count > 1, arguments[1] == InterfaceCheckDriver.flag {
            InterfaceCheckDriver.configure(Array(arguments.dropFirst(2)), identifier: Bundle.main.bundleIdentifier)
            // The check's pictures are taken with motion off, so none catches a fade half done (Task 119).
            Motion.setting = .off
        }
        RelayBarApp.main()
    }
}

@MainActor
struct RelayBarApp: App {
    @NSApplicationDelegateAdaptor(RelayBarAppDelegate.self) private var appDelegate

    var body: some Scene {
        MenuBarExtra {
            RelayBarMenuContent(composition: appDelegate.composition)
        } label: {
            RelayBarStatusLabel(composition: appDelegate.composition)
        }
        .menuBarExtraStyle(.window)
    }
}

struct RelayBarMenuContent: View {
    @ObservedObject var composition: RelayBarComposition
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        Group {
            if let store = composition.store, composition.login != nil {
                // Remote Files… closes the popover as the file window comes forward.
                RelayBarRootView(onRemoteFiles: { composition.remoteFiles(); dismiss() }, onSettings: composition.showSettings,
                    serviceLabels: composition.serviceLabels?.labels ?? [:]).environmentObject(store)
                    .modifier(KeepAwakeHost(port: composition.runtime.port(KeepAwakeService.self)))
                    .environment(\.serverViewerMenu, ServerViewerMenu(viewers: composition.mountedPlugins.serverViewers) {
                        viewer, tunnel, rule in
                        composition.serverViewerWindow.show(viewer, tunnel: tunnel, rule: rule,
                                                            store: store, shell: composition.environment.shell)
                        dismiss()
                    })
            } else {
                VStack(spacing: 12) {
                    Text(composition.errorMessage ?? "Starting RelayBar…")
                    Button("Retry") { Task { await composition.start() } }
                }.padding().frame(width: RelayBarPopoverLayout.width)
            }
        }
        .onAppear { ScreenEffects.unhideWithoutActivation() }
        .alert("RelayBar", isPresented: Binding(get: { composition.errorMessage != nil }, set: {
            if !$0 { composition.errorMessage = nil }
        })) { Button("OK") { composition.errorMessage = nil } } message: { Text(composition.errorMessage ?? "") }
    }
}

/// The menu bar shows only the Label's icon.
private struct RelayBarStatusLabel: View {
    @ObservedObject var composition: RelayBarComposition
    var body: some View {
        let summary = StatusItemGlyph.Summary(phases: composition.store.map { Array($0.phases.values) } ?? [])
        Label {
            Text(summary.accessibilityLabel)
        } icon: {
            Image(nsImage: StatusItemGlyph.image(for: summary))
        }
    }
}

@MainActor
final class RelayBarAppDelegate: NSObject, NSApplicationDelegate {
    let composition: RelayBarComposition
    private var startup: Task<Void, Never>?
    private var termination: Task<Void, Never>?
    /// AppKit's answer to `.terminateLater`; replaceable so a test can see the one reply without ending its process.
    private let replyToTermination: @MainActor (NSApplication, Bool) -> Void

    override convenience init() {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(Bundle.main.bundleIdentifier ?? "com.lx2026.RelayBar", isDirectory: true)
        let url = folder.appendingPathComponent("preferences.json")
        let storage = ReaderStorage.inApplicationSupport(folder)
        #if DEBUG
        if ProcessInfo.processInfo.arguments.dropFirst().contains("--preview-window") {
            self.init(composition: RelayBarComposition(preferencesURL: nil, readerStorage: .inMemory))
            return
        }
        #endif
        if InterfaceCheckDriver.configuration != nil {
            // The check's copy: the same app, with no update check and no login item change.
            self.init(composition: RelayBarComposition(preferencesURL: url, makeUpdates: { _ in UnavailableUpdateService() },
                                                       loginService: InterfaceCheckLoginItems(), readerStorage: storage))
            return
        }
        self.init(composition: RelayBarComposition(preferencesURL: url, readerStorage: storage))
    }

    init(composition: RelayBarComposition,
         replyToTermination: @escaping @MainActor (NSApplication, Bool) -> Void = { $0.reply(toApplicationShouldTerminate: $1) }) {
        self.composition = composition
        self.replyToTermination = replyToTermination
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        Self.applyReaderAppState()
        startup = Task {
            await composition.start()
            configureDebugPreviewIfNeeded()
            InterfaceCheckDriver.startIfConfigured(composition)
        }
    }

    /// App-wide state the reader needs, set once at launch where it leaves the popover and the tunnels as they are:
    /// the overlay scroller WebKit draws documents with (the popover keeps its own overlay scroller either way), and
    /// a clean folder for the reader's session files.
    static func applyReaderAppState() {
        var arguments = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
        arguments["AppleShowScrollBars"] = "WhenScrolling"
        UserDefaults.standard.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
        RemoteSessionStorage.start()
    }

    /// Opening RelayBar again shows the file window: the open reader comes forward, a closed one opens on its start
    /// page. AppKit's own handling has nothing to add.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        composition.reopen()
        return false
    }

    /// The one quit path. The reader shuts down first, by its own protocol, then RelayBar inside its own deadline,
    /// and AppKit gets one reply.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if composition.prepareForUpdateTermination() { return .terminateCancel }
        if termination == nil {
            termination = Task {
                await startup?.value
                await composition.stop()
                replyToTermination(sender, true)
            }
        }
        return .terminateLater
    }


    #if DEBUG
    private var previewWindow: NSWindow?
    private var tunnelPreviewStore: TunnelStore?
    private var tunnelPreviewDefaultsSuite: String?

    private func configureDebugPreviewIfNeeded() {
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("--preview-dark") {
            NSApplication.shared.appearance = NSAppearance(named: .darkAqua)
        } else if arguments.contains("--preview-light") {
            NSApplication.shared.appearance = NSAppearance(named: .aqua)
        }
        guard arguments.contains("--preview-window") else { return }
        ScreenEffects.setActivationPolicy(.regular)

        let previewStore: TunnelStore
        if arguments.contains("--grouping-preview") {
            let suite = "RelayBar.GroupingPreview.\(UUID().uuidString)"
            let defaults = UserDefaults(suiteName: suite)!
            defaults.removePersistentDomain(forName: suite)
            let store = TunnelStore(defaults: defaults)
            let scenario: String
            if
                let index = arguments.firstIndex(of: "--grouping-preview"),
                arguments.indices.contains(index + 1),
                !arguments[index + 1].hasPrefix("--")
            {
                scenario = arguments[index + 1]
            } else {
                scenario = "mixed"
            }
            let fixtures: [(name: String, group: String?)]
            switch scenario {
            case "empty":
                fixtures = []
            case "all-untagged", "zero-tag":
                fixtures = [
                    ("Hermes Dashboard", nil),
                    ("Virtual Desktop", nil),
                    ("Scratch", nil)
                ]
            case "one-bucket":
                fixtures = [
                    ("Hermes Dashboard", "Work"),
                    ("Virtual Desktop", "Work"),
                    ("Preview Server", "Work")
                ]
            case "all-tagged":
                fixtures = [
                    ("Hermes Dashboard", "Work"),
                    ("Virtual Desktop", "Work"),
                    ("Photos", "Personal")
                ]
            case "long-tag":
                let maximumWidthGroup = "Group "
                    + String(repeating: "🌐", count: 26)
                fixtures = [
                    ("Quarterly Dashboard", maximumWidthGroup),
                    ("Research Preview", maximumWidthGroup)
                ]
            case "many-sections":
                fixtures = [
                    ("Build Monitor", "Engineering"),
                    ("CRM", "Client Work"),
                    ("Photos", "Personal"),
                    ("Research", "Research"),
                    ("Status", "Operations"),
                    ("Preview", "Design")
                ]
            default:
                fixtures = [
                    ("Hermes Dashboard", "Work"),
                    ("Virtual Desktop", "Work"),
                    ("Photos", "Personal"),
                    ("Scratch", nil)
                ]
            }

            for (index, fixture) in fixtures.enumerated() {
                store.add(
                    Tunnel(
                        name: fixture.name,
                        localPort: 8_000 + index,
                        destinationHost: "localhost",
                        destinationPort: 3_000 + index,
                        sshHost: "preview-\(index + 1).example.com",
                        groupTag: fixture.group
                    )
                )
            }
            tunnelPreviewStore = store
            tunnelPreviewDefaultsSuite = suite
            previewStore = store
        } else if arguments.contains("--flexible-forwarding-preview") {
            let suite = "RelayBar.FlexibleForwardingPreview.\(UUID().uuidString)"
            let defaults = UserDefaults(suiteName: suite)!
            defaults.removePersistentDomain(forName: suite)
            let store = TunnelStore(defaults: defaults)
            store.add(
                Tunnel(
                    name: "Development Web",
                    sshHost: "dev@example.com",
                    rules: [
                        .localTCP(
                            bindAddress: "localhost",
                            port: 3_000,
                            destinationHost: "localhost",
                            destinationPort: 3_000
                        )
                    ]
                )
            )
            store.add(
                Tunnel(
                    name: "Web, SOCKS & Preview",
                    sshHost: "bastion.example.com",
                    additionalArguments: ["-p", "2222"],
                    rules: [
                        .localTCP(
                            bindAddress: "localhost",
                            port: 8_080,
                            destinationHost: "web.internal",
                            destinationPort: 80
                        ),
                        ForwardingRule(
                            kind: .localDynamic,
                            listen: .tcp(bindAddress: "localhost", port: 1_080)
                        ),
                        ForwardingRule(
                            kind: .remote,
                            listen: .tcp(bindAddress: "localhost", port: 0),
                            destination: .tcp(host: "localhost", port: 4_321)
                        )
                    ]
                )
            )
            store.add(
                Tunnel(
                    name: "Restricted Reverse SOCKS",
                    sshHost: "gateway.example.com",
                    rules: [
                        ForwardingRule(
                            kind: .remoteDynamic,
                            listen: .tcp(bindAddress: "0.0.0.0", port: 1_081)
                        )
                    ],
                    reverseSOCKSPolicy: .allow([
                        "api.example.com:443",
                        "*.internal:8443"
                    ])
                )
            )
            tunnelPreviewStore = store
            tunnelPreviewDefaultsSuite = suite
            previewStore = store
        } else {
            previewStore = composition.store ?? TunnelStore()
        }

        let rootView = RelayBarRootView()
            .environmentObject(previewStore)
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: RelayBarPopoverLayout.size),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "RelayBar Preview"
        window.contentView = NSHostingView(rootView: rootView)
        window.center()
        ScreenEffects.bringForward(window)
        ScreenEffects.activate(overOtherApps: false)
        previewWindow = window
    }
    #else
    private func configureDebugPreviewIfNeeded() {}
    #endif

    func applicationWillTerminate(_ notification: Notification) {
        RemoteSessionStorage.clear()
        #if DEBUG
        if let tunnelPreviewDefaultsSuite {
            UserDefaults.standard.removePersistentDomain(
                forName: tunnelPreviewDefaultsSuite
            )
        }
        #endif
    }
}
