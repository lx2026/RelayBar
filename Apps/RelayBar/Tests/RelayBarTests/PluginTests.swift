import ReaderCore
import ReaderKit
import AppKit
import RemoteHostContracts
import Combine
import Composition
import CompositionFixtures
import CompositionUI
import Foundation
import HouseStyle
import Network
import os
import PreviewSupport
import XCTest
@testable import RelayBar

/// The app's one plugin catalog, and RelayBar's own plugins, Reconnect on Wake and Service Labels, run inside the
/// composed app with the fake SSH fixture, an injected event source and injected probes.
/// Whether the Comments plugin is mounted: the checks that name it hold only then.
let commentsMounted = ReaderPlugins.mounted.contains { $0.id == "comments" }

@MainActor
final class PluginTests: XCTestCase {
    // MARK: Catalog, preferences and window

    func testAPreferenceDocumentWithoutPluginsLoadsDefaultsAndAChoiceSurvivesAReload() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("RelayPlugins-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let url = root.appendingPathComponent("preferences.json")
        let saved = #"{"version":1,"preferences":{"automaticallyChecksForUpdates":true,"previews":{},"retryLimit":4}}"#
        try Data(saved.utf8).write(to: url)

        let preferences = PreferenceStore(url: url, initial: RelayBarPreferences()) { try $0.validate() }
        try preferences.load()
        XCTAssertEqual(preferences.value.retryLimit, 4)
        XCTAssertTrue(preferences.value.automaticallyChecksForUpdates)
        for plugin in RelayBarComposition.plugins.descriptors {
            XCTAssertEqual(preferences.value.plugins.isEnabled(plugin), plugin.isOnByDefault, plugin.id)
        }

        try preferences.update { $0.plugins.set(PreviewPlugins.websiteLabels, enabled: true) }
        let reopened = PreferenceStore(url: url, initial: RelayBarPreferences()) { try $0.validate() }
        try reopened.load()
        XCTAssertTrue(reopened.value.plugins.isEnabled(PreviewPlugins.websiteLabels))
        XCTAssertTrue(reopened.value.plugins.isEnabled(RelayPlugins.recovery))
        XCTAssertEqual(reopened.value.retryLimit, 4)
    }

    func testSwitchingAPluginChangesOnlyItsFeatureAndTheChoiceSurvivesARestart() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("RelayPluginSwitch-\(UUID())")
        let url = root.appendingPathComponent("preferences.json")
        let (defaults, suite) = makeIsolatedDefaults()
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: root)
        }
        let app = makeApp(defaults: defaults, preferencesURL: url)
        await app.start()
        XCTAssertNil(app.errorMessage)
        XCTAssertEqual(app.runtime.status("recovery")?.isActive, true)
        XCTAssertNil(app.runtime.status("service-labels"), "Service Labels is off by default")
        XCTAssertNil(app.serviceLabels)
        let generations = ["tunnels", "updates", "login"].map { app.runtime.status($0)?.generation }

        try await app.setPlugin(PreviewPlugins.websiteLabels, enabled: true)
        XCTAssertEqual(app.runtime.status("service-labels")?.isActive, true)
        XCTAssertNotNil(app.serviceLabels)
        XCTAssertTrue(app.runtime.graph.edges.contains(
            FeatureGraph.Edge(service: "Tunnels", provider: "tunnels", consumer: "service-labels", isSatisfied: true)))
        XCTAssertEqual(app.runtime.dependents(of: "service-labels"), [])
        XCTAssertEqual(app.runtime.dependents(of: "recovery"), [])
        XCTAssertTrue(Set(app.runtime.dependents(of: "tunnels")).isSuperset(of: ["recovery", "service-labels"]))

        try await app.setPlugin(RelayPlugins.recovery, enabled: false)
        XCTAssertNil(app.runtime.status("recovery"))
        XCTAssertFalse(app.isPluginEnabled(RelayPlugins.recovery))
        XCTAssertEqual(["tunnels", "updates", "login"].map { app.runtime.status($0)?.generation }, generations)
        await app.stop()

        let reopened = makeApp(defaults: defaults, preferencesURL: url)
        await reopened.start()
        XCTAssertNil(reopened.runtime.status("recovery"))
        XCTAssertEqual(reopened.runtime.status("service-labels")?.isActive, true)
        await reopened.stop()
    }

    // MARK: Paper Appearance

    /// On by default; switching it changes what every token draws at once, tells open windows to redraw, adds or removes
    /// only its own feature, and is stored like any other choice, so the next launch starts in the chosen form.
    func testPaperAppearanceSwitchesThePaletteAtOnceAndTheChoiceSurvivesARestart() async throws {
        defer { HousePalette.apply(.paper) }
        HousePalette.apply(.standard)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("RelayPaper-\(UUID())")
        let url = root.appendingPathComponent("preferences.json")
        let (defaults, suite) = makeIsolatedDefaults()
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: root)
        }
        let app = makeApp(defaults: defaults, preferencesURL: url)
        XCTAssertEqual(HousePalette.form, .paper, "on by default, applied before anything is shown")
        await app.start()
        XCTAssertTrue(app.isPluginEnabled(PaperAppearance.plugin))
        XCTAssertTrue(app.plugins.contains(PaperAppearance.plugin))
        let ids = app.runtime.statuses.map(\.id)
        let light = try XCTUnwrap(NSAppearance(named: .aqua))
        func popover() -> NSColor { HousePalette.paper.nsColor.usingColorSpace(.sRGB, in: light) }

        let redraw = expectation(forNotification: HousePalette.didChangeNotification, object: nil)
        try await app.setPlugin(PaperAppearance.plugin, enabled: false)
        await fulfillment(of: [redraw], timeout: 1)
        XCTAssertEqual(HousePalette.form, .standard)
        XCTAssertEqual(popover(), NSColor.windowBackgroundColor.usingColorSpace(.sRGB, in: light))
        XCTAssertEqual(app.runtime.statuses.map(\.id), ids, "its node is replaced by its fallback, nothing else")
        XCTAssertEqual(app.runtime.graph.nodes.first { $0.id == "paper-appearance" }?.fallbackOf, PaperAppearance.plugin.id)
        XCTAssertTrue(ids.contains("paper-appearance"))
        let stored = try String(contentsOf: url, encoding: .utf8)
        XCTAssertTrue(stored.contains(#""paper" : false"#), stored)
        await app.stop()

        HousePalette.apply(.paper)
        let reopened = makeApp(defaults: defaults, preferencesURL: url)
        XCTAssertEqual(HousePalette.form, .standard, "the stored choice applies before the first window")
        await reopened.start()
        XCTAssertFalse(reopened.isPluginEnabled(PaperAppearance.plugin))
        try await reopened.setPlugin(PaperAppearance.plugin, enabled: true)
        XCTAssertEqual(HousePalette.form, .paper)
        XCTAssertEqual(popover(), HousePalette.paper.resolved(in: .paper, appearance: light))
        await reopened.stop()
    }

    func testThePluginsWindowIsMadeOnlyWhenTheAppShowsWindows() async throws {
        let (defaults, suite) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let app = makeApp(defaults: defaults)
        await app.start()
        app.showPlugins()
        XCTAssertNil(app.pluginsWindow)

        let composer = app.makePluginComposer()
        let controller = RelayPluginsWindowController(composer: composer, makeWindow: AppShell.live.makeWindow)
        XCTAssertEqual(controller.window.title, "Plugins")
        XCTAssertEqual(controller.window.styleMask, [.titled, .closable, .miniaturizable, .resizable], "it can be minimised (Task 109)")
        XCTAssertEqual(controller.window.contentMinSize, NSSize(width: 900, height: 540))
        XCTAssertFalse(controller.window.isReleasedWhenClosed)
        XCTAssertEqual(controller.window.frameAutosaveName, "RelayBarPlugins")
        controller.close()
        await app.stop()
    }

    /// The reader plugins revealed on the map below.
    static let revealed = [ReaderPlugins.comments, PreviewPlugins.promptSearch].filter { commentsMounted || $0 != ReaderPlugins.comments }

    /// A plugin of the reader is selected on the map whether or not the file window has opened: Plugins… starts the
    /// reader with its window closed, so its features are on the map (Task 109).
    func testAReaderPluginIsSelectedOnTheMapBeforeTheFileWindowOpens() async throws {
        let fixture = try HostFixture()
        addTeardownBlock { await fixture.close() }
        await fixture.app.start()
        let composer = fixture.app.makePluginComposer()
        composer.reveal(ReaderPlugins.comments)
        XCTAssertNil(composer.selection, "no reader feature is on the map before the reader runs")
        await fixture.app.startReaderClosed()
        await fixture.app.runtime.settled()
        XCTAssertNotNil(fixture.app.reader)
        XCTAssertFalse(fixture.app.readerWindowOpen, "the file window stays closed")
        XCTAssertFalse(fixture.app.readerWindow.window?.isVisible ?? false)
        let mapped = await waitUntil(seconds: 4) {
            Self.revealed.allSatisfy { composer.node(Self.nodes[$0.id]?.first) != nil }
        }
        XCTAssertTrue(mapped, "the reader's features reach the map: \(composer.graph.nodes.map(\.id))")
        for plugin in Self.revealed {
            composer.selection = nil
            composer.reveal(plugin)
            XCTAssertEqual(composer.selection, Self.nodes[plugin.id]?.first, plugin.title)
        }
        // Remote Files… afterwards opens the window on the reader already running.
        let session = fixture.app.reader
        await fixture.app.openReaderNow()
        XCTAssertTrue(fixture.app.reader === session)
        XCTAssertTrue(fixture.app.readerWindowOpen)
    }

    // MARK: Reconnect on Wake

    func testAnEventStartsTheWaitingAttemptNowAndKeepsTheBudget() async throws {
        let ssh = try makeFakeSSHFixture(overrides: ["RELAYBAR_FAKE_SSH_FAIL_MASTER": "1"])
        let events = ManualRecoveryEvents()
        let app = try await startApp(ssh: ssh, maxRetryAttempts: 3, events: events)
        let store = try XCTUnwrap(app.store)
        let profile = makeProfile(port: 43_310)
        store.add(profile)
        store.start(profile)
        let waiting = await waitUntil(seconds: 4) { self.attempt(store.phase(for: profile)) == 1 }
        XCTAssertTrue(waiting)
        let listening = await waitUntil(seconds: 4) { events.started == 1 }
        XCTAssertTrue(listening)

        // Each event makes the attempt the profile was waiting for at once; when it fails, the next one is
        // numbered exactly as it would have been at the end of the 60-second backoff.
        for next in 2...3 {
            events.send()
            let advanced = await waitUntil(seconds: 4) { self.attempt(store.phase(for: profile)) == next }
            XCTAssertTrue(advanced, "attempt \(next - 1) ran on the event")
            XCTAssertEqual(masterCount(ssh), next)
            guard case .retrying(_, let maximum, let delay, _) = store.phase(for: profile) else {
                return XCTFail("The profile should be waiting again")
            }
            XCTAssertEqual(maximum, 3)
            XCTAssertEqual(delay, 60)
        }
        events.send()
        let exhausted = await waitUntil(seconds: 4) { self.isFailed(store.phase(for: profile)) }
        XCTAssertTrue(exhausted)
        guard case .failed(let message) = store.phase(for: profile) else { return XCTFail("Expected the budget to run out") }
        XCTAssertTrue(message.contains("Automatic retry stopped after 3 attempts."), message)
        XCTAssertEqual(masterCount(ssh), 4)
    }

    func testTwoEventsInsideTheDebounceWindowMakeOneAttempt() async throws {
        let ssh = try makeFakeSSHFixture(overrides: ["RELAYBAR_FAKE_SSH_FAIL_MASTER": "1"])
        let events = ManualRecoveryEvents()
        let held = HeldWait()
        let app = try await startApp(ssh: ssh, events: events, debounce: { try await held.wait() })
        let store = try XCTUnwrap(app.store)
        let profile = makeProfile(port: 43_311)
        store.add(profile)
        store.start(profile)
        let waiting = await waitUntil(seconds: 4) { self.attempt(store.phase(for: profile)) == 1 && events.started == 1 }
        XCTAssertTrue(waiting)

        events.send()
        events.send()
        let restarted = await waitUntil(seconds: 4) { held.began == 2 && held.left == 1 }
        XCTAssertTrue(restarted, "The second event cancels the first wait and starts its own")
        XCTAssertEqual(masterCount(ssh), 1, "Nothing runs before the debounce wait ends")
        held.end()
        let advanced = await waitUntil(seconds: 4) { self.attempt(store.phase(for: profile)) == 2 && self.masterCount(ssh) == 2 }
        XCTAssertTrue(advanced)
        try await Task.sleep(for: .milliseconds(400))
        XCTAssertEqual(masterCount(ssh), 2)
        XCTAssertEqual(attempt(store.phase(for: profile)), 2)
    }

    func testAnEventLeavesFailedAndStoppedProfilesAlone() async throws {
        let ssh = try makeFakeSSHFixture(overrides: ["RELAYBAR_FAKE_SSH_FAIL_MASTER": "1"])
        let events = ManualRecoveryEvents()
        let app = try await startApp(ssh: ssh, events: events)
        let store = try XCTUnwrap(app.store)
        let waiting = makeProfile("Waiting", port: 43_312)
        let stopped = makeProfile("Stopped", port: 43_313)
        var failed = makeProfile("Failed", port: 43_314)
        failed.sshHost = "-invalid"
        for profile in [waiting, stopped, failed] {
            store.add(profile)
            store.start(profile)
        }
        let bothWaiting = await waitUntil(seconds: 4) {
            self.attempt(store.phase(for: waiting)) == 1 && self.attempt(store.phase(for: stopped)) == 1
        }
        XCTAssertTrue(bothWaiting)
        store.stop(stopped)
        let failure = store.phase(for: failed)
        XCTAssertTrue(isFailed(failure))
        let listening = await waitUntil(seconds: 4) { events.started == 1 }
        XCTAssertTrue(listening)

        events.send()
        let advanced = await waitUntil(seconds: 4) { self.attempt(store.phase(for: waiting)) == 2 }
        XCTAssertTrue(advanced)
        XCTAssertEqual(store.phase(for: stopped), .stopped)
        XCTAssertEqual(store.phase(for: failed), failure)
        XCTAssertEqual(masterCount(ssh), 3, "Only the waiting profile launched again")
    }

    func testSwitchingThePluginOffEndsTheStreamCancelsThePendingWaitAndLaterEventsDoNothing() async throws {
        let ssh = try makeFakeSSHFixture(overrides: ["RELAYBAR_FAKE_SSH_FAIL_MASTER": "1"])
        let events = ManualRecoveryEvents()
        let held = HeldWait()
        let app = try await startApp(ssh: ssh, events: events, debounce: { try await held.wait() })
        let store = try XCTUnwrap(app.store)
        let profile = makeProfile(port: 43_315)
        store.add(profile)
        store.start(profile)
        let waiting = await waitUntil(seconds: 4) { self.attempt(store.phase(for: profile)) == 1 && events.started == 1 }
        XCTAssertTrue(waiting)

        events.send()
        let pending = await waitUntil(seconds: 4) { held.began == 1 }
        XCTAssertTrue(pending)
        try await app.setPlugin(RelayPlugins.recovery, enabled: false)
        XCTAssertNil(app.runtime.status("recovery"))
        XCTAssertEqual(events.ended, 1, "Unloading ended the stream, which removes the observers")
        let cancelled = await waitUntil(seconds: 4) { held.left == 1 }
        XCTAssertTrue(cancelled, "Unloading cancelled the pending wait")
        events.send()
        // Any wait still pending, or begun from now on, ends at once.
        held.end()
        try await Task.sleep(for: .milliseconds(400))
        XCTAssertEqual(held.began, 1)
        XCTAssertEqual(attempt(store.phase(for: profile)), 1)
        XCTAssertEqual(masterCount(ssh), 1)
        XCTAssertEqual(events.started, 1)
    }

    func testRetryNowOutsideAScheduledRetryDoesNothing() async throws {
        let ssh = try makeFakeSSHFixture()
        defer { ssh.cleanup() }
        let profile = makeProfile(port: 43_316)
        let runtime = TunnelProfileRuntime(id: profile.id, sshExecutableURL: fakeSSHURL, maxRetryAttempts: 3,
                                           retryDelayProvider: { _ in 60 }, monotonicNow: { 0 }, browserOpener: { _ in },
                                           processEnvironment: ssh.environment, controlOperationTimeout: 10,
                                           processTerminationGracePeriod: 5)
        runtime.retryNow()
        XCTAssertEqual(runtime.phase, .stopped)
        XCTAssertEqual(masterCount(ssh), 0)

        runtime.start(profile)
        let running = await waitUntil(seconds: 4) { runtime.phase == .running }
        XCTAssertTrue(running)
        runtime.retryNow()
        XCTAssertEqual(runtime.phase, .running)
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(runtime.phase, .running)
        XCTAssertEqual(masterCount(ssh), 1)
        await runtime.shutdown()
    }

    // MARK: Service Labels

    func testLabelsAppearWhileAProfileRunsAndOnlyBrowserRulesAreAsked() async throws {
        let ssh = try makeFakeSSHFixture()
        let probe = RecordingProbe(label: ServiceLabel(name: "ComfyUI", isResponding: true))
        let app = try await startApp(ssh: ssh, probe: probe)
        try await app.setPlugin(PreviewPlugins.websiteLabels, enabled: true)
        let board = try XCTUnwrap(app.serviceLabels)
        let store = try XCTUnwrap(app.store)
        let web = ForwardingRule.localTCP(port: 43_320, destinationHost: "127.0.0.1", destinationPort: 8_188)
        let socks = ForwardingRule(kind: .localDynamic, listen: .tcp(bindAddress: "localhost", port: 43_321))
        let reverse = ForwardingRule(kind: .remote, listen: .tcp(bindAddress: "localhost", port: 43_322),
                                     destination: .tcp(host: "localhost", port: 8_188))
        let profile = Tunnel(name: "Mixed", sshHost: "fixture.invalid", rules: [web, socks, reverse])
        store.add(profile)
        XCTAssertTrue(probe.requested.isEmpty, "A stopped profile is not asked")

        store.start(profile)
        let labelled = await waitUntil(seconds: 4) { board.labels[web.id] == probe.label }
        XCTAssertTrue(labelled)
        XCTAssertEqual(probe.requested, [URL(string: "http://localhost:43320/")!])
        XCTAssertEqual(Array(board.labels.keys), [web.id])

        store.stop(profile)
        XCTAssertTrue(board.labels.isEmpty, "Labels go as soon as the profile stops running")
        XCTAssertNil(app.errorMessage)
    }

    func testAPortThatDoesNotAnswerShowsNoResponseWithoutAnAlert() async throws {
        let probe = RecordingProbe(label: ServiceLabel(name: nil, isResponding: false))
        let (app, store) = try await startPreviewApp(probe: probe)
        try await app.setPlugin(PreviewPlugins.websiteLabels, enabled: true)
        let board = try XCTUnwrap(app.serviceLabels)
        let profile = makeProfile(port: 43_323)
        store.add(profile)
        store.setPreviewPhase(.running, for: profile)
        let labelled = await waitUntil(seconds: 4) { board.labels[profile.rules[0].id] != nil }
        XCTAssertTrue(labelled)
        XCTAssertEqual(board.labels[profile.rules[0].id]?.caption, "no response")
        XCTAssertNil(app.errorMessage)
        XCTAssertEqual(app.runtime.status("service-labels")?.isActive, true)
    }

    func testWithThePluginOffNothingIsAsked() async throws {
        let probe = RecordingProbe(label: ServiceLabel(name: "Jupyter", isResponding: true))
        let (app, store) = try await startPreviewApp(probe: probe)
        let profile = makeProfile(port: 43_324)
        store.add(profile)
        store.setPreviewPhase(.running, for: profile)
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertTrue(probe.requested.isEmpty)
        XCTAssertNil(app.serviceLabels)
        XCTAssertNil(app.runtime.status("service-labels"))
    }

    func testAResultThatArrivesAfterTheProfileStoppedIsDropped() async throws {
        let probe = GatedProbe()
        let (app, store) = try await startPreviewApp(probe: probe)
        addTeardownBlock { probe.open() }
        try await app.setPlugin(PreviewPlugins.websiteLabels, enabled: true)
        let board = try XCTUnwrap(app.serviceLabels)
        let profile = makeProfile(port: 43_325)
        store.add(profile)
        store.setPreviewPhase(.running, for: profile)
        let asked = await waitUntil(seconds: 4) { probe.inFlight == 1 }
        XCTAssertTrue(asked)

        store.setPreviewPhase(.stopped, for: profile)
        probe.open()
        let answered = await waitUntil(seconds: 4) { probe.inFlight == 0 }
        XCTAssertTrue(answered)
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertTrue(board.labels.isEmpty)
        XCTAssertEqual(app.runtime.resources("service-labels"), 1, "Only the store observation is still owned")
    }

    func testARuleBoundToAnotherAddressIsNeverAskedOrLabelled() async throws {
        let probe = RecordingProbe(label: ServiceLabel(name: "Jupyter", isResponding: true))
        let (app, store) = try await startPreviewApp(probe: probe)
        try await app.setPlugin(PreviewPlugins.websiteLabels, enabled: true)
        let board = try XCTUnwrap(app.serviceLabels)
        let loopback = ForwardingRule.localTCP(port: 43_340, destinationHost: "127.0.0.1", destinationPort: 80)
        let elsewhere = ForwardingRule(kind: .local, listen: .tcp(bindAddress: "192.0.2.10", port: 43_341),
                                       destination: .tcp(host: "127.0.0.1", port: 80))
        let profile = Tunnel(name: "Two addresses", sshHost: "fixture.invalid", rules: [loopback, elsewhere])
        store.add(profile)
        store.setPreviewPhase(.running, for: profile)
        let labelled = await waitUntil(seconds: 4) { board.labels[loopback.id] != nil }
        XCTAssertTrue(labelled)
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(probe.requested, [URL(string: "http://localhost:43340/")!])
        XCTAssertNil(board.labels[elsewhere.id], "A rule that is not asked shows nothing, not \"no response\"")
    }

    func testChangingARunningProfilesRulesDropsItsOldLabelsAndAsksTheNewRule() async throws {
        let probe = RecordingProbe(label: ServiceLabel(name: "Jupyter", isResponding: true))
        let (app, store) = try await startPreviewApp(probe: probe)
        try await app.setPlugin(PreviewPlugins.websiteLabels, enabled: true)
        let board = try XCTUnwrap(app.serviceLabels)
        var profile = makeProfile(port: 43_342)
        let first = profile.rules[0].id
        store.add(profile)
        store.setPreviewPhase(.running, for: profile)
        let labelled = await waitUntil(seconds: 4) { board.labels[first] != nil }
        XCTAssertTrue(labelled)

        let replacement = ForwardingRule.localTCP(port: 43_343, destinationHost: "127.0.0.1", destinationPort: 80)
        profile.rules = [replacement]
        store.update(profile)
        store.setPreviewPhase(.running, for: profile)
        let relabelled = await waitUntil(seconds: 4) { board.labels[replacement.id] != nil }
        XCTAssertTrue(relabelled)
        XCTAssertNil(board.labels[first])
        XCTAssertEqual(probe.requested.last, URL(string: "http://localhost:43343/")!)
    }

    func testAtMostFourProbesRunAtOnce() async throws {
        let probe = GatedProbe()
        let (app, store) = try await startPreviewApp(probe: probe)
        addTeardownBlock { probe.open() }
        try await app.setPlugin(PreviewPlugins.websiteLabels, enabled: true)
        let board = try XCTUnwrap(app.serviceLabels)
        let profiles = (0..<6).map { makeProfile("Web \($0)", port: 43_330 + $0) }
        for profile in profiles {
            store.add(profile)
            store.setPreviewPhase(.running, for: profile)
        }
        let saturated = await waitUntil(seconds: 4) { probe.inFlight == 4 }
        XCTAssertTrue(saturated)
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(probe.inFlight, 4)

        probe.open()
        let labelled = await waitUntil(seconds: 4) { board.labels.count == 6 }
        XCTAssertTrue(labelled)
        XCTAssertEqual(probe.mostInFlight, 4)
        XCTAssertEqual(Set(probe.requested).count, 6)
    }

    func testRecognitionNamesKnownProductsThenTheTitleThenNothing() {
        let html = ["content-type": "text/html; charset=utf-8"]
        let longTitle = String(repeating: "Dashboard ", count: 6)
        let rows: [(page: String, status: Int, headers: [String: String], name: String?)] = [
            ("<html><head><title>ComfyUI</title></head></html>", 200, html, "ComfyUI"),
            ("<title>JupyterLab</title>", 200, html, "Jupyter"),
            (#"<title>Home</title><script id="jupyter-config-data" type="application/json">{}</script>"#, 200, html, "Jupyter"),
            ("<title>TensorBoard</title><tb-webapp></tb-webapp>", 200, html, "TensorBoard"),
            ("<title>Stable Diffusion</title><script>window.gradio_config = {};</script>", 200, html, "Stable Diffusion WebUI"),
            ("<title>Open WebUI</title>", 200, html, "Open WebUI"),
            ("<title>Image Demo</title><gradio-app></gradio-app>", 200, html, "Gradio"),
            ("<TITLE>\n  Grafana\t  Home \n</TITLE>", 200, html, "Grafana Home"),
            ("<title>\(longTitle)</title>", 200, [:], String(longTitle.prefix(40))),
            ("<title>Not Found</title>", 404, html, "Not Found"),
            ("<title>ComfyUI</title>", 302, html, nil),
            (#"{"title": "<title>Service</title>"}"#, 200, ["content-type": "application/json"], nil),
            ("<html><body>No title here</body></html>", 200, html, nil),
            ("<title>   </title>", 200, html, nil),
            ("<title>Safe\u{202E}evil\u{0007} name\u{200B}</title>", 200, html, "Safeevil name")
        ]
        for row in rows {
            let label = ServiceLabel.recognizing(status: row.status, headers: row.headers, body: Data(row.page.utf8))
            XCTAssertEqual(label, ServiceLabel(name: row.name, isResponding: true), row.page)
        }
        XCTAssertEqual(ServiceLabel(name: nil, isResponding: false).caption, "no response")
        XCTAssertEqual(ServiceLabel(name: nil, isResponding: true).caption, "responding")
        XCTAssertEqual(ServiceLabel(name: "Jupyter", isResponding: true).caption, "Jupyter")
    }

    // MARK: HTTP probe

    func testTheHTTPProbeAsksOnlyLoopbackHostsAndKeepsNothing() async throws {
        let server = try await ProbeHTTPServer()
        defer { server.stop() }
        server.serve("/", with: ProbeHTTPServer.response("200 OK", body: "<title>Fixture</title>"))

        // 127.1 reaches this listener too, so a request would show up below.
        let refused = await HTTPServiceProbe().probe(URL(string: "http://127.1:\(server.port)/")!)
        XCTAssertEqual(refused, ServiceLabel(name: nil, isResponding: false))
        XCTAssertTrue(server.requests.isEmpty)
        let answered = await HTTPServiceProbe().probe(URL(string: "http://127.0.0.1:\(server.port)/")!)
        XCTAssertEqual(answered, ServiceLabel(name: "Fixture", isResponding: true))
        XCTAssertEqual(server.paths, ["/"])

        let accepted = ["http://127.0.0.1:1/", "http://localhost:1/", "http://LOCALHOST/", "http://[::1]:8080/"]
        for text in accepted {
            XCTAssertTrue(HTTPServiceProbe.isLoopback(URL(string: text)!), text)
        }
        // HTTPS is refused as well: the probe never evaluates a certificate.
        let refusedURLs = ["http://127.1/", "http://10.0.0.1/", "http://example.com/", "http://localhost.example.com/",
                           "https://localhost/", "https://127.0.0.1:8443/", "ftp://localhost/", "file:///tmp/index.html"]
        for text in refusedURLs {
            XCTAssertFalse(HTTPServiceProbe.isLoopback(URL(string: text)!), text)
        }

        let configuration = HTTPServiceProbe.configuration()
        XCTAssertNil(configuration.httpCookieStorage)
        XCTAssertNil(configuration.urlCredentialStorage)
        XCTAssertNil(configuration.urlCache)
        XCTAssertFalse(configuration.httpShouldSetCookies)
        XCTAssertEqual(configuration.httpCookieAcceptPolicy, .never)
        XCTAssertEqual(configuration.timeoutIntervalForRequest, 3)
        XCTAssertEqual(configuration.timeoutIntervalForResource, 3)
    }

    func testTheHTTPProbeReportsAClosedPortAsNotResponding() async throws {
        let server = try await ProbeHTTPServer()
        let port = server.port
        await server.stopped()
        let label = await HTTPServiceProbe().probe(URL(string: "http://127.0.0.1:\(port)/")!)
        XCTAssertEqual(label, ServiceLabel(name: nil, isResponding: false))
    }

    func testTheHTTPProbeFollowsRedirectsOnlyWithinTheSameHostAndPortAndAtMostThreeTimes() async throws {
        let server = try await ProbeHTTPServer()
        defer { server.stop() }
        let origin = "http://127.0.0.1:\(server.port)"
        server.serve("/same", with: ProbeHTTPServer.response("302 Found", headers: ["Location: /titled"]))
        server.serve("/titled", with: ProbeHTTPServer.response("200 OK", body: "<title>Fixture</title>"))
        server.serve("/away", with: ProbeHTTPServer.response("302 Found", headers: ["Location: http://localhost:\(server.port)/titled"]))
        for step in 0..<4 {
            server.serve("/r\(step)", with: ProbeHTTPServer.response("302 Found", headers: ["Location: /r\(step + 1)"]))
        }
        server.serve("/r4", with: ProbeHTTPServer.response("200 OK", body: "<title>Too Far</title>"))

        let followed = await HTTPServiceProbe().probe(URL(string: "\(origin)/same")!)
        XCTAssertEqual(followed, ServiceLabel(name: "Fixture", isResponding: true))
        XCTAssertEqual(server.paths, ["/same", "/titled"])

        let other = await HTTPServiceProbe().probe(URL(string: "\(origin)/away")!)
        XCTAssertEqual(other, ServiceLabel(name: nil, isResponding: true), "The redirect itself is the answer")
        XCTAssertEqual(server.paths, ["/same", "/titled", "/away"], "Another host is never asked")

        let chain = await HTTPServiceProbe().probe(URL(string: "\(origin)/r0")!)
        XCTAssertEqual(chain, ServiceLabel(name: nil, isResponding: true))
        XCTAssertEqual(Array(server.paths.dropFirst(3)), ["/r0", "/r1", "/r2", "/r3"])
    }

    func testARedirectIsFollowedOnlyAsThePlainRequestTheProbeBuildsItself() async throws {
        let server = try await ProbeHTTPServer()
        defer { server.stop() }
        let port = server.port
        server.serve("/titled", with: ProbeHTTPServer.response("200 OK", body: "<title>Fixture</title>"))
        server.serve("/secure", with: ProbeHTTPServer.response("302 Found", headers: ["Location: https://127.0.0.1:\(port)/titled"]))
        server.serve("/ftp", with: ProbeHTTPServer.response("302 Found", headers: ["Location: ftp://127.0.0.1:\(port)/titled"]))
        server.serve("/port", with: ProbeHTTPServer.response("302 Found", headers: ["Location: http://127.0.0.1:\(port &+ 1)/titled"]))
        server.serve("/named", with: ProbeHTTPServer.response("302 Found",
                                                              headers: ["Location: http://user:secret@127.0.0.1:\(port)/titled"]))

        for path in ["/secure", "/ftp", "/port"] {
            let label = await HTTPServiceProbe().probe(URL(string: "http://127.0.0.1:\(port)\(path)")!)
            XCTAssertEqual(label, ServiceLabel(name: nil, isResponding: true), path)
        }
        XCTAssertEqual(server.paths, ["/secure", "/ftp", "/port"], "None of those redirects was followed")

        let named = await HTTPServiceProbe().probe(URL(string: "http://127.0.0.1:\(port)/named")!)
        XCTAssertEqual(named, ServiceLabel(name: "Fixture", isResponding: true))
        let followed = try XCTUnwrap(server.requests.last)
        XCTAssertTrue(followed.hasPrefix("GET /titled "), followed)
        XCTAssertFalse(followed.lowercased().contains("\r\nauthorization:"), "The name and password in the redirect were dropped")
    }

    func testTheHTTPProbeSendsOnlyItsFixedHeaders() async throws {
        let server = try await ProbeHTTPServer()
        defer { server.stop() }
        server.serve("/first", with: ProbeHTTPServer.response("302 Found", headers: ["Location: /second"]))
        server.serve("/second", with: ProbeHTTPServer.response("200 OK", body: "<title>Fixture</title>"))
        _ = await HTTPServiceProbe().probe(URL(string: "http://127.0.0.1:\(server.port)/first")!)
        XCTAssertEqual(server.paths, ["/first", "/second"])

        // What the probe sets, plus transport headers the system adds that say nothing about this Mac.
        let allowed: Set<String> = ["host", "user-agent", "accept", "accept-language", "accept-encoding", "connection",
                                    "cache-control", "pragma"]
        for request in server.requests {
            var headers: [String: String] = [:]
            for line in request.components(separatedBy: "\r\n").dropFirst() where line.contains(":") {
                let parts = line.split(separator: ":", maxSplits: 1)
                headers[parts[0].lowercased()] = parts[1].trimmingCharacters(in: .whitespaces)
            }
            XCTAssertTrue(Set(headers.keys).isSubset(of: allowed), "Unexpected headers in \(headers.keys.sorted())")
            XCTAssertEqual(headers["user-agent"], "Mozilla/5.0")
            XCTAssertEqual(headers["accept"], "text/html,*/*;q=0.8")
            XCTAssertEqual(headers["accept-language"], "en")
            let lowercased = request.lowercased()
            for word in ["relaybar", "cfnetwork", "darwin", "xctest"] {
                XCTAssertFalse(lowercased.contains(word), "The request names \(word)")
            }
        }
    }

    func testTheHTTPProbeStopsReadingAt64KiBWithoutWaitingForTheRest() async throws {
        let server = try await ProbeHTTPServer()
        defer { server.stop() }
        // The server promises ten megabytes, sends 70,000 bytes and then keeps the connection open.
        let head = ["HTTP/1.1 200 OK", "Content-Type: text/html", "Content-Length: 10000000"].joined(separator: "\r\n") + "\r\n\r\n"
        server.serve("/endless", with: Data((head + String(repeating: "a", count: 70_000)).utf8), keepingOpen: true)
        let clock = ContinuousClock()
        let started = clock.now
        let fetched = await HTTPServiceProbe().fetch(URL(string: "http://127.0.0.1:\(server.port)/endless")!)
        let elapsed = clock.now - started
        XCTAssertEqual(fetched?.body.count, 65_536)
        XCTAssertLessThan(elapsed, .seconds(2), "The probe returned at the limit instead of waiting for the body or the timeout")
    }

    func testRetryWaitingNowDoesNothingAfterAdmissionCloses() async throws {
        let ssh = try makeFakeSSHFixture(overrides: ["RELAYBAR_FAKE_SSH_FAIL_MASTER": "1"])
        let app = try await startApp(ssh: ssh, maxRetryAttempts: 3)
        let store = try XCTUnwrap(app.store)
        let profile = makeProfile(port: 43_350)
        store.add(profile)
        store.start(profile)
        let waiting = await waitUntil(seconds: 4) { self.attempt(store.phase(for: profile)) == 1 }
        XCTAssertTrue(waiting)
        let launches = masterCount(ssh)

        store.closeAdmission()
        store.retryWaitingNow()
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(masterCount(ssh), launches, "A closed store launches nothing")
    }

    func testSwitchingServiceLabelsOffWhileProbesAreHeldAndQueuedLeavesNothingBehind() async throws {
        let probe = GatedProbe()
        let (app, store) = try await startPreviewApp(probe: probe)
        addTeardownBlock { probe.open() }
        try await app.setPlugin(PreviewPlugins.websiteLabels, enabled: true)
        let board = try XCTUnwrap(app.serviceLabels)
        let profiles = (0..<6).map { makeProfile("Held \($0)", port: 43_360 + $0) }
        for profile in profiles {
            store.add(profile)
            store.setPreviewPhase(.running, for: profile)
        }
        let saturated = await waitUntil(seconds: 4) { probe.inFlight == 4 }
        XCTAssertTrue(saturated)

        // Four probes are in flight and two wait for a place. The plugin goes off; the held probes
        // answer afterwards. Unloading must finish, and no late answer may be recorded.
        let unloading = Task { try await app.setPlugin(PreviewPlugins.websiteLabels, enabled: false) }
        try await Task.sleep(for: .milliseconds(100))
        probe.open()
        try await unloading.value
        XCTAssertNil(app.serviceLabels)
        XCTAssertNil(app.runtime.status("service-labels"))
        XCTAssertTrue(board.labels.isEmpty, "An answer that arrived after the plugin went off was dropped")
        XCTAssertEqual(probe.requested.count, 4, "The two queued probes never started")
    }

    func testTheHTTPProbeReadsAtMost64KiB() async throws {
        let server = try await ProbeHTTPServer()
        defer { server.stop() }
        let page = String(repeating: "a", count: 70_000) + "<title>Late</title>"
        server.serve("/big", with: ProbeHTTPServer.response("200 OK", body: page))
        let url = URL(string: "http://127.0.0.1:\(server.port)/big")!

        let fetched = await HTTPServiceProbe().fetch(url)
        XCTAssertEqual(fetched?.body.count, 65_536)
        let label = await HTTPServiceProbe().probe(url)
        XCTAssertEqual(label, ServiceLabel(name: nil, isResponding: true), "The title past the limit was never read")
    }

    func testTheHTTPProbeSendsNoCookieAndNoCredentials() async throws {
        let server = try await ProbeHTTPServer()
        defer { server.stop() }
        server.serve("/set", with: ProbeHTTPServer.response("302 Found", headers: ["Location: /check", "Set-Cookie: session=secret; Path=/"]))
        server.serve("/check", with: ProbeHTTPServer.response("200 OK", body: "<title>Checked</title>"))
        server.serve("/auth", with: ProbeHTTPServer.response("401 Unauthorized", headers: [#"WWW-Authenticate: Basic realm="fixture""#],
                                                             body: "<title>Locked</title>"))

        let checked = await HTTPServiceProbe().probe(URL(string: "http://127.0.0.1:\(server.port)/set")!)
        XCTAssertEqual(checked, ServiceLabel(name: "Checked", isResponding: true))
        let locked = await HTTPServiceProbe().probe(URL(string: "http://user:secret@127.0.0.1:\(server.port)/auth")!)
        XCTAssertEqual(locked, ServiceLabel(name: nil, isResponding: true), "Asking for credentials is an answer")

        XCTAssertEqual(server.paths, ["/set", "/check", "/auth"], "The challenge was not answered and the GET not repeated")
        for request in server.requests {
            let lowercased = request.lowercased()
            XCTAssertFalse(lowercased.contains("\r\ncookie:"), request)
            XCTAssertFalse(lowercased.contains("\r\nauthorization:"), request)
        }
    }

    // MARK: One catalog

    /// The switchable plugins RelayBar shipped with this round, in the order its Plugins window lists them. Each keeps
    /// its id and its place relative to the others; a plugin added later goes anywhere without changing this list.
    static let shipped = ["recovery", "service-labels", "paper", "more-images", "notebook-preview", "table-preview", "prompt-search", "comments"]
        .filter { commentsMounted || $0 != "comments" }

    /// The ids of `ids` that are in `shipped`, in their order: equal to `shipped` when every shipped plugin is there,
    /// once, in its order.
    static func shippedOrder(_ ids: [String]) -> [String] { ids.filter(shipped.contains) }

    /// RelayBar's plugins and the reader's are one list with one stored choice each; a choice stored for a plugin
    /// outside the catalog is ignored.
    func testOneCatalogOfEightPluginsWithOneStoredChoiceEach() async throws {
        let ids = RelayBarComposition.plugins.descriptors.map(\.id)
        XCTAssertEqual(Self.shippedOrder(ids), Self.shipped)
        XCTAssertEqual(Set(ids).count, ids.count, "one stored choice each")
        // Notebook Preview and Table Preview are the mobile app's, by one definition, with the reader's feature ids.
        for (plugin, shared, feature) in [(PreviewPlugins.notebook, PreviewPlugins.notebook, "preview.notebook"),
                                          (PreviewPlugins.table, PreviewPlugins.table, "preview.table")] {
            XCTAssertEqual([plugin.id, plugin.title, plugin.summary, plugin.symbol], [shared.id, shared.title, shared.summary, shared.symbol])
            XCTAssertTrue(plugin.isOnByDefault)
            XCTAssertEqual(Self.nodes[plugin.id], ["reader/\(feature)", "reader/remote/\(feature)"])
        }
        // Every plugin the mobile app also offers has one title, summary, icon and default, from one definition.
        for (plugin, shared) in [(PreviewPlugins.promptSearch, PreviewPlugins.promptSearch),
                                 (PaperAppearance.plugin, PaperAppearance.plugin),
                                 (try XCTUnwrap(RelayBarComposition.plugins.descriptors.first { $0.id == "more-images" }),
                                  PreviewPlugins.moreImages),
                                 (PreviewPlugins.websiteLabels, PreviewPlugins.websiteLabels)] {
            XCTAssertEqual([plugin.id, plugin.title, plugin.summary, plugin.symbol], [shared.id, shared.title, shared.summary, shared.symbol])
            XCTAssertEqual(plugin.isOnByDefault, shared.isOnByDefault)
        }
        XCTAssertEqual(PreviewPlugins.promptSearch.symbol, "text.magnifyingglass")
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("RelayPluginCatalog-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let url = root.appendingPathComponent("preferences.json")
        let saved = #"{"version":1,"preferences":{"automaticallyChecksForUpdates":true,"previews":{},"retryLimit":4,"plugins":{"retired":true,"services":true}}}"#
        try Data(saved.utf8).write(to: url)
        let (defaults, suite) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let app = makeApp(defaults: defaults, preferencesURL: url)
        await app.start()
        XCTAssertNil(app.errorMessage)
        XCTAssertEqual(app.plugins.map(\.id), ids)
        // Website Labels, saved under its former id by build 44 and earlier, is read as on.
        XCTAssertTrue(app.isPluginEnabled(PreviewPlugins.websiteLabels))
        for plugin in app.plugins where plugin.id != PreviewPlugins.websiteLabels.id {
            XCTAssertEqual(app.isPluginEnabled(plugin), plugin.isOnByDefault, plugin.id)
        }
        do {
            try await app.setPlugin(PluginDescriptor(id: "retired", title: "Retired", summary: "", symbol: "eye", isOnByDefault: false, group: PluginHeading(title: "Pages", position: 100), position: 10), enabled: true)
            XCTFail("A plugin outside the catalog was stored")
        } catch {}
        if commentsMounted { try await app.setPlugin(ReaderPlugins.comments, enabled: false) }
        try await app.setPlugin(PaperAppearance.plugin, enabled: false)
        await app.stop()
        let document = try String(contentsOf: url, encoding: .utf8)
        XCTAssertEqual(document.contains(#""comments" : false"#), commentsMounted, document)
        XCTAssertTrue(document.contains(#""paper" : false"#), document)
        XCTAssertTrue(document.contains(#""service-labels" : true"#), document)
        XCTAssertFalse(document.contains(#""services""#), document)
        let reopened = makeApp(defaults: defaults, preferencesURL: url)
        await reopened.start()
        if commentsMounted { XCTAssertFalse(reopened.isPluginEnabled(ReaderPlugins.comments)) }
        XCTAssertFalse(reopened.isPluginEnabled(PaperAppearance.plugin))
        XCTAssertTrue(reopened.isPluginEnabled(PreviewPlugins.promptSearch))
        // A document written before the two plugins existed loads unchanged, and they are on.
        XCTAssertTrue(reopened.isPluginEnabled(PreviewPlugins.notebook) && reopened.isPluginEnabled(PreviewPlugins.table))
        await reopened.stop()
    }

    /// A preference document written before this change loads unchanged: every switch is where it was, the tree
    /// follows them and the file is not rewritten.
    func testAPreferenceDocumentOfTodaysShapeLoadsWithEverySwitchWhereItWas() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("RelayPluginShape-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let url = root.appendingPathComponent("preferences.json")
        let saved = """
            {"version":1,"preferences":{"automaticallyChecksForUpdates":true,"retryLimit":4,\
            "plugins":{"paper":false,"more-images":false,"table-preview":false,"services":true,"recovery":false}}}
            """
        try Data(saved.utf8).write(to: url)
        let (defaults, suite) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        defer { HousePalette.apply(.paper) }
        let app = makeApp(defaults: defaults, preferencesURL: url)
        XCTAssertEqual(HousePalette.form, .standard, "applied before the first window")
        await app.start()
        let off: Set = ["paper", "more-images", "table-preview", "recovery"]
        for plugin in RelayBarComposition.plugins.descriptors {
            let expected = plugin.id == "service-labels" ? true : (off.contains(plugin.id) ? false : plugin.isOnByDefault)
            XCTAssertEqual(app.isPluginEnabled(plugin), expected, plugin.id)
            XCTAssertEqual(app.makePluginComposer().isEnabled(plugin), expected, plugin.id)
        }
        XCTAssertEqual(app.runtime.graph.nodes.first { $0.id == "paper-appearance" }?.fallbackOf, "paper",
                       "standard colours stand in for Paper Appearance")
        XCTAssertNil(app.runtime.status("recovery"))
        XCTAssertNotNil(app.runtime.status("service-labels"))
        XCTAssertEqual(try Data(contentsOf: url), Data(saved.utf8), "loading rewrites nothing")
        await app.stop()
    }

    // MARK: The map

    func testSwitchingMoreImageFormatsChangesWhatTheWindowNames() async throws {
        try await assertSwitchChangesWhatItNames(PreviewPlugins.moreImages)
    }

    func testSwitchingTablePreviewChangesWhatTheWindowNames() async throws {
        try await assertSwitchChangesWhatItNames(PreviewPlugins.table)
    }

    func testSwitchingPaperAppearanceChangesWhatTheWindowNames() async throws {
        try await assertSwitchChangesWhatItNames(PaperAppearance.plugin)
    }

    /// The nodes the runtime stamps with each shipped plugin while it is on, the reader's included.
    static let nodes: [String: [String]] = [
        "recovery": ["recovery"], "service-labels": ["service-labels"], "paper": ["paper-appearance"],
        "more-images": ["reader/preview.more-images", "reader/remote/preview.more-images"],
        "notebook-preview": ["reader/preview.notebook", "reader/remote/preview.notebook"],
        "table-preview": ["reader/preview.table", "reader/remote/preview.table"],
        "prompt-search": ["reader/prompt-search", "reader/remote/prompt-search"],
        "comments": ["reader/comments", "reader/remote/comments"]
    ].filter { commentsMounted || $0.key != "comments" }

    /// Every feature a shipped plugin declares is on the map while the plugin is on, the reader's included, under the
    /// same ids; a plugin added later is checked by `FailedNodeTests` and leaves this map as it is.
    func testEveryFeatureAPluginDeclaresIsMountedWhileItIsOn() async throws {
        let fixture = try HostFixture(showsWindows: false)
        addTeardownBlock { await fixture.close() }
        await fixture.app.start()
        for plugin in RelayBarComposition.plugins.descriptors { try await fixture.app.setPlugin(plugin, enabled: true) }
        await fixture.app.startReaderClosed()
        await fixture.app.runtime.settled()
        func stamped() -> [String: Set<String>] {
            Dictionary(grouping: fixture.app.runtime.graph.nodes.filter { $0.plugin != nil }, by: { $0.plugin! })
                .mapValues { Set($0.map(\.id)) }.filter { Self.nodes[$0.key] != nil }
        }
        let expected = Self.nodes.mapValues(Set.init)
        let mounted = await waitUntil(seconds: 4) { stamped() == expected }
        XCTAssertTrue(mounted, "stamped: \(stamped())")
    }

    /// Switching a plugin off and on again changes exactly the features the Plugins window names for it, each way: its
    /// own and those that unload with it, here and in the remote realm with a session running.
    private func assertSwitchChangesWhatItNames(_ plugin: PluginDescriptor, file: StaticString = #filePath,
                                                line: UInt = #line) async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("RelayPluginMap-\(UUID())")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        let fixture = try HostFixture(showsWindows: false, fileService: ScriptedReaderService(folder: folder))
        addTeardownBlock { await fixture.close() }
        let app = fixture.app
        await app.start()
        let server = try app.environment.catalog.add(name: "Fixture", sshHost: "fixture.invalid")
        await app.startReaderClosed()
        let session = try XCTUnwrap(app.reader)
        await app.runtime.settled()
        let broker = try XCTUnwrap(app.readerHost)
        await session.store.openRemote(broker.source(server), path: "/")
        let connected = await waitUntil(seconds: 5) { app.runtime.status("reader/remote/source")?.isActive == true }
        XCTAssertTrue(connected, "the remote realm runs", file: file, line: line)
        try await settle(app.runtime)
        let composer = app.makePluginComposer()
        XCTAssertTrue(composer.isEnabled(plugin), "\(plugin.id) starts on", file: file, line: line)
        let named = Set(composer.changes(switching: plugin))
        XCTAssertFalse(named.isEmpty, "\(plugin.id) names something on the map", file: file, line: line)
        for on in [false, true] {
            let before = generations(app.runtime)
            try await app.setPlugin(plugin, enabled: on)
            try await settle(app.runtime)
            let after = generations(app.runtime)
            let changed = Set(before.keys).union(after.keys).filter { before[$0] != after[$0] }
            XCTAssertEqual(changed, named, "\(plugin.id) \(on ? "on" : "off")", file: file, line: line)
        }
    }

    private func generations(_ runtime: FeatureRuntime) -> [String: UInt64] {
        Dictionary(runtime.statuses.map { ($0.id, $0.generation) }, uniquingKeysWith: { first, _ in first })
    }

    /// Waits until nothing has loaded again for a moment, so a reload that follows a reload is counted.
    private func settle(_ runtime: FeatureRuntime) async throws {
        await runtime.settled()
        var last = generations(runtime)
        for _ in 0..<20 {
            try await Task.sleep(for: .milliseconds(50))
            await runtime.settled()
            let next = generations(runtime)
            if next == last { return }
            last = next
        }
    }

    // MARK: Fixtures

    private func makeApp(defaults: UserDefaults, preferencesURL: URL? = nil,
                         makeTunnels: (@MainActor () -> TunnelStore)? = nil,
                         events: any RecoveryEvents = ManualRecoveryEvents(), debounce: @escaping @Sendable () async throws -> Void = { try await Task.sleep(for: .milliseconds(50)) },
                         probe: any ServiceProbing = RecordingProbe(label: ServiceLabel(name: nil, isResponding: true)))
        -> RelayBarComposition {
        RelayBarComposition(defaults: defaults, preferencesURL: preferencesURL, showsWindows: false,
            makeCatalog: { RemoteServerCatalog(defaults: defaults, sshConfigURL: URL(fileURLWithPath: "/nonexistent")) },
            makeTunnels: makeTunnels ?? { TunnelStore(defaults: defaults, persistsRetryLimit: false) },
            makeFileService: { IdleFileService() },
            makeUpdates: { _ in UnavailableUpdateService() }, loginService: LoginItemServiceSpy(status: .notRegistered),
            recoveryEvents: events, recoveryDebounce: debounce, serviceProbe: probe)
    }

    /// A started app whose store runs the fake SSH fixture, with a 60-second backoff. The retry limit is
    /// imported into the preference document, which the composed app applies to the store.
    private func startApp(ssh: FakeSSHFixture, maxRetryAttempts: Int = 2, events: any RecoveryEvents = ManualRecoveryEvents(),
                          debounce: @escaping @Sendable () async throws -> Void = { try await Task.sleep(for: .milliseconds(50)) },
                          probe: any ServiceProbing = RecordingProbe(label: ServiceLabel(name: nil, isResponding: true)))
        async throws -> RelayBarComposition {
        ssh.defaults.set(maxRetryAttempts, forKey: "sshRetryLimit.v1")
        let app = makeApp(defaults: ssh.defaults, makeTunnels: {
            self.makeFakeStore(fixture: ssh, maxRetryAttempts: maxRetryAttempts, retryDelay: 60)
        }, events: events, debounce: debounce, probe: probe)
        addTeardownBlock {
            await app.stop()
            ssh.cleanup()
        }
        await app.start()
        XCTAssertNil(app.errorMessage)
        return app
    }

    /// A started app whose profiles never launch SSH; tests set their phases directly.
    private func startPreviewApp(probe: any ServiceProbing) async throws -> (RelayBarComposition, TunnelStore) {
        let (defaults, suite) = makeIsolatedDefaults()
        let app = makeApp(defaults: defaults, probe: probe)
        addTeardownBlock {
            await app.stop()
            UserDefaults.standard.removePersistentDomain(forName: suite)
        }
        await app.start()
        return (app, try XCTUnwrap(app.store))
    }

    private func makeProfile(_ name: String = "Web", port: Int) -> Tunnel {
        Tunnel(name: name, localPort: port, destinationHost: "127.0.0.1", destinationPort: 80, sshHost: "fixture.invalid")
    }

    private func attempt(_ phase: TunnelPhase) -> Int? {
        guard case .retrying(let attempt, _, _, _) = phase else { return nil }
        return attempt
    }

    private func isFailed(_ phase: TunnelPhase) -> Bool {
        guard case .failed = phase else { return false }
        return true
    }

    private func masterCount(_ ssh: FakeSSHFixture) -> Int {
        masterInvocationCount((try? String(contentsOf: ssh.logURL, encoding: .utf8)) ?? "")
    }
}


/// Hands Reconnect on Wake streams the test pushes into, and counts the streams that started and ended.
/// A debounce wait that lasts until the test ends it or the wait is cancelled; it counts the waits begun and left.
final class HeldWait: Sendable {
    private struct State { var began = 0, left = 0, ended = false }
    private let state = OSAllocatedUnfairLock(initialState: State())
    var began: Int { state.withLock { $0.began } }
    var left: Int { state.withLock { $0.left } }
    func end() { state.withLock { $0.ended = true } }
    func wait() async throws {
        state.withLock { $0.began += 1 }
        defer { state.withLock { $0.left += 1 } }
        while !state.withLock({ $0.ended }) { try await Task.sleep(for: .milliseconds(5)) }
    }
}

final class ManualRecoveryEvents: RecoveryEvents {
    private struct State {
        var streams: [AsyncStream<Void>.Continuation] = []
        var ended = 0
    }
    private let state = OSAllocatedUnfairLock(initialState: State())

    var started: Int { state.withLock { $0.streams.count } }
    var ended: Int { state.withLock { $0.ended } }

    func events() -> AsyncStream<Void> {
        AsyncStream { continuation in
            continuation.onTermination = { [state] _ in
                state.withLock { $0.ended += 1 }
            }
            state.withLock { $0.streams.append(continuation) }
        }
    }

    func send() {
        let streams = state.withLock { $0.streams }
        for stream in streams {
            stream.yield()
        }
    }
}

/// Answers every probe with one label and records the URLs it was asked about.
private final class RecordingProbe: ServiceProbing {
    let label: ServiceLabel
    private let asked = OSAllocatedUnfairLock(initialState: [URL]())

    init(label: ServiceLabel) {
        self.label = label
    }

    var requested: [URL] { asked.withLock { $0 } }

    func probe(_ url: URL) async -> ServiceLabel {
        asked.withLock { $0.append(url) }
        return label
    }
}

/// Holds every probe until it is opened, and records how many were in flight at once.
private final class GatedProbe: ServiceProbing {
    private struct State {
        var isOpen = false
        var waiting: [CheckedContinuation<Void, Never>] = []
        var inFlight = 0
        var mostInFlight = 0
        var requested: [URL] = []
    }
    private let state = OSAllocatedUnfairLock(initialState: State())

    var inFlight: Int { state.withLock { $0.inFlight } }
    var mostInFlight: Int { state.withLock { $0.mostInFlight } }
    var requested: [URL] { state.withLock { $0.requested } }

    func probe(_ url: URL) async -> ServiceLabel {
        await withCheckedContinuation { continuation in
            let isOpen = state.withLock { current in
                current.requested.append(url)
                current.inFlight += 1
                current.mostInFlight = max(current.mostInFlight, current.inFlight)
                if !current.isOpen {
                    current.waiting.append(continuation)
                }
                return current.isOpen
            }
            if isOpen {
                continuation.resume()
            }
        }
        state.withLock { $0.inFlight -= 1 }
        return ServiceLabel(name: "Gated", isResponding: true)
    }

    func open() {
        let waiting = state.withLock { current in
            current.isOpen = true
            let waiting = current.waiting
            current.waiting = []
            return waiting
        }
        for continuation in waiting {
            continuation.resume()
        }
    }
}

private extension NSColor {
    func usingColorSpace(_ space: NSColorSpace, in appearance: NSAppearance) -> NSColor {
        var result = self
        appearance.performAsCurrentDrawingAppearance { result = usingColorSpace(space) ?? self }
        return result
    }
}

/// The plugins keep the ids build 44 saved its choices under, so a preference document build 44 wrote, with every
/// plugin it had switched away from its default as a plain object of ids, reads each choice as before. A plugin added
/// since is not in such a file and is not asked about.
final class Build44PluginChoicesTests: XCTestCase {
    @MainActor func testBuild44ChoicesLoadForEveryPlugin() throws {
        let build44 = ["comments", "more-images", "notebook-preview", "paper", "prompt-search", "recovery",
                       "service-labels", "table-preview"].filter { commentsMounted || $0 != "comments" }
        let plugins = try build44.map { id in
            try XCTUnwrap(RelayBarComposition.plugins.descriptors.first { $0.id == id || $0.formerIDs.contains(id) }, id)
        }
        // Saved under the ids build 44 wrote.
        let flipped = Dictionary(uniqueKeysWithValues: zip(build44, plugins).map { ($0, !$1.isOnByDefault) })
        let saved: [String: Any] = [
            "retryLimit": 7, "automaticallyChecksForUpdates": true, "plugins": flipped,
        ]
        let prefs = try JSONDecoder().decode(RelayBarPreferences.self, from: JSONSerialization.data(withJSONObject: saved))
        XCTAssertEqual(prefs.retryLimit, 7)
        XCTAssertTrue(prefs.automaticallyChecksForUpdates)
        for plugin in plugins { XCTAssertEqual(prefs.plugins.isEnabled(plugin), !plugin.isOnByDefault, plugin.id) }
    }
}
