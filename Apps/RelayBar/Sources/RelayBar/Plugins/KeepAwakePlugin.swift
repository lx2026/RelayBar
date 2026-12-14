import Composition
import Foundation
import IOKit.ps
import IOKit.pwr_mgt
import Observation

extension RelayPlugins {
    static let keepAwake = PluginDescriptor(
        id: "keep-awake", title: "Keep Awake",
        summary: "Keep this Mac awake for builds or tests. Closed-lid mode requires an administrator.",
        symbol: "cup.and.saucer", isOnByDefault: true,
        group: PluginHeading(title: "System", position: 60), position: 10
    )
}

extension Plugin {
    static let keepAwake = Plugin(describedBy: RelayPlugins.keepAwake, declares: [
        .declare(PluginEffect.self, "Offers idle sleep prevention and administrator-approved changes to system sleep", needs: "keep-awake"),
    ], nodes: [
        .at(RelayBarSites.Root.self) { _ in
            FeatureNode("keep-awake") { KeepAwakeFeature() }
        }
    ])
}

enum KeepAwakeService: ServiceKey { typealias Value = KeepAwake }

private struct KeepAwakeFeature: Feature {
    @Offer(KeepAwakeService.self) var session

    func run(_ context: FeatureContext) async throws {
        let controller = KeepAwake()
        try context.effect("Keep Awake", cancel: { controller.close() }) {}
        session.set(controller)
    }
}

/// Timed sessions own only their idle assertion. Closed-lid mode is independent.
@MainActor @Observable
final class KeepAwake {
    enum Mode: String, CaseIterable {
        case normal = "Normal"
        case system = "Keep System Awake"
        case display = "Keep System & Display Awake"
    }

    enum Length: Int, CaseIterable {
        case fifteenMinutes = 15, halfHour = 30, hour = 60, twoHours = 120, fourHours = 240, eightHours = 480, indefinite = 0

        var title: String {
            switch self {
            case .indefinite: "Until Stopped"
            case .hour: "1 hour"
            default: rawValue < 60 ? "\(rawValue) minutes" : "\(rawValue / 60) hours"
            }
        }
    }

    private(set) var mode = Mode.normal
    private(set) var length = Length.hour
    private(set) var acOnly = false
    private(set) var end: Date?
    private(set) var paused = false
    private(set) var error: String?

    @ObservationIgnored private var deadline: ContinuousClock.Instant?
    @ObservationIgnored private var expiration: Task<Void, Never>?
    @ObservationIgnored private var assertion: IOPMAssertionID?
    @ObservationIgnored private var powerSource: CFRunLoopSource?
    @ObservationIgnored private var closed = false
    private let power: AwakePower

    let closedLid: ClosedLidMode

    init(power: AwakePower = .mac, closedLid: ClosedLidMode? = nil) {
        self.power = power
        self.closedLid = closedLid ?? ClosedLidMode()
    }

    func select(_ next: Mode) {
        guard !closed else { return }
        if next == .normal { stop(); return }
        guard next != mode else { return }
        if mode == .normal { schedule() }
        mode = next
        apply()
    }

    func setLength(_ next: Length) {
        guard next != length else { return }
        length = next
        guard mode != .normal else { return }
        schedule()
        apply()
    }

    func setACOnly(_ enabled: Bool) {
        guard enabled != acOnly else { return }
        acOnly = enabled
        if mode != .normal { apply() }
    }

    func close() {
        closed = true
        closedLid.close()
        stop()
    }

    func stop() {
        expiration?.cancel()
        expiration = nil
        deadline = nil
        end = nil
        stopObservingPower()
        release()
        mode = .normal
        paused = false
        error = nil
    }

    /// The timer includes sleep and time on battery. A mode change never extends it.
    private func schedule() {
        expiration?.cancel()
        expiration = nil
        let seconds = Double(length.rawValue * 60)
        end = seconds > 0 ? Date().addingTimeInterval(seconds) : nil
        deadline = seconds > 0 ? power.now().advanced(by: .seconds(seconds)) : nil
        if let deadline {
            expiration = Task { [weak self] in
                do { try await Task.sleep(until: deadline, clock: .continuous) }
                catch { return }
                self?.stop()
            }
        }
    }

    private func observePower() -> Bool {
        if powerSource != nil { return true }
        // The source is only installed on the main run loop. The feature
        // invalidates it synchronously before it gives up the controller.
        guard let source = IOPSNotificationCreateRunLoopSource({ pointer in
            guard let pointer else { return }
            MainActor.assumeIsolated {
                Unmanaged<KeepAwake>.fromOpaque(pointer).takeUnretainedValue().powerChanged()
            }
        }, Unmanaged.passUnretained(self).toOpaque())?.takeRetainedValue() else { return false }
        powerSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        return true
    }

    private func stopObservingPower() {
        if let powerSource { CFRunLoopSourceInvalidate(powerSource) }
        powerSource = nil
    }

    func powerChanged() {
        guard mode != .normal, acOnly else { return }
        if let deadline, deadline <= power.now() { stop(); return }
        let shouldPause = !power.onAC()
        if shouldPause != paused { apply() }
    }

    private func apply() {
        error = nil
        let remaining = deadline.map { power.now().duration(to: $0) }
        if let remaining, remaining <= .zero { stop(); return }
        if !acOnly { stopObservingPower() }
        if acOnly && !observePower() {
            stop()
            error = "Can’t monitor AC power. Try again."
            return
        }
        paused = acOnly && !power.onAC()
        if paused { release(); return }
        let timeout = remaining.map { $0 / .seconds(1) } ?? 0
        guard let next = power.acquire(mode, timeout) else {
            stop()
            error = "macOS couldn’t start Keep Awake. Try again."
            return
        }
        release()
        assertion = next
    }

    private func release() {
        if let assertion { power.release(assertion) }
        assertion = nil
    }
}

@MainActor
struct AwakePower {
    var now: () -> ContinuousClock.Instant = { .now }
    var onAC: () -> Bool
    var acquire: (KeepAwake.Mode, TimeInterval) -> IOPMAssertionID?
    var release: (IOPMAssertionID) -> Void

    static let mac = AwakePower(onAC: {
        guard let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let source = IOPSGetProvidingPowerSourceType(snapshot)?.takeUnretainedValue() else { return false }
        return source as String == kIOPSACPowerValue
    }, acquire: { mode, timeout in
        let type: String
        switch mode {
        case .normal: return nil
        case .system: type = kIOPMAssertionTypePreventUserIdleSystemSleep
        case .display: type = kIOPMAssertionTypePreventUserIdleDisplaySleep
        }
        // A native timeout also protects against a blocked UI thread. TurnOff
        // keeps ownership of the ID until our single matching Release.
        var id: IOPMAssertionID = 0
        let result = IOPMAssertionCreateWithDescription(type as CFString,
            "RelayBar · \(mode.rawValue)" as CFString, nil, nil, nil, timeout,
            kIOPMAssertionTimeoutActionTurnOff as CFString, &id)
        return result == kIOReturnSuccess ? id : nil
    }, release: { _ = IOPMAssertionRelease($0) })
}
