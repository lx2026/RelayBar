import AppKit
import CompositionFixtures
import ServerViewers
import SwiftUI
import XCTest
@testable import RelayBar

@MainActor
final class DCVDesktopTests: XCTestCase {
    func testBrowserAndNativeAddresses() throws {
        for (input, target) in [
            ("gpu.example.com", "gpu.example.com:8443/"),
            (" EC2.example.com:9443#studio-2 ", "ec2.example.com:9443/#studio-2"),
            ("dcv://10.1.2.3:8443/#work", "10.1.2.3:8443/#work"),
            ("https://render.example.org/#console", "render.example.org:443/#console"),
            ("https://[2001:db8::2]:9443/#desktop", "[2001:db8::2]:9443/#desktop")
        ] {
            let address = try XCTUnwrap(DCVAddress(input), input)
            XCTAssertEqual(address.url(for: .browser)?.absoluteString, "https://" + target)
            XCTAssertEqual(address.url(for: .native)?.absoluteString, "dcv://" + target)
            XCTAssertEqual(DCVAddress(address.display), address)
        }
        for input in ["", "a b", "-host", ".host", "x.", "a..b", "server:", "server:0", "host:65536",
                      "server:bad", "dcv://", "http://host", "file:///etc/passwd", "javascript:open()",
                      "user:secret@host", "dcv://name@host", "host/path", "host?authToken=private",
                      "host/#desk#two", "https://host/%40", "host\\outside", "host#/path", "host\nname",
                      "https://wrong:9999999999999999999999", "host#bad%00session", "host#x&authToken=private"] {
            XCTAssertNil(DCVAddress(input), input)
        }
    }

    func testSaveReopenForgetAndRefusal() throws {
        let suite = UUID().uuidString
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let store = TunnelStore(defaults: defaults)
        var urls: [URL] = []
        let model = DCVLauncher(defaults: defaults, nativeAvailable: true) { url in
            urls.append(url)
            return url.scheme == "https"
        }
        model.address = "dcv://host?authToken=private"
        XCTAssertFalse(model.launch(in: store))
        XCTAssertTrue(urls.isEmpty)
        model.address = "gpu.example.org#design"
        let target = try XCTUnwrap(model.target(in: store))
        XCTAssertTrue(model.saved.isEmpty)
        model.toggleSaved(target)
        XCTAssertTrue(urls.isEmpty)
        XCTAssertFalse(model.launch(in: store))
        XCTAssertNotNil(model.failure)
        XCTAssertEqual(model.address, "gpu.example.org#design")
        model.client = .browser
        XCTAssertTrue(model.launch(in: store))
        XCTAssertNil(model.failure)
        XCTAssertEqual(urls.map(\.absoluteString), ["dcv://gpu.example.org:8443/#design", "https://gpu.example.org:8443/#design"])
        let again = DCVLauncher(defaults: defaults, nativeAvailable: false) { _ in false }
        XCTAssertEqual(again.client, .browser)
        XCTAssertEqual(again.saved, [target.display])
        again.toggleSaved(target)
        XCTAssertTrue(DCVLauncher(defaults: defaults, nativeAvailable: false) { _ in false }.saved.isEmpty)
    }

    func testOnlyTheCurrentRunningLoopbackRuleCanLaunch() throws {
        let suite = UUID().uuidString
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let store = TunnelStore(defaults: defaults)
        let rule = ForwardingRule.localTCP(port: 18443, destinationHost: "localhost", destinationPort: 8443)
        var tunnel = Tunnel(name: "Studio", sshHost: "gpu-west", rules: [rule])
        store.add(tunnel)
        var urls: [URL] = []
        let model = DCVLauncher(defaults: defaults, nativeAvailable: true, route: .init(tunnel: tunnel, rule: rule)) {
            urls.append($0)
            return true
        }
        XCTAssertFalse(model.launch(in: store))
        store.setPreviewPhase(.running, for: tunnel)
        model.session = "bad/id"
        XCTAssertFalse(model.launch(in: store))
        model.session = "render"
        XCTAssertTrue(model.launch(in: store))
        store.setPreviewPhase(.stopped, for: tunnel)
        XCTAssertFalse(model.launch(in: store))
        tunnel.sshHost = "another-host"
        store.update(tunnel)
        store.setPreviewPhase(.running, for: tunnel)
        XCTAssertFalse(model.launch(in: store))
        store.setPreviewPhase(.stopped, for: tunnel)
        store.delete(tunnel)
        XCTAssertFalse(model.launch(in: store))
        XCTAssertEqual(urls.map(\.absoluteString), ["dcv://127.0.0.1:18443/#render"])
        XCTAssertTrue(model.saved.isEmpty)
        var other = rule
        other.listen = .tcp(bindAddress: "0.0.0.0", port: 9000)
        XCTAssertNil(DCVAddress(rule: other, session: ""))
        other.listen = .tcp(bindAddress: "::1", port: 9000)
        XCTAssertEqual(DCVAddress(rule: other, session: "")?.url(for: .browser)?.absoluteString, "https://[::1]:9000/")
    }

    func testStoppedDesktopAndGroupedPopover() async throws {
        func profile(_ name: String, _ local: Int, _ remote: Int, _ group: String? = "Apps") -> Tunnel {
            Tunnel(name: name, localPort: local, destinationHost: "127.0.0.1", destinationPort: remote,
                   sshHost: local == 5901 ? "reader@studio-macbook-pro.local" : "compute.local",
                   bindAddress: "127.0.0.1", groupTag: group)
        }
        let mac = profile("Studio MacBook Pro", 5901, 5900)
        let profiles = [profile("Virtual Desktop", 5902, 5902), profile("Dashboard", 9119, 9119),
                        profile("Workspace", 8188, 8188), mac,
                        profile("Compute Dashboard", 11000, 11000, "Compute"), profile("Preview", 4321, 4321, nil)]
        let fixture = try HostFixture(profiles: profiles)
        addTeardownBlock { await fixture.close() }
        await fixture.app.start()
        let store = try XCTUnwrap(fixture.app.store)
        let window = QuietWindow(size: RelayBarPopoverLayout.size, styleMask: [.titled])
        defer { window.orderOut(nil) }
        window.contentView = NSHostingView(rootView: RelayBarMenuContent(composition: fixture.app))
        window.orderInOffscreen()
        window.layoutIfNeeded()
        window.displayIfNeeded()
        _ = NSApp.perform(NSSelectorFromString("accessibilitySetValue:forAttribute:"), with: NSNumber(value: true),
                          with: "AXEnhancedUserInterface")
        try await Task.sleep(for: .milliseconds(150))
        try capture(window, name: "profiles")
        XCTAssertNotNil(InterfaceCheckDriver.elementFrame(labelled: "Settings", in: window))
        XCTAssertNil(InterfaceCheckDriver.elementFrame(labelled: "Open Amazon DCV", in: window))
        var previous: NSRect?
        for name in ["Remote Files…", "Open Screen", "Keep Awake", "Quit RelayBar"] {
            let button = try XCTUnwrap(InterfaceCheckDriver.elementFrame(labelled: name, in: window), name)
            XCTAssertGreaterThan(button.width, 32)
            XCTAssertTrue(window.frame.contains(button))
            if let previous { XCTAssertLessThanOrEqual(previous.maxX, button.minX) }
            previous = button
        }
        let control = try XCTUnwrap(InterfaceCheckDriver.elementFrame(labelled: "Open Screen for Studio MacBook Pro", in: window))
        let point = window.convertPoint(fromScreen: NSPoint(x: control.midX, y: control.midY))
        for kind in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = try XCTUnwrap(NSEvent.mouseEvent(with: kind, location: point,
                modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, eventNumber: 0, clickCount: 1, pressure: kind == .leftMouseDown ? 1 : 0))
            window.sendEvent(event)
        }
        let viewer = try XCTUnwrap(fixture.app.screenWindow.window)
        defer { viewer.close() }
        XCTAssertEqual(viewer.title, "Screen")
        XCTAssertEqual(store.phase(for: mac), .stopped)
        let model = try XCTUnwrap(fixture.app.screenWindow.workspace)
        XCTAssertEqual(model.source.desktops.map(\.name), ["Virtual Desktop", "Studio MacBook Pro"])
        XCTAssertEqual((model.source as? ForwardDesktops)?.current?.tunnel, mac)
        try await Task.sleep(for: .milliseconds(200))
        try capture(viewer, name: "mac-user")
        try await checkCompactSignIn(viewer, name: "mac-user")
        XCTAssertNotNil(InterfaceCheckDriver.elementFrame(labelled: "Mac username", in: viewer))
        XCTAssertNotNil(InterfaceCheckDriver.elementFrame(labelled: "Mac password", in: viewer))
        XCTAssertNotNil(InterfaceCheckDriver.elementFrame(labelled: "Save in Keychain", in: viewer))
        let route = try XCTUnwrap((model.source as? ForwardDesktops)?.current)
        let logins = ScreenLogins(route: route, hostKey: { "fixture" })
        defer { ScreenLogins.remove(for: route) }
        try logins.save(UUID().uuidString, for: ScreenAccount(username: "studio-reader"))
        model.select("dcv", .new)
        try await Task.sleep(for: .milliseconds(100))
        model.select("vnc", .forward(route))
        try await Task.sleep(for: .milliseconds(200))
        try capture(viewer, name: "saved-login")
        try await checkCompactSignIn(viewer, name: "saved-login")
        let fields = InterfaceCheckDriver.views(in: viewer.contentView).compactMap { $0 as? NSTextField }
        XCTAssertTrue(fields.contains { $0.stringValue == "studio-reader" })
        XCTAssertNil(InterfaceCheckDriver.elementFrame(labelled: "Save in Keychain", in: viewer))
        XCTAssertNotNil(InterfaceCheckDriver.elementFrame(labelled: "Forget saved login", in: viewer))
        XCTAssertTrue(ScreenRoute.all(in: store, runningOnly: true).isEmpty)
        XCTAssertEqual(mac.popoverMapping(runtimePorts: [:]), "5901 → 5900")
        XCTAssertEqual(profiles[0].popoverMapping(runtimePorts: [:]), "5902")
        var redirected = mac
        redirected.sshHost = "different.local"
        store.update(redirected)
        XCTAssertNil(try logins.savedAccount(macUser: true))
        XCTAssertTrue(fixture.app.screenWindow.window === viewer)
        XCTAssertNil(model.source.selectedID)
    }

    func testMenuAndDesktopWindow() async throws {
        let rule = ForwardingRule.localTCP(port: 18443, destinationHost: "localhost", destinationPort: 8443)
        let tunnel = Tunnel(name: "Render studio", sshHost: "gpu-west", rules: [rule])
        let fixture = try HostFixture(profiles: [tunnel])
        addTeardownBlock { await fixture.close() }
        await fixture.app.start()
        let store = try XCTUnwrap(fixture.app.store)
        store.setPreviewPhase(.running, for: tunnel)
        let window = QuietWindow(size: RelayBarPopoverLayout.size, styleMask: [.titled])
        defer { window.orderOut(nil) }
        window.contentView = NSHostingView(rootView: RelayBarMenuContent(composition: fixture.app))
        window.orderInOffscreen()
        window.layoutIfNeeded()
        window.displayIfNeeded()
        _ = NSApp.perform(NSSelectorFromString("accessibilitySetValue:forAttribute:"), with: NSNumber(value: true),
                          with: "AXEnhancedUserInterface")
        let control = try XCTUnwrap(InterfaceCheckDriver.elementFrame(labelled: "Open Screen", in: window))
        let point = window.convertPoint(fromScreen: NSPoint(x: control.midX, y: control.midY))
        XCTAssertTrue(try XCTUnwrap(window.contentView).bounds.contains(point))
        try capture(window, name: "menu")
        let desktop = fixture.app.screenWindow
        var requests: [URL] = []
        desktop.openURL = { requests.append($0); return true }
        for kind in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = try XCTUnwrap(NSEvent.mouseEvent(with: kind, location: point,
                modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, eventNumber: 0, clickCount: 1, pressure: kind == .leftMouseDown ? 1 : 0))
            window.sendEvent(event)
        }
        let model = try XCTUnwrap(desktop.workspace)
        XCTAssertTrue(model.source.desktops.isEmpty)
        model.select("dcv", .new)
        let form = try XCTUnwrap((model.source as? DCVDesktops)?.launcher)
        let opened = try XCTUnwrap(desktop.window)
        defer { desktop.window?.close() }
        XCTAssertTrue(requests.isEmpty)
        form.client = .browser
        form.address = "gpu-west.example.com:8443#studio"
        for item in [form.address, "visualize.example.com:8443#research"] {
            form.toggleSaved(try XCTUnwrap(DCVAddress(item)))
        }
        try await Task.sleep(for: .milliseconds(150))
        try capture(opened, name: "addresses")
        model.query = "gpu"
        form.name = "Draft label"
        fixture.app.showScreen()
        XCTAssertEqual(model.query, "gpu")
        XCTAssertEqual(form.name, "Draft label")
        XCTAssertEqual(form.address, "gpu-west.example.com:8443#studio")
        XCTAssertTrue(desktop.window === opened)
        XCTAssertTrue(requests.isEmpty)
        fixture.app.showScreen(provider: "dcv", route: .init(tunnel: tunnel, rule: rule))
        XCTAssertTrue(desktop.window === opened)
        XCTAssertTrue(form.viaSSH)
        form.session = "studio"
        await Task.yield()
        try capture(opened, name: "tunnel")
        XCTAssertTrue(form.launch(in: store))
        XCTAssertEqual(requests.map(\.absoluteString), ["https://127.0.0.1:18443/#studio"])
    }

    private func checkCompactSignIn(_ window: NSWindow, name: String) async throws {
        let original = try XCTUnwrap(window.contentView).bounds.size
        XCTAssertEqual(window.contentMinSize, NSSize(width: 650, height: 460))
        defer { window.setContentSize(original) }
        window.setContentSize(window.contentMinSize)
        try await Task.sleep(for: .milliseconds(150))
        window.layoutIfNeeded()
        window.displayIfNeeded()
        let content = try XCTUnwrap(window.contentView)
        let bounds = window.convertToScreen(content.convert(content.bounds, to: nil))
        for label in ["Mac username", "Mac password", "Connect"] {
            let frame = try XCTUnwrap(InterfaceCheckDriver.elementFrame(labelled: label, in: window), label)
            XCTAssertTrue(bounds.contains(frame), "\(label) must be reachable at the minimum window size")
        }
        if name == "saved-login" {
            XCTAssertNil(InterfaceCheckDriver.elementFrame(labelled: "Update in Keychain", in: window))
            XCTAssertNotNil(InterfaceCheckDriver.elementFrame(labelled: "Forget saved login", in: window))
        }
        try capture(window, name: name + "-compact")
    }

    private func capture(_ window: NSWindow, name: String) throws {
        guard let directory = ProcessInfo.processInfo.environment["DCV_SNAPSHOT_DIR"] else { return }
        let view = try XCTUnwrap(window.contentView)
        for (label, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            window.appearance = NSAppearance(named: appearance)
            window.layoutIfNeeded()
            view.layoutSubtreeIfNeeded()
            let image = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: image)
            let file = URL(fileURLWithPath: directory).appendingPathComponent("\(name)-\(label).png")
            try XCTUnwrap(image.representation(using: .png, properties: [:])).write(to: file)
        }
    }
}
