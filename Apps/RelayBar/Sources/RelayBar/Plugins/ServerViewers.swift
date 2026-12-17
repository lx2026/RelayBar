import AppKit
import Combine
import Composition
import Observation
import Network
import ReaderKit
import ServerViewers
import SwiftUI

/// The only socket a viewer may open on this Mac is the running rule's loopback listener.
extension ForwardingRule {
    var targetsSSHHost: Bool {
        guard let tcp = destination?.tcp else { return false }
        return ["localhost", "127.0.0.1", "::1"].contains(SSHForwardingFormat.unbracket(tcp.host).lowercased())
    }

    var viewerEndpoint: NWEndpoint? {
        guard kind == .local, listen.kind == .tcp, let tcp = listen.tcp, !tcp.exposesBeyondLoopback,
              let port = UInt16(exactly: tcp.port), port > 0, let service = NWEndpoint.Port(rawValue: port)
        else { return nil }
        let host = SSHForwardingFormat.unbracket(tcp.bindAddress ?? "localhost")
        return .hostPort(host: host == "::1" ? .ipv6(.loopback) : .ipv4(.loopback), port: service)
    }

    func viewerConnection(host: String, startsTunnel: Bool = false,
                          prepare: @escaping @Sendable () async throws -> Void = {}) -> ServerConnection? {
        guard let endpoint = viewerEndpoint, case .hostPort(_, let port) = endpoint else { return nil }
        let username = targetsSSHHost ? host.firstIndex(of: "@").map { String(host[..<$0]) } : nil
        return ServerConnection(host: host, fixedPort: port.rawValue, forwardedTo: destination?.displayText,
                                suggestedUsername: username, startsTunnelOnConnect: startsTunnel) { _, use in
            try await prepare()
            try Task.checkCancellation()
            let tcp = NWProtocolTCP.Options()
            tcp.noDelay = true
            let socket = NWConnection(to: endpoint, using: NWParameters(tls: nil, tcp: tcp))
            socket.stateUpdateHandler = { [weak socket] state in
                if case .waiting = state { socket?.cancel() }
            }
            socket.start(queue: .global(qos: .userInitiated))
            defer { socket.cancel() }
            try await withTaskCancellationHandler {
                try await use(ServerStream(read: {
                    // The writer can finish while a static desktop has a read pending.
                    try await withTaskCancellationHandler {
                        try await withCheckedThrowingContinuation { reply in
                            socket.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { data, _, _, error in
                                if let error { reply.resume(throwing: error) }
                                else { reply.resume(returning: data) }
                            }
                        }
                    } onCancel: { socket.cancel() }
                }, write: { data in
                    try await withCheckedThrowingContinuation { (reply: CheckedContinuation<Void, Error>) in
                        socket.send(content: data, completion: .contentProcessed { error in
                            if let error { reply.resume(throwing: error) }
                            else { reply.resume() }
                        })
                    }
                }))
            } onCancel: { socket.cancel() }
        }
    }
}

struct ScreenRoute: Identifiable, Equatable {
    let tunnel: Tunnel
    let rule: ForwardingRule
    var id: String { "\(tunnel.id)/\(rule.id)" }
    var label: String {
        "\(tunnel.displayName) · \(tunnel.sshHost) · \(rule.compactDisplaySummary(runtimePort: nil))"
    }

    @MainActor static func all(in store: TunnelStore, runningOnly: Bool) -> [Self] {
        store.tunnels.filter { !runningOnly || store.phase(for: $0) == .running }.flatMap { tunnel in
            tunnel.rules.compactMap { $0.viewerEndpoint == nil ? nil : Self(tunnel: tunnel, rule: $0) }
        }
    }

    /// The form can be opened without a running tunnel. Only Connect may request a start.
    /// Check both the saved route and the live phase again before handing out the socket.
    @MainActor static func prepare(_ tunnel: Tunnel, rule: ForwardingRule, store: TunnelStore) async throws {
        try Task.checkCancellation()
        guard store.tunnels.contains(tunnel), tunnel.rules.contains(rule), rule.viewerEndpoint != nil
        else { throw CancellationError() }
        if !store.phase(for: tunnel).isLifecycleActive { store.start(tunnel) }
        // The publisher includes the current value, even for an already active tunnel.
        for await phases in store.$phases.values {
            try Task.checkCancellation()
            guard store.tunnels.contains(tunnel) else { throw CancellationError() }
            switch phases[tunnel.id] ?? .stopped {
            case .running: return
            case .starting, .retrying: continue
            case .stopped, .failed: throw CocoaError(.fileReadUnknown)
            }
        }
        throw CancellationError()
    }
}

extension ServerViewer {
    func suggests(_ rule: ForwardingRule) -> Bool {
        guard rule.viewerEndpoint != nil, let port = rule.destination?.tcp?.port else { return false }
        return desktopPorts?.contains(port) == true
    }
}

extension ScreenProvider {
    static func stream(_ viewer: ServerViewer) -> ScreenProvider {
        ScreenProvider(id: viewer.id, title: viewer.serviceName, symbol: viewer.symbol, action: "Open " + viewer.title,
                       canStart: viewer.startsTunnel, suggests: { viewer.suggests($0) }) {
            ForwardDesktops(viewer: viewer, context: $0)
        }
    }
}

/// The saved rule is the source of truth. Only labels and the choice of login are local to Screen.
@MainActor @Observable
final class ForwardDesktops: ScreenSource {
    let viewer: ServerViewer
    let context: ScreenContext
    var makeLogins: (ScreenRoute, TunnelStore) -> any ScreenLoginStore = { route, store in
        ScreenLogins(route: route, hostKey: { [weak store] in store?.hostKey(for: route.tunnel) })
    }
    private var labels: [String: String]
    private var macUserByRoute: [String: Bool]
    private var labelKey: String { "screen.\(viewer.id).labels" }
    private var loginKey: String { "screen.\(viewer.id).login" }
    private(set) var current: ScreenRoute?
    private(set) var revision = UUID()
    private var observation: AnyCancellable?
    var editing = false
    var isNew = false
    var draft: ScreenRoute?
    var name = ""
    var macUser = true
    var store: TunnelStore { context.store }
    var routes: [ScreenRoute] { ScreenRoute.all(in: store, runningOnly: !viewer.startsTunnel) }
    var selectedID: String? { current?.id }

    init(viewer: ServerViewer, context: ScreenContext) {
        self.viewer = viewer
        self.context = context
        labels = context.defaults.dictionary(forKey: "screen.\(viewer.id).labels") as? [String: String] ?? [:]
        macUserByRoute = context.defaults.dictionary(forKey: "screen.\(viewer.id).login") as? [String: Bool] ?? [:]
    }

    var desktops: [ScreenDesktop] {
        routes.compactMap { item in
            guard labels[item.id] != nil || viewer.suggests(item.rule) else { return nil }
            let mac = macUserByRoute[item.id] ?? true
            let title = labels[item.id].flatMap { $0.isEmpty ? nil : $0 } ?? item.tunnel.displayName
            let login = viewer.hasMacLogin ? (mac ? "Mac User" : "VNC Password") : viewer.serviceName
            let suffix = item.tunnel.rules.count > 1 ? " · \(item.rule.listen.tcp?.port ?? 0)" : ""
            return ScreenDesktop(id: item.id, name: title, subtitle: login + suffix, address: item.label,
                                 symbol: viewer.hasMacLogin && mac ? "laptopcomputer" : viewer.symbol,
                                 tint: mac ? .blue : .purple)
        }
    }

    func select(_ target: ScreenTarget) {
        switch target {
        case .new:
            edit(nil)
        case .saved(let id):
            guard let route = routes.first(where: { $0.id == id }) else { return }
            show(route)
        case .forward(let route):
            guard routes.contains(route) else { return }
            show(route)
        }
    }

    func edit(_ route: ScreenRoute?) {
        let suggested = routes.filter { viewer.suggests($0.rule) }
        draft = route ?? (suggested.count == 1 ? suggested.first : nil)
        name = route.flatMap { labels[$0.id] } ?? ""
        macUser = route.flatMap { macUserByRoute[$0.id] } ?? true
        isNew = route == nil
        editing = true
    }

    var canForget: Bool {
        guard !isNew, let current else { return false }
        return labels[current.id] != nil && !viewer.suggests(current.rule)
    }

    func forget() {
        guard canForget, let current else { return }
        if viewer.hasMacLogin { ScreenLogins.remove(for: current) }
        labels[current.id] = nil
        macUserByRoute[current.id] = nil
        context.defaults.set(labels, forKey: labelKey)
        context.defaults.set(macUserByRoute, forKey: loginKey)
        self.current = nil
        observation = nil
        edit(nil)
    }

    func save() {
        guard let draft, routes.contains(draft) else { return }
        labels[draft.id] = name.trimmingCharacters(in: .whitespacesAndNewlines)
        macUserByRoute[draft.id] = macUser
        context.defaults.set(labels, forKey: labelKey)
        context.defaults.set(macUserByRoute, forKey: loginKey)
        show(draft)
    }

    private func show(_ route: ScreenRoute) {
        guard current != route || editing else { return }
        isNew = false
        editing = false
        current = route
        revision = UUID()
        var running = store.phase(for: route.tunnel) == .running
        observation = store.$phases.combineLatest(store.$tunnels).sink { [weak self] phases, tunnels in
            let live = phases[route.tunnel.id] == .running
            if !tunnels.contains(route.tunnel) || (running && !live) {
                self?.current = nil
                self?.revision = UUID()
                self?.observation = nil
            }
            running = live
        }
    }

    func detail() -> AnyView {
        if editing { return AnyView(ForwardEditor(source: self)) }
        guard let current, store.tunnels.contains(current.tunnel),
              let connection = current.rule.viewerConnection(host: current.tunnel.sshHost,
                  startsTunnel: store.phase(for: current.tunnel) != .running,
                  prepare: { [weak store] in
                      guard let store else { throw CancellationError() }
                      try await ScreenRoute.prepare(current.tunnel, rule: current.rule, store: store)
                  }) else {
            return AnyView(ContentUnavailableView("Choose a desktop", systemImage: "display",
                description: Text("The previous tunnel changed or stopped.")))
        }
        let label = labels[current.id].flatMap { $0.isEmpty ? nil : $0 } ?? current.tunnel.displayName
        let info = ScreenLogin(name: label, macUser: macUserByRoute[current.id] ?? true, chooseLogin: { [weak self] mac in
            guard let self, self.current == current else { return }
            macUserByRoute[current.id] = mac
            context.defaults.set(macUserByRoute, forKey: loginKey)
        }, microphone: { [weak store] user in
            AnyView(ScreenMicButton(host: current.tunnel.sshHost, user: user,
                localToHost: current.rule.targetsSSHHost, socket: { [weak store] in store?.screenSocket(for: current) }))
        }, edit: { [weak self] in self?.edit(current) })
        let loginStore = viewer.hasMacLogin ? makeLogins(current, store) : nil
        return AnyView(viewer.render(connection).environment(\.screenLogin, info)
            .environment(\.screenLoginStore, loginStore).id(revision))
    }
}

private struct ForwardEditor: View {
    @Bindable var source: ForwardDesktops
    @State private var creating = false
    var body: some View {
        let routes = source.routes
        VStack(alignment: .leading, spacing: 16) {
            Text(source.isNew ? "Add Desktop" : "Edit Desktop")
                .font(.title2.bold())
            GroupBox {
                VStack(spacing: 10) {
                    LabeledContent("Name") {
                        TextField(source.draft?.tunnel.displayName ?? "Optional", text: $source.name)
                            .multilineTextAlignment(.trailing).textFieldStyle(.plain)
                    }
                    if source.viewer.hasMacLogin {
                        Divider()
                        HStack {
                            Text("Login")
                            Spacer()
                            Picker("Login", selection: $source.macUser) {
                                Text("Mac User").tag(true)
                                Text("VNC Password").tag(false)
                            }.labelsHidden()
                        }
                    }
                    Divider()
                    Picker("SSH forward", selection: Binding(
                        get: { source.draft.flatMap { routes.contains($0) ? $0.id : nil } ?? "" },
                        set: { id in source.draft = routes.first { $0.id == id } }
                    )) {
                        Text("Choose a forward").tag("")
                        ForEach(routes) { Text($0.label).tag($0.id) }
                    }
                }.padding(8)
            }
            if let route = source.draft, routes.contains(route) {
                Text(route.label).foregroundStyle(.secondary).font(.callout).textSelection(.enabled)
            } else if routes.isEmpty {
                Text("Add a local SSH forward to your desktop. Screen Sharing usually uses port 5900.")
                    .foregroundStyle(.secondary)
            }
            HStack {
                if source.canForget {
                    Button("Remove", role: .destructive, action: source.forget)
                        .help("Remove this shortcut and keep the SSH forward")
                } else {
                    Button("New SSH Forward…") { creating = true }.buttonStyle(.link)
                }
                Spacer()
                if source.current != nil {
                    Button("Cancel") { source.isNew = false; source.editing = false }.keyboardShortcut(.cancelAction)
                }
                Button("Save", action: source.save).keyboardShortcut(.defaultAction)
                    .disabled(source.draft.map { !routes.contains($0) } ?? true)
            }
        }
        .frame(maxWidth: 360).padding(24)
        .sheet(isPresented: $creating) {
            TunnelEditorView(tunnel: nil, availableGroups: source.store.groupNames, onCancel: { creating = false }) { tunnel in
                source.store.add(tunnel)
                source.draft = source.routes.first { $0.tunnel.id == tunnel.id }
                creating = false
            }.frame(width: RelayBarPopoverLayout.width, height: RelayBarPopoverLayout.height)
        }
    }
}
