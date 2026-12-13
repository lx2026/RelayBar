import Composition
import CompositionFixtures
import Network
import ServerViewers
import SwiftUI
import XCTest
@testable import RelayBar

@MainActor
final class ServerViewerTests: XCTestCase {
    func testTunnelMenuShowsSingleRuleActionsAndGroupsMultipleRoutes() throws {
        let desktop = ForwardingRule.localTCP(port: 5902, destinationHost: "127.0.0.1", destinationPort: 5902)
        let site = ForwardingRule.localTCP(port: 9000, destinationHost: "localhost", destinationPort: 8080)
        let single = try rowMenu(for: [desktop])
        XCTAssertEqual(single.items.prefix(3).map(\.title), ["Open in Browser", "Open VNC", "Copy Local Address"])
        XCTAssertTrue(try XCTUnwrap(single.item(withTitle: "Open VNC")).isEnabled)

        let multiple = try rowMenu(for: [desktop, site])
        XCTAssertNil(multiple.item(withTitle: "Open VNC"))
        XCTAssertNotNil(multiple.item(withTitle: ":5902 → 127.0.0.1:5902")?.submenu)
        XCTAssertNotNil(multiple.item(withTitle: ":9000 → :8080")?.submenu)
    }

    private func rowMenu(for rules: [ForwardingRule]) throws -> NSMenu {
        let suite = UUID().uuidString
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
        let store = TunnelStore(defaults: try XCTUnwrap(UserDefaults(suiteName: suite)))
        let tunnel = Tunnel(name: "Viewer", sshHost: "test", rules: rules)
        store.add(tunnel)
        store.setPreviewPhase(.running, for: tunnel)
        let root = RelayBarRootView().environmentObject(store)
            .environment(\.serverViewerMenu, ServerViewerMenu(viewers: RelayBarComposition.plugins.serverViewers))
        let content = NSHostingView(rootView: root)
        let window = QuietWindow(size: RelayBarPopoverLayout.size, styleMask: [.titled])
        defer { window.orderOut(nil) }
        window.contentView = content
        window.orderInOffscreen()
        window.layoutIfNeeded()

        // Ask AppKit for the row’s actual context menu without opening it or assuming a fixed header height.
        for y in stride(from: content.bounds.height, to: 0, by: -12) {
            let point = NSPoint(x: content.bounds.midX, y: y)
            let event = try XCTUnwrap(NSEvent.mouseEvent(with: .rightMouseDown, location: point,
                modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
                eventNumber: 0, clickCount: 1, pressure: 1))
            var hit = content.hitTest(point)
            while let view = hit {
                if let menu = view.menu(for: event) {
                    menu.update()
                    if menu.item(withTitle: "Edit") != nil { return menu }
                }
                hit = view.superview
            }
        }
        return try XCTUnwrap(nil, "The hosted tunnel row did not return its context menu.")
    }

    func testFooterOpensTheOnlyEligibleRule() async throws {
        let fixture = try HostFixture()
        addTeardownBlock { await fixture.close() }
        await fixture.app.start()
        let store = try XCTUnwrap(fixture.app.store)
        let rule = ForwardingRule.localTCP(port: 5902, destinationHost: "localhost", destinationPort: 5900)
        let tunnel = Tunnel(name: "Desktop", sshHost: "test", rules: [rule])
        store.add(tunnel)
        store.setPreviewPhase(.running, for: tunnel)
        let opened = expectation(description: "Open VNC on the selected loopback forward")
        let menu = ServerViewerMenu(viewers: RelayBarComposition.plugins.serverViewers) { viewer, target, route in
            XCTAssertEqual(viewer.id, "vnc")
            XCTAssertEqual(target.id, tunnel.id)
            XCTAssertEqual(route.id, rule.id)
            opened.fulfill()
        }
        let root = RelayBarRootView().environmentObject(store).environment(\.serverViewerMenu, menu)
        let content = NSHostingView(rootView: root)
        let window = QuietWindow(size: RelayBarPopoverLayout.size, styleMask: [.titled])
        defer { window.orderOut(nil) }
        window.contentView = content
        window.orderInOffscreen()
        window.layoutIfNeeded()
        window.displayIfNeeded()
        // The VNC shortcut is between Remote Files and Quit. Deliver both
        // events only to this offscreen window, in window coordinates.
        let point = NSPoint(x: content.bounds.midX, y: RelayBarPopoverLayout.footerHeight / 2)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = try XCTUnwrap(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0))
            window.sendEvent(event)
        }
        await fulfillment(of: [opened], timeout: 1)
    }

    func testMultipleRulesShowTheirActualRoutes() {
        let desktop = ForwardingRule.localTCP(port: 5902, destinationHost: "127.0.0.1", destinationPort: 5902)
        XCTAssertEqual(desktop.menuTitle(runtimePort: nil, name: nil), ":5902 → 127.0.0.1:5902")
        let site = ForwardingRule.localTCP(port: 9000, destinationHost: "localhost", destinationPort: 8080)
        XCTAssertEqual(site.menuTitle(runtimePort: nil, name: "Notebook"), "Notebook · :9000 → :8080")
        var remote = site
        remote.kind = .remote
        remote.listen = .tcp(port: 0)
        XCTAssertEqual(remote.menuTitle(runtimePort: 4567, name: nil), ":4567 ⇠ :8080")
    }

    func testOnlyLocalLoopbackRulesOfferAStream() async throws {
        var rule = ForwardingRule.localTCP(port: 5901, destinationHost: "localhost", destinationPort: 5900)
        XCTAssertEqual(rule.viewerConnection(host: "test")?.fixedPort, 5901)
        rule.listen = .tcp(bindAddress: "::1", port: 5901)
        XCTAssertNotNil(rule.viewerEndpoint)
        rule.listen = .tcp(bindAddress: "0.0.0.0", port: 5901)
        XCTAssertNil(rule.viewerEndpoint)
        rule.listen = .tcp(port: 5901)
        rule.kind = .remote
        XCTAssertNil(rule.viewerEndpoint)
        rule.kind = .local
        rule.listen = .unix(path: "/tmp/viewer")
        XCTAssertNil(rule.viewerEndpoint)
    }

    func testForwardedSocketExchangesBytesAndClosesWhenCancelled() async throws {
        let params = NWParameters.tcp
        params.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: .any)
        let listener = try NWListener(using: params)
        defer { listener.cancel() }
        let closed = expectation(description: "the borrowed socket closed")
        listener.newConnectionHandler = { socket in
            socket.start(queue: .global())
            socket.receive(minimumIncompleteLength: 4, maximumLength: 4) { bytes, _, _, _ in
                XCTAssertEqual(bytes, Data("ping".utf8))
                socket.send(content: Data("pong".utf8), completion: .contentProcessed { _ in
                    socket.receive(minimumIncompleteLength: 1, maximumLength: 1) { _, _, _, _ in
                        socket.cancel()
                        closed.fulfill()
                    }
                })
            }
        }
        let ready = expectation(description: "the loopback listener bound")
        listener.stateUpdateHandler = { state in if case .ready = state { ready.fulfill() } }
        listener.start(queue: .global())
        await fulfillment(of: [ready], timeout: 5)
        let port = try XCTUnwrap(listener.port).rawValue
        let rule = ForwardingRule.localTCP(port: Int(port), destinationHost: "localhost", destinationPort: 5900)
        let connection = try XCTUnwrap(rule.viewerConnection(host: "fixture"))
        let received = expectation(description: "the plugin received the reply")
        let reader = Task {
            try await connection.open(port) { stream in
                try await stream.write(Data("ping".utf8))
                var reply = Data()
                while reply.count < 4, let part = try await stream.read() { reply += part }
                XCTAssertEqual(reply, Data("pong".utf8))
                received.fulfill()
                _ = try await stream.read()
            }
        }
        await fulfillment(of: [received], timeout: 5)
        reader.cancel()
        await fulfillment(of: [closed], timeout: 5)
        _ = await reader.result
    }

    func testAlternateViewerUsesTheSameWindowAndStopsWithItsTunnel() async throws {
        let fixture = try HostFixture()
        addTeardownBlock { await fixture.close() }
        await fixture.app.start()
        let store = try XCTUnwrap(fixture.app.store)
        let rule = ForwardingRule.localTCP(port: 5901, destinationHost: "localhost", destinationPort: 5900)
        let tunnel = Tunnel(name: "Viewer", sshHost: "test", rules: [rule])
        store.add(tunnel)
        let extra = Plugin(builtIn: "sample", parts: [
            ServerViewer(id: "sample", title: "Sample", symbol: "display") { connection in
                XCTAssertEqual(connection.fixedPort, 5901)
                return AnyView(Text(connection.host))
            }
        ])
        let viewers = (RelayBarComposition.plugins + [extra]).serverViewers
        let sample = try XCTUnwrap(viewers.first { $0.id == "sample" })
        let vnc = try XCTUnwrap(viewers.first { $0.id == "vnc" })
        let windows = fixture.app.serverViewerWindow
        let shell = fixture.shell.makeShell()
        windows.show(sample, tunnel: tunnel, rule: rule, store: store, shell: shell)
        XCTAssertNil(windows.window)
        XCTAssertTrue(ServerViewerShortcut.destinations(store).isEmpty)
        store.setPreviewPhase(.running, for: tunnel)
        XCTAssertEqual(ServerViewerShortcut.destinations(store).map(\.rule), [rule])
        windows.show(sample, tunnel: tunnel, rule: rule, store: store, shell: shell)
        XCTAssertEqual(windows.window?.title, "Sample — Viewer")
        windows.window?.close()
        XCTAssertEqual(store.phase(for: tunnel), .running)
        windows.show(vnc, tunnel: tunnel, rule: rule, store: store, shell: shell)
        XCTAssertEqual(windows.window?.title, "VNC — Viewer")
        let current = try XCTUnwrap(windows.window)
        windows.show(vnc, tunnel: tunnel, rule: rule, store: store, shell: shell)
        XCTAssertTrue(windows.window === current)
        let web = ForwardingRule.localTCP(port: 8001, destinationHost: "localhost", destinationPort: 8000)
        let other = Tunnel(name: "Web", sshHost: "second", rules: [web, .init(kind: .remoteDynamic, listen: .tcp(port: 9999))])
        store.add(other)
        store.setPreviewPhase(.running, for: other)
        let choices = ServerViewerShortcut.destinations(store)
        XCTAssertEqual(Set(choices.map(\.rule)), Set([rule, web]))
        XCTAssertTrue(choices.contains { $0.label.contains("second") && $0.label.contains("8001") })
        store.setPreviewPhase(.stopped, for: tunnel)
        XCTAssertNil(windows.window)
    }
}
