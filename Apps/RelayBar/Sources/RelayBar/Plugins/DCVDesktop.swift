import AppKit
import Composition
import Network
import ServerViewers
import Observation
import ReaderKit
import SwiftUI

/// DCV clients own authentication and display. Only validated endpoint data crosses the app boundary.
struct DCVAddress: Equatable {
    let host: String
    let port: UInt16
    let session: String

    var display: String { "\(host):\(port)" + (session.isEmpty ? "" : "#\(session)") }

    enum Client: String, CaseIterable {
        case browser = "Web browser"
        case native = "DCV client"
    }

    func url(for client: Client) -> URL? {
        var parts = URLComponents()
        parts.scheme = client == .native ? "dcv" : "https"
        parts.host = host
        parts.port = Int(port)
        parts.path = "/"
        if !session.isEmpty { parts.fragment = session }
        return parts.url
    }

    /// A bare address uses DCV's port. Preserve the implicit port of a pasted HTTPS link.
    init?(_ text: String) {
        let input = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty, input.utf8.count <= 512,
              input.utf8.allSatisfy({ $0 > 32 && $0 < 127 }),
              !input.contains("%"), !input.contains("\\") else { return nil }
        let raw = input.contains("://") ? input : "dcv://" + input
        guard let parts = URLComponents(string: raw),
              let scheme = parts.scheme?.lowercased(), scheme == "dcv" || scheme == "https",
              parts.user == nil, parts.password == nil, parts.query == nil,
              parts.path.isEmpty || parts.path == "/", let name = parts.host?.lowercased(),
              Self.validHost(name), Self.validSession(parts.fragment ?? "") else { return nil }
        // URLComponents reports nil for both an omitted port and a number that overflows Int.
        let authority = raw.dropFirst(scheme.count + 3).prefix { $0 != "/" && $0 != "#" }
        let suffix = authority.dropFirst(name.count)
        if suffix.isEmpty {
            port = scheme == "https" ? 443 : 8443
        } else {
            guard suffix.first == ":", suffix.dropFirst().allSatisfy(\.isNumber),
                  let explicit = UInt16(suffix.dropFirst()), explicit > 0 else { return nil }
            port = explicit
        }
        host = name
        session = parts.fragment ?? ""
    }

    private static func validHost(_ name: String) -> Bool {
        if name.hasPrefix("["), name.hasSuffix("]") {
            return IPv6Address(String(name.dropFirst().dropLast())) != nil
        }
        guard !name.isEmpty, name.utf8.count <= 253 else { return false }
        if name.allSatisfy({ $0.isNumber || $0 == "." }) { return IPv4Address(name) != nil }
        return name.split(separator: ".", omittingEmptySubsequences: false).allSatisfy { label in
            (1...63).contains(label.count) && label.first != "-" && label.last != "-"
                && label.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
        }
    }

    static func validSession(_ id: String) -> Bool {
        id.utf8.count <= 128 && id.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || "-._~".contains($0)) }
    }

    init?(rule: ForwardingRule, session: String) {
        guard case .hostPort(let address, let number) = rule.viewerEndpoint,
              Self.validSession(session) else { return nil }
        host = address == .ipv6(.loopback) ? "[::1]" : "127.0.0.1"
        port = number.rawValue
        self.session = session
    }
}

@MainActor @Observable
final class DCVLauncher {
    typealias Route = ScreenRoute
    private static let key = "dcv.savedAddresses.v1"
    fileprivate let defaults: UserDefaults
    private let open: @MainActor (URL) -> Bool
    var name = ""
    var editing = true
    var original: String?
    var names: [String: String]
    var address = "" { didSet { failure = nil } }
    var session = "" { didSet { failure = nil } }
    var route: Route? { didSet { failure = nil } }
    var viaSSH = false { didSet { failure = nil } }
    var client: DCVAddress.Client { didSet { failure = nil } }
    private(set) var saved: [String]
    private(set) var failure: String?

    init(defaults: UserDefaults, nativeAvailable: Bool, route: Route? = nil, open: @escaping @MainActor (URL) -> Bool) {
        self.defaults = defaults
        self.open = open
        names = defaults.dictionary(forKey: "screen.dcv.labels") as? [String: String] ?? [:]
        self.route = route
        viaSSH = route != nil
        client = nativeAvailable ? .native : .browser
        var seen: Set<String> = []
        saved = (defaults.stringArray(forKey: Self.key) ?? []).compactMap { DCVAddress($0)?.display }
            .filter { seen.insert($0).inserted }
    }

    func toggleSaved(_ address: DCVAddress) {
        let value = address.display
        if saved.contains(value) {
            saved.removeAll { $0 == value }
            names[value] = nil
            defaults.set(names, forKey: "screen.dcv.labels")
        } else { saved.insert(value, at: 0) }
        defaults.set(saved, forKey: Self.key)
    }

    /// Never resolve a stale selection by local port alone. Another rule could have reused it.
    func currentRoute(in store: TunnelStore) -> Route? {
        guard let route, let current = store.tunnels.first(where: { $0.id == route.tunnel.id }),
              store.phase(for: current) == .running, current.sshHost == route.tunnel.sshHost,
              current.additionalArguments == route.tunnel.additionalArguments, current.rules.contains(route.rule)
        else { return nil }
        return route
    }

    func target(in store: TunnelStore) -> DCVAddress? {
        guard viaSSH else { return DCVAddress(address) }
        guard let route = currentRoute(in: store) else { return nil }
        return DCVAddress(rule: route.rule, session: session)
    }

    @discardableResult
    func launch(in store: TunnelStore) -> Bool {
        guard let target = target(in: store), let url = target.url(for: client) else {
            failure = viaSSH ? "Choose a running tunnel and check the session ID." : "Check the DCV address."
            return false
        }
        guard open(url) else {
            failure = client == .native
                ? "Couldn’t open the Amazon DCV client. Install it or choose Web browser."
                : "Couldn’t open your browser. Check your default browser and try again."
            return false
        }
        failure = nil
        return true
    }
}

extension Plugin {
    static let dcv = Plugin(builtIn: "dcv", parts: [
        ScreenProvider(id: "dcv", title: "Amazon DCV", symbol: "cloud", action: "Open in Amazon DCV…") { context in
            let available = URL(string: "dcv://localhost/").flatMap {
                NSWorkspace.shared.urlForApplication(toOpen: $0)
            } != nil
            return DCVDesktops(store: context.store, launcher: DCVLauncher(
                defaults: context.defaults, nativeAvailable: available, open: context.openURL))
        }
    ])
}

@MainActor
final class DCVDesktops: ScreenSource {
    let store: TunnelStore
    let launcher: DCVLauncher

    init(store: TunnelStore, launcher: DCVLauncher) {
        self.store = store
        self.launcher = launcher
    }

    var desktops: [ScreenDesktop] {
        launcher.saved.map {
            ScreenDesktop(id: $0, name: launcher.names[$0] ?? $0, subtitle: "Amazon DCV", address: $0,
                          symbol: "cloud", tint: .orange)
        }
    }

    var isNew: Bool { launcher.editing && launcher.original == nil }
    var selectedID: String? { launcher.viaSSH || launcher.editing ? nil : launcher.original }

    func select(_ target: ScreenTarget) {
        switch target {
        case .new:
            launcher.original = nil
            launcher.route = nil
            launcher.address = ""
            launcher.viaSSH = false
        case .saved(let key):
            guard launcher.saved.contains(key) else { return }
            launcher.original = key
            launcher.address = key
            launcher.viaSSH = false
        case .forward(let route):
            launcher.route = route
            launcher.address = ""
            launcher.original = nil
            launcher.viaSSH = true
        }
        launcher.name = launcher.names[launcher.address] ?? ""
        launcher.session = ""
        launcher.editing = launcher.original == nil
    }

    func detail() -> AnyView {
        AnyView(DCVDesktopView(launcher: launcher, store: store))
    }
}

private struct DCVDesktopView: View {
    @Bindable var launcher: DCVLauncher
    @ObservedObject var store: TunnelStore

    var body: some View {
        VStack(spacing: 0) {
            if !launcher.editing {
                HStack {
                    Label("Amazon DCV", systemImage: "cloud").font(.callout).foregroundStyle(.secondary)
                    Spacer()
                    Button("Edit", systemImage: "square.and.pencil") { launcher.editing = true }.buttonStyle(.borderless)
                }.padding(18)
            }
            GeometryReader { area in
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        if launcher.editing {
                            Text(launcher.original == nil ? (launcher.viaSSH ? "Amazon DCV" : "Add Desktop") : "Edit Desktop").font(.title2.bold())
                            Picker("Connection", selection: $launcher.viaSSH) {
                                Text("Direct address").tag(false)
                                Text("SSH tunnel").tag(true)
                            }.pickerStyle(.segmented).labelsHidden()
                            if launcher.viaSSH { tunnel } else { direct }
                        } else if let address = DCVAddress(launcher.address) {
                            DesktopHeading(name: launcher.names[address.display] ?? address.host,
                                           address: address.display, tint: .orange).frame(maxWidth: .infinity)
                        }
                        GroupBox {
                            HStack {
                                Text("Open in")
                                Spacer()
                                Picker("Open in", selection: $launcher.client) {
                                    ForEach(DCVAddress.Client.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                                }.labelsHidden().pickerStyle(.segmented).fixedSize()
                            }.padding(7)
                        }
                        if let failure = launcher.failure {
                            Label(failure, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
                        }
                        HStack {
                            if launcher.editing && !launcher.viaSSH {
                                Button("Save", action: save).disabled(DCVAddress(launcher.address) == nil)
                            } else {
                                Text("Sign in through the client").font(.callout).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Open") { launcher.launch(in: store) }
                                .accessibilityLabel("Open desktop")
                                .controlSize(.large).keyboardShortcut(.defaultAction)
                                .disabled(launcher.target(in: store) == nil)
                        }
                    }
                    .frame(maxWidth: 350).padding(20).frame(maxWidth: .infinity, minHeight: area.size.height)
                }
            }
        }
    }

    private func save() {
        guard let parsed = DCVAddress(launcher.address) else { return }
        if let original = launcher.original, original != parsed.display,
           let old = DCVAddress(original), launcher.saved.contains(original) { launcher.toggleSaved(old) }
        if !launcher.saved.contains(parsed.display) { launcher.toggleSaved(parsed) }
        let name = launcher.name.trimmingCharacters(in: .whitespacesAndNewlines)
        launcher.names[parsed.display] = name.isEmpty ? nil : name
        launcher.defaults.set(launcher.names, forKey: "screen.dcv.labels")
        launcher.address = parsed.display
        launcher.original = parsed.display
        launcher.editing = false
    }

    @ViewBuilder private var direct: some View {
        GroupBox {
            VStack(spacing: 10) {
                LabeledContent("Name") { TextField("Optional", text: $launcher.name) }
                Divider()
                LabeledContent("Address") {
                    TextField("gpu.example.com:8443#studio", text: $launcher.address)
                        .accessibilityLabel("DCV address")
                }
            }.textFieldStyle(.plain).multilineTextAlignment(.trailing).padding(8)
        }
        if !launcher.address.isEmpty && DCVAddress(launcher.address) == nil {
            Text("Use a host, optional port and #session. Omit credentials, queries and paths.")
                .font(.callout).foregroundStyle(.red)
        } else {
            Text("The default port is 8443. Append #session to choose a desktop.")
                .foregroundStyle(.secondary).font(.callout)
        }
        if let original = launcher.original, let old = DCVAddress(original) {
            HStack {
                Button("Remove", role: .destructive) {
                    launcher.toggleSaved(old)
                    launcher.original = nil
                    launcher.name = ""
                    launcher.address = ""
                }
                Spacer()
                Button("Cancel") {
                    launcher.address = original
                    launcher.name = launcher.names[original] ?? ""
                    launcher.editing = false
                }
            }
        }
    }

    @ViewBuilder private var tunnel: some View {
        let routes = ScreenRoute.all(in: store, runningOnly: true)
        if routes.isEmpty {
            Text("Start a local SSH tunnel or use a direct address.").foregroundStyle(.secondary)
        } else {
            Picker("Forward", selection: Binding(
                get: { launcher.currentRoute(in: store)?.id ?? "" },
                set: { id in launcher.route = routes.first { $0.id == id } }
            )) {
                Text("Choose a tunnel").tag("")
                ForEach(routes) { route in Text(route.label).tag(route.id) }
            }
        }
        LabeledContent("Session ID") {
            TextField("Optional", text: $launcher.session).accessibilityLabel("Session ID")
        }
        if !DCVAddress.validSession(launcher.session) {
            Text("Use a session ID without #, spaces or a URL.").foregroundStyle(.red)
        } else if let address = launcher.target(in: store) {
            Text("Opens \(address.display) through SSH. Verify the server certificate before signing in.")
                .font(.callout).foregroundStyle(.secondary)
        } else if launcher.route != nil {
            Text("This forward changed or stopped. Select a running forward again.").foregroundStyle(.red)
        }
    }
}
