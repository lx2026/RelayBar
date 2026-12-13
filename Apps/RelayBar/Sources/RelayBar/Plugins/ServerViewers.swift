import AppKit
import Combine
import HouseStyle
import Network
import ReaderKit
import ServerViewers
import SwiftUI

/// The only socket a viewer may open on this Mac is the running rule's loopback listener.
extension ForwardingRule {
    var viewerEndpoint: NWEndpoint? {
        guard kind == .local, listen.kind == .tcp, let tcp = listen.tcp, !tcp.exposesBeyondLoopback,
              let port = UInt16(exactly: tcp.port), port > 0, let service = NWEndpoint.Port(rawValue: port)
        else { return nil }
        let host = SSHForwardingFormat.unbracket(tcp.bindAddress ?? "localhost")
        return .hostPort(host: host == "::1" ? .ipv6(.loopback) : .ipv4(.loopback), port: service)
    }

    func viewerConnection(host: String) -> ServerConnection? {
        guard let endpoint = viewerEndpoint, case .hostPort(_, let port) = endpoint else { return nil }
        return ServerConnection(host: host, fixedPort: port.rawValue) { _, use in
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

struct ServerViewerMenu: Sendable {
    var viewers: [ServerViewer] = []
    var open: @MainActor @Sendable (ServerViewer, Tunnel, ForwardingRule) -> Void = { _, _, _ in }
}

extension EnvironmentValues {
    @Entry var serverViewerMenu = ServerViewerMenu()
}

/// Keep viewer destinations separate from the file library. Only the explicit
/// selection opens a socket. The port alone cannot identify the remote service.
struct ServerViewerShortcut: View {
    @Environment(\.serverViewerMenu) private var menu
    @ObservedObject var store: TunnelStore

    struct Destination: Identifiable {
        let tunnel: Tunnel
        let rule: ForwardingRule
        var id: String { "\(tunnel.id)/\(rule.id)" }
        var label: String {
            "\(tunnel.displayName) · \(tunnel.sshHost) · \(rule.compactDisplaySummary(runtimePort: nil))"
        }
    }

    static func destinations(_ store: TunnelStore) -> [Destination] {
        store.tunnels.filter { store.phase(for: $0) == .running }.flatMap { tunnel in
            tunnel.rules.compactMap { rule in
                rule.viewerEndpoint == nil ? nil : Destination(tunnel: tunnel, rule: rule)
            }
        }
    }

    var body: some View {
        if let first = menu.viewers.first {
            let routes = Self.destinations(store)
            let one = menu.viewers.count == 1
            let title = one ? first.title : "Viewers"
            let label = HStack(spacing: 7) {
                LibraryIcon(one ? first.symbol : "display", size: 16)
                Text(title)
            }
            Group {
                if one, routes.count <= 1 {
                    Button {
                        if let route = routes.first { menu.open(first, route.tunnel, route.rule) }
                    } label: { label }
                } else {
                    Menu {
                        ForEach(menu.viewers) { viewer in
                            ForEach(routes) { route in
                                Button(one ? route.label : "\(viewer.title) · \(route.label)") {
                                    menu.open(viewer, route.tunnel, route.rule)
                                }
                            }
                        }
                    } label: { label }
                    .menuStyle(.button).menuIndicator(.hidden)
                }
            }
            .fixedSize()
            .buttonStyle(PopoverTextButtonStyle())
            .accessibilityLabel("Open " + title)
            .disabled(routes.isEmpty)
            .help(routes.isEmpty ? "Start a local loopback tunnel first" : "Open " + title)
        }
    }
}

/// A viewer borrows its tunnel. Closing the window releases the stream, never the tunnel.
@MainActor
final class ServerViewerWindow: NSObject, NSWindowDelegate {
    private(set) var window: NSWindow?
    private var observation: AnyCancellable?
    private var destination: (viewer: String, tunnel: UUID, rule: UUID)?

    func show(_ viewer: ServerViewer, tunnel: Tunnel, rule: ForwardingRule, store: TunnelStore, shell: AppShell) {
        guard store.phase(for: tunnel) == .running, store.tunnels.contains(tunnel),
              tunnel.rules.contains(rule),
              let connection = rule.viewerConnection(host: tunnel.sshHost)
        else { return }
        if let window, let destination, destination.viewer == viewer.id,
           destination.tunnel == tunnel.id, destination.rule == rule.id {
            if window.isMiniaturized { window.deminiaturize(nil) }
            ScreenEffects.bringForward(window)
            shell.comeForward()
            return
        }
        let window = present(viewer, connection: connection, name: tunnel.displayName, shell: shell)
        destination = (viewer.id, tunnel.id, rule.id)
        observation = store.$phases.combineLatest(store.$tunnels).sink { [weak window] phases, tunnels in
            guard phases[tunnel.id] == .running,
                  let current = tunnels.first(where: { $0.id == tunnel.id }),
                  current.sshHost == tunnel.sshHost, current.additionalArguments == tunnel.additionalArguments,
                  current.rules.contains(rule)
            else { window?.close(); return }
        }
    }

    @discardableResult
    func present(_ viewer: ServerViewer, connection: ServerConnection, name: String, shell: AppShell) -> NSWindow {
        window?.close()
        let window = shell.makeWindow(NSRect(x: 0, y: 0, width: 960, height: 640),
                                      [.titled, .closable, .miniaturizable, .resizable])
        self.window = window
        window.isReleasedWhenClosed = false
        window.title = "\(viewer.title) — \(name)"
        window.delegate = self
        window.contentMinSize = NSSize(width: 350, height: 300)
        window.contentView = NSHostingView(rootView: viewer.render(connection))
        window.center()
        ScreenEffects.bringForward(window)
        shell.comeForward()
        return window
    }

    func windowWillClose(_ notification: Notification) {
        observation = nil
        destination = nil
        window?.contentView = nil
        window = nil
    }
}
