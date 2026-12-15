import Composition
import CompositionFixtures
import HouseStyle
import IOKit.pwr_mgt
import ServerViewers
import SwiftUI
import XCTest
@testable import RelayBar

@MainActor
final class KeepAwakeTests: XCTestCase {
    private final class Supply {
        var now = ContinuousClock.now
        var connected = true
        var fail = false
        var requests: [KeepAwake.Mode] = []
        var seconds: [TimeInterval] = []
        var released: [UInt32] = []

        @MainActor var power: AwakePower {
            AwakePower(now: { self.now }, onAC: { self.connected }, acquire: { mode, seconds in
                guard !self.fail else { return nil }
                self.requests.append(mode)
                self.seconds.append(seconds)
                return UInt32(self.requests.count)
            }, release: { self.released.append($0) })
        }
    }

    func testClosedLidCommandsCompileWithoutRequestingAuthorization() throws {
        XCTAssertEqual(ClosedLidMode.Change.enable.command, "/usr/bin/pmset -a disablesleep 1")
        XCTAssertEqual(ClosedLidMode.Change.restore.command, "/usr/bin/pmset -a disablesleep 0")
        for change in ClosedLidMode.Change.allCases {
            let script = try XCTUnwrap(NSAppleScript(source: change.script))
            var error: NSDictionary?
            XCTAssertTrue(script.compileAndReturnError(&error), String(describing: error))
            XCTAssertTrue(change.script.contains("with administrator privileges"))
        }
    }

    func testClosedLidModePreservesExternalStateAndIgnoresSessionCleanup() async throws {
        var disabled: Bool? = true
        var requests = [ClosedLidMode.Change]()
        let lid = ClosedLidMode(read: { disabled }, authorize: { requests.append($0); return .finished })
        let supply = Supply()
        let session = KeepAwake(power: supply.power, closedLid: lid)
        XCTAssertEqual(lid.enabled, true)
        session.setACOnly(true)
        session.select(.display)
        supply.now += .seconds(3601)
        session.powerChanged()
        XCTAssertEqual(session.mode, .normal)
        XCTAssertEqual(lid.enabled, true)
        disabled = false
        await lid.confirm(.restore) // changed while being reviewed
        XCTAssertEqual(lid.enabled, false)
        disabled = nil
        await lid.confirm(.enable)
        XCTAssertNil(lid.enabled)
        disabled = true
        lid.refresh()
        session.close()
        await lid.confirm(.restore)
        XCTAssertEqual(lid.enabled, true)
        XCTAssertTrue(requests.isEmpty)
    }

    func testClosedLidModeChecksReadbackAndSerializesApproval() async {
        var disabled = false
        var outcome = ClosedLidMode.Result.cancelled
        var requests = [ClosedLidMode.Change]()
        var lid: ClosedLidMode!
        lid = ClosedLidMode(read: { disabled }, authorize: { change in
            requests.append(change)
            if requests.count == 1 { await lid.confirm(change) }
            return outcome
        })
        defer { lid = nil }
        for result in [ClosedLidMode.Result.cancelled, .failed, .finished] {
            outcome = result
            await lid.confirm(.enable)
            XCTAssertEqual(lid.enabled, false)
            XCTAssertNotNil(lid.message)
            XCTAssertFalse(lid.requesting)
        }
        XCTAssertEqual(requests, [.enable, .enable, .enable])
        disabled = true
        lid.refresh()
        XCTAssertNil(lid.message)
        await lid.confirm(.restore)
        XCTAssertEqual(lid.enabled, true)
        XCTAssertNotNil(lid.message)
    }

    func testModesKeepDeadlineAndAChangedDurationRestartsIt() {
        let supply = Supply(), session = KeepAwake(power: supply.power)
        defer { session.stop() }
        XCTAssertEqual(session.mode, .normal)
        session.setLength(.halfHour)
        XCTAssertTrue(supply.requests.isEmpty)
        session.select(.system)
        let end = session.end
        supply.now += .seconds(120)
        session.select(.display)
        session.select(.display)
        XCTAssertEqual(session.end, end)
        session.setLength(.fifteenMinutes)
        session.setLength(.indefinite)
        XCTAssertNil(session.end)
        session.select(.normal)
        session.stop()
        XCTAssertEqual(supply.requests, [.system, .display, .display, .display])
        XCTAssertEqual(supply.seconds, [1800, 1680, 900, 0])
        XCTAssertEqual(supply.released, [1, 2, 3, 4])
    }

    func testBatteryPausesAndNeverExtendsOrRevivesAnExpiredSession() {
        let supply = Supply(), session = KeepAwake(power: supply.power)
        defer { session.stop() }
        supply.connected = false
        session.setACOnly(true)
        session.select(.display)
        XCTAssertTrue(session.paused)
        XCTAssertTrue(supply.requests.isEmpty)
        supply.now += .seconds(60)
        supply.connected = true
        session.powerChanged()
        session.powerChanged()
        XCTAssertEqual(supply.seconds, [3540])
        XCTAssertFalse(session.paused)
        supply.connected = false
        session.powerChanged()
        XCTAssertTrue(session.paused)
        XCTAssertEqual(supply.released, [1])
        session.setACOnly(false)
        XCTAssertFalse(session.paused)
        session.setACOnly(true)
        XCTAssertTrue(session.paused)
        supply.now += .seconds(3600)
        supply.connected = true
        session.powerChanged()
        XCTAssertEqual(session.mode, .normal)
        XCTAssertEqual(supply.released, [1, 2])
        XCTAssertEqual(supply.requests.count, 2)
        XCTAssertNil(session.end)
    }

    func testFailedReplacementReturnsToNormalAndCanRetry() {
        let supply = Supply(), session = KeepAwake(power: supply.power)
        session.select(.display)
        supply.fail = true
        session.select(.system)
        XCTAssertNotNil(session.error)
        XCTAssertEqual(session.mode, .normal)
        XCTAssertNil(session.end)
        XCTAssertEqual(supply.released, [1])
        supply.fail = false
        session.select(.system)
        XCTAssertNil(session.error)
        session.stop()
        XCTAssertEqual(supply.released, [1, 2])
    }

    func testTimerExpiresWithoutAPowerEvent() async throws {
        let supply = Supply(), session = KeepAwake(power: supply.power)
        // Put the deadline just ahead of the real continuous clock.
        supply.now = .now - .seconds(3599.9)
        session.select(.system)
        let expired = await waitUntil(seconds: 2) { session.mode == .normal }
        XCTAssertTrue(expired, "The session should expire without a power event")
        XCTAssertNil(session.end)
        XCTAssertEqual(supply.released, [1])
    }

    func testNativeAssertionTypeTimerAndRelease() async throws {
        let power = AwakePower.mac
        func properties(_ id: IOPMAssertionID) -> [String: Any]? {
            IOPMAssertionCopyProperties(id)?.takeRetainedValue() as? [String: Any]
        }
        // Per-ID properties can retain the original level even after TurnOff.
        func active(_ type: String) -> Bool? {
            var snapshot: Unmanaged<CFDictionary>?
            guard IOPMCopyAssertionsByProcess(&snapshot) == kIOReturnSuccess,
                  let rows = snapshot?.takeRetainedValue() as? [Int32: [[String: Any]]] else { return nil }
            return (rows[getpid()] ?? []).contains { $0[kIOPMAssertionTypeKey] as? String == type }
        }
        XCTAssertNil(power.acquire(.normal, 0))
        for (mode, type) in [(KeepAwake.Mode.system, kIOPMAssertionTypePreventUserIdleSystemSleep),
                             (.display, kIOPMAssertionTypePreventUserIdleDisplaySleep)] {
            let id = try XCTUnwrap(power.acquire(mode, 2))
            let info = try XCTUnwrap(properties(id))
            XCTAssertEqual(info[kIOPMAssertionTypeKey] as? String, type)
            XCTAssertEqual(info[kIOPMAssertionLevelKey] as? Int, Int(kIOPMAssertionLevelOn))
            XCTAssertEqual(active(type), true)
            let timedOut = await waitUntil(seconds: 5, every: .milliseconds(100)) { active(type) == false }
            power.release(id)
            XCTAssertTrue(timedOut)
            XCTAssertNil(properties(id))
        }
    }

    func testSwitchingThePluginAndQuittingWithdrawTheSession() async throws {
        let fixture = try HostFixture(showsWindows: false)
        addTeardownBlock { await fixture.close() }
        let app = fixture.app
        await app.start()
        let port = app.runtime.port(KeepAwakeService.self)
        let first = try XCTUnwrap(port.value)
        first.setLength(.indefinite)
        first.select(.system)
        XCTAssertEqual(first.mode, .system)
        try await app.setPlugin(RelayPlugins.keepAwake, enabled: false)
        XCTAssertNil(port.value)
        first.select(.display)
        XCTAssertEqual(first.mode, .normal)
        try await app.setPlugin(RelayPlugins.keepAwake, enabled: true)
        let second = try XCTUnwrap(port.value)
        XCTAssertFalse(second === first)
        XCTAssertEqual(second.mode, .normal)
        second.select(.system)
        await app.stop()
        XCTAssertEqual(second.mode, .normal)
        XCTAssertNil(port.value)
    }

    func testFooterAndModeButtonsInTheRealPopover() async throws {
        let fixture = try HostFixture(showsWindows: false)
        addTeardownBlock { await fixture.close() }
        await fixture.app.start()
        let store = try XCTUnwrap(fixture.app.store)
        let supply = Supply()
        var disabled = false
        let lid = ClosedLidMode(read: { disabled }, authorize: { change in
            disabled = change.disablingSleep
            return .finished
        })
        let session = KeepAwake(power: supply.power, closedLid: lid)
        defer { session.stop() }
        let root = RelayBarRootView().environmentObject(store).environment(session)
            .environment(\.screenMenu, ScreenMenu(providers: RelayBarComposition.plugins.screenProviders))
        let content = NSHostingView(rootView: root)
        let window = QuietWindow(size: RelayBarPopoverLayout.size, styleMask: [.titled])
        defer { window.orderOut(nil) }
        window.contentView = content
        window.orderInOffscreen()
        window.layoutIfNeeded()
        window.displayIfNeeded()
        _ = NSApp.perform(NSSelectorFromString("accessibilitySetValue:forAttribute:"), with: NSNumber(value: true),
                          with: "AXEnhancedUserInterface")
        func click(_ label: String) throws {
            let frame = try XCTUnwrap(InterfaceCheckDriver.elementFrame(labelled: label, in: window), label)
            let point = window.convertPoint(fromScreen: NSPoint(x: frame.midX, y: frame.midY))
            XCTAssertTrue(content.bounds.contains(point))
            for kind in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                let event = try XCTUnwrap(NSEvent.mouseEvent(with: kind, location: point,
                    modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                    context: nil, eventNumber: 0, clickCount: 1, pressure: kind == .leftMouseDown ? 1 : 0))
                window.sendEvent(event)
            }
        }
        try click("Keep Awake")
        let panelOpened = await waitUntil(seconds: 2) {
            InterfaceCheckDriver.elementFrame(labelled: "Normal", in: window) != nil
        }
        XCTAssertTrue(panelOpened, "Keep Awake should show its mode buttons")
        try click("Keep System Awake")
        XCTAssertEqual(session.mode, .system)
        try click("Keep System & Display Awake")
        XCTAssertEqual(session.mode, .display)
        try click("Normal")
        XCTAssertEqual(session.mode, .normal)
        XCTAssertEqual(supply.released, [1, 2])
        for (action, expected) in [("Cancel", false), ("Disable Sleep…", true), ("Restore Sleep…", false)] {
            try click("Closed-Lid Mode")
            let actionShown = await waitUntil(seconds: 2) {
                InterfaceCheckDriver.elementFrame(labelled: action, in: window) != nil
            }
            XCTAssertTrue(actionShown, "Expected the \(action) action")
            XCTAssertEqual(disabled, action == "Restore Sleep…")
            try click(action)
            let panelRestored = await waitUntil(seconds: 2) {
                InterfaceCheckDriver.elementFrame(labelled: "Closed-Lid Mode", in: window) != nil && lid.enabled == expected
            }
            XCTAssertTrue(panelRestored, "Expected the mode panel with closed-lid mode enabled = \(expected) after \(action)")
            XCTAssertEqual(disabled, expected)
        }
    }
}
