import AppKit
import Composition
import ServerViewers
import XCTest
@testable import RelayBar

@MainActor
final class ScreenWindowTests: XCTestCase {
    func testFilesAndScreenKeepSeparateWindowsAndRestoreScreenDraft() async throws {
        let fixture = try HostFixture()
        defer { fixture.app.screenWindow.window?.close() }
        addTeardownBlock { await fixture.close() }
        let app = fixture.app
        await app.start()
        app.showScreen(provider: "dcv")
        let screen = try XCTUnwrap(app.screenWindow.window)
        let model = try XCTUnwrap(app.screenWindow.workspace)
        XCTAssertTrue(screen.styleMask.contains([.resizable, .miniaturizable, .closable]))
        XCTAssertFalse(screen.hidesOnDeactivate)
        XCTAssertEqual(app.mainMenu?.isScreenMenu, true)
        let form = try XCTUnwrap((model.source as? DCVDesktops)?.launcher)
        model.query = "studio"
        form.name = "Work"
        form.address = "studio.example.com#draft"
        await app.openReaderNow()
        let files = try XCTUnwrap(app.readerWindow.window)
        XCTAssertFalse(files === screen)
        XCTAssertEqual(app.mainMenu?.isScreenMenu, false)
        files.close()
        XCTAssertEqual(fixture.shell.policies, [.regular])
        XCTAssertEqual(app.mainMenu?.isScreenMenu, true)
        app.reopen()
        app.showScreen()
        XCTAssertTrue(app.screenWindow.window === screen)
        XCTAssertTrue(app.screenWindow.workspace === model)
        XCTAssertEqual(model.query, "studio")
        XCTAssertEqual(form.name, "Work")
        XCTAssertEqual(form.address, "studio.example.com#draft")
        XCTAssertEqual(fixture.shell.windowsMade, 2)
        screen.close()
        XCTAssertEqual(fixture.shell.policies, [.regular, .accessory])
        XCTAssertNil(app.screenWindow.workspace)
        XCTAssertNil(app.mainMenu)
    }

    func testScreenKeepsTheActualMacUsernameFieldWhileUsingFiles() async throws {
        let tunnel = Tunnel(name: "Mac", localPort: 15901, destinationHost: "localhost",
                            destinationPort: 5900, sshHost: "test@studio.invalid")
        let fixture = try HostFixture(profiles: [tunnel])
        addTeardownBlock { await fixture.close() }
        let app = fixture.app
        await app.start()
        app.showScreen()
        let screen = try XCTUnwrap(app.screenWindow.window)
        let model = try XCTUnwrap(app.screenWindow.workspace)
        let selected = try XCTUnwrap(model.source.selectedID)
        screen.layoutIfNeeded()
        screen.displayIfNeeded()
        try await Task.sleep(for: .milliseconds(150))
        func usernameField(_ view: NSView) -> NSTextField? {
            if let field = view as? NSTextField, field.stringValue == "test" { return field }
            return view.subviews.lazy.compactMap(usernameField).first
        }
        let field = try XCTUnwrap(usernameField(try XCTUnwrap(screen.contentView)))
        XCTAssertTrue(screen.makeFirstResponder(field))
        let editor = try XCTUnwrap(field.currentEditor() as? NSTextView)
        editor.selectAll(nil)
        editor.insertText("different-user", replacementRange: NSRange(location: NSNotFound, length: 0))
        screen.makeFirstResponder(nil)
        model.query = "studio"
        await app.openReaderNow()
        app.showScreen()
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertTrue(field.window === screen)
        XCTAssertEqual(field.stringValue, "different-user")
        XCTAssertEqual(model.query, "studio")
        XCTAssertEqual(model.source.selectedID, selected)
        XCTAssertEqual(app.store?.phase(for: tunnel), .stopped)
    }

    func testScreenClosesWhileFilesIsStillOpen() async throws {
        let fixture = try HostFixture()
        addTeardownBlock { await fixture.close() }
        let app = fixture.app
        await app.start()
        await app.openReaderNow()
        app.showScreen()
        XCTAssertEqual(app.mainMenu?.isScreenMenu, true)
        app.screenWindow.window?.close()
        XCTAssertEqual(app.mainMenu?.isScreenMenu, false)
        XCTAssertNotNil(app.readerWindow.window)
        XCTAssertEqual(fixture.shell.policies, [.regular])
    }

    func testProvidersMountIndependentlyAndKeepSavedAddresses() async throws {
        let fixture = try HostFixture()
        addTeardownBlock { await fixture.close() }
        let app = fixture.app
        await app.start()
        let store = try XCTUnwrap(app.store)
        let context = ScreenContext(store: store, defaults: app.environment.defaults, openURL: { _ in
            XCTFail("Navigation must never launch a client")
            return false
        })
        XCTAssertNil(ScreenWorkspace(providers: [], context: context))
        XCTAssertNil(ScreenWorkspace(providers: [Plugin.dcv, Plugin.dcv].screenProviders, context: context))
        let dcv = try XCTUnwrap(ScreenWorkspace(providers: [Plugin.dcv].screenProviders, context: context))
        XCTAssertEqual(dcv.selection.id, "dcv")
        XCTAssertTrue(dcv.source.isNew)
        let remote = try XCTUnwrap(dcv.source as? DCVDesktops)
        remote.launcher.toggleSaved(try XCTUnwrap(DCVAddress("render.example.org#work")))
        let streams = try XCTUnwrap(ScreenWorkspace(providers: [Plugin.vnc].screenProviders, context: context))
        XCTAssertEqual(streams.selection.id, "vnc")
        XCTAssertTrue(streams.source.desktops.isEmpty)
        let restored = try XCTUnwrap(ScreenWorkspace(providers: app.screenProviders, context: context))
        XCTAssertEqual(restored.source.selectedID, "render.example.org:8443#work")
        let original = restored.source
        restored.select("unknown", .new)
        XCTAssertTrue(restored.source === original)
        restored.inSession = true
        restored.select("vnc", .new)
        XCTAssertTrue(restored.source === original)
        restored.inSession = false
        restored.query = "RENDER"
        XCTAssertTrue(restored.matches(try XCTUnwrap(restored.source.desktops.first)))
        restored.query = "unmatched"
        XCTAssertFalse(restored.matches(try XCTUnwrap(restored.source.desktops.first)))
        XCTAssertEqual(restored.source.selectedID, "render.example.org:8443#work")
    }

    func testAddDesktopSwitchesProvidersAndOpensOnlyOnRequest() async throws {
        let tunnel = Tunnel(name: "Studio", localPort: 15901, destinationHost: "localhost",
                            destinationPort: 5900, sshHost: "studio.invalid")
        let fixture = try HostFixture(profiles: [tunnel])
        addTeardownBlock { await fixture.close() }
        let app = fixture.app
        await app.start()
        var requests: [URL] = []
        app.screenWindow.openURL = { requests.append($0); return true }
        app.showScreen()
        let screen = try XCTUnwrap(app.screenWindow.window)
        let model = try XCTUnwrap(app.screenWindow.workspace)
        _ = NSApp.perform(NSSelectorFromString("accessibilitySetValue:forAttribute:"), with: NSNumber(value: true),
                          with: "AXEnhancedUserInterface")
        func click(_ label: String) async throws {
            // Wait for the field and its final position after the provider changes.
            try await assertEventually(seconds: 2, label) {
                screen.layoutIfNeeded()
                screen.displayIfNeeded()
                return InterfaceCheckDriver.elementFrame(labelled: label, in: screen) != nil
            }
            try await Task.sleep(for: .milliseconds(200))
            let frame = try XCTUnwrap(InterfaceCheckDriver.elementFrame(labelled: label, in: screen), label)
            let point = screen.convertPoint(fromScreen: NSPoint(x: frame.midX, y: frame.midY))
            XCTAssertTrue(try XCTUnwrap(screen.contentView).bounds.contains(point))
            for kind in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                let event = try XCTUnwrap(NSEvent.mouseEvent(with: kind, location: point, modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: screen.windowNumber,
                    context: nil, eventNumber: 0, clickCount: 1, pressure: kind == .leftMouseDown ? 1 : 0))
                screen.sendEvent(event)
            }
        }
        try await click("Add Desktop…")
        try await click("Amazon DCV")
        let form = try XCTUnwrap((model.source as? DCVDesktops)?.launcher)
        form.client = .browser
        form.address = "work.example.com:8443#desk"
        form.name = "Work"
        try await click("Save")
        XCTAssertEqual(model.source.selectedID, form.address)
        XCTAssertEqual(model.source.desktops.first?.name, "Work")
        XCTAssertTrue(requests.isEmpty)
        try await click("Open desktop")
        XCTAssertEqual(requests.map(\.absoluteString), ["https://work.example.com:8443/#desk"])
        XCTAssertTrue(app.screenWindow.window === screen)
        XCTAssertEqual(app.store?.phase(for: tunnel), .stopped)
    }

    func testCustomForwardIsOptInAndStaysStopped() async throws {
        let tunnel = Tunnel(name: "Custom", localPort: 15466, destinationHost: "localhost",
                            destinationPort: 14599, sshHost: "mac.invalid")
        let fixture = try HostFixture(profiles: [tunnel])
        addTeardownBlock { await fixture.close() }
        let app = fixture.app
        await app.start()
        let store = try XCTUnwrap(app.store)
        app.showScreen()
        let source = try XCTUnwrap(app.screenWindow.workspace?.source as? ForwardDesktops)
        XCTAssertTrue(source.isNew)
        XCTAssertTrue(source.desktops.isEmpty)
        XCTAssertNil(source.draft)
        source.draft = source.routes.first
        source.name = "Work Mac"
        source.macUser = false
        source.save()
        XCTAssertFalse(source.isNew)
        XCTAssertEqual(source.desktops.map(\.name), ["Work Mac"])
        XCTAssertEqual(store.phase(for: tunnel), .stopped)
        app.screenWindow.window?.close()
        app.showScreen()
        let restored = try XCTUnwrap(app.screenWindow.workspace?.source as? ForwardDesktops)
        XCTAssertEqual(restored.desktops.first?.subtitle, "VNC Password")
        restored.edit(restored.current)
        XCTAssertTrue(restored.canForget)
        restored.forget()
        XCTAssertTrue(restored.desktops.isEmpty)
        XCTAssertTrue(store.tunnels.contains(tunnel))
        XCTAssertEqual(store.phase(for: tunnel), .stopped)
    }
}
