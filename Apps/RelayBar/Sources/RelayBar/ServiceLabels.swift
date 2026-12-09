import PreviewSupport
import Combine
import Composition
import Foundation
import os

/// What answered on one forwarded web port.
struct ServiceLabel: Equatable, Sendable {
    var name: String?
    var isResponding: Bool

    /// The words the tunnel list shows after the host.
    var caption: String {
        guard isResponding else { return "no response" }
        return name ?? "responding"
    }
}

/// The current labels, keyed by rule id. Website Labels fills it; the tunnel list reads it through a port.
@MainActor
final class ServiceLabelBoard: ObservableObject {
    @Published private(set) var labels: [UUID: ServiceLabel] = [:]

    func record(_ label: ServiceLabel, for rule: UUID) {
        guard labels[rule] != label else { return }
        labels[rule] = label
    }

    func clear(_ rules: [UUID]) {
        let remaining = labels.filter { !rules.contains($0.key) }
        guard remaining.count != labels.count else { return }
        labels = remaining
    }
}

/// Asks one local URL what is serving it.
protocol ServiceProbing: Sendable {
    func probe(_ url: URL) async -> ServiceLabel
}

// MARK: - Recognition

extension ServiceLabel {
    static func recognizing(status: Int, headers: [String: String], body: Data) -> ServiceLabel {
        ServiceLabel(name: WebsiteName.recognizing(status: status, contentType: headers["content-type"], body: body),
                     isResponding: true)
    }
}

// MARK: - Probe

/// The production probe: the shared `HTTPServiceProbe` with its loopback policy, one plain HTTP GET to a loopback URL
/// with no cookies, credentials or cache, three seconds at most, no more than 64 KiB read, and redirects followed only
/// to the same host and port. Any status is an answer, and a body cut short still names what served it.
extension HTTPServiceProbe: ServiceProbing {
    func probe(_ url: URL) async -> ServiceLabel {
        guard let fetched = await fetch(url) else {
            return ServiceLabel(name: nil, isResponding: false)
        }
        var headers: [String: String] = [:]
        for (name, value) in fetched.response.allHeaderFields {
            guard let name = name as? String, let value = value as? String else { continue }
            headers[name.lowercased()] = value
        }
        return ServiceLabel.recognizing(status: fetched.response.statusCode, headers: headers, body: fetched.body)
    }
}

// MARK: - Feature

/// Website Labels. While a profile runs, each of its rules that opens in a browser is asked what it
/// serves, once when the profile starts running and then every `interval`. A profile's labels go when
/// it stops running.
struct ServiceLabelsFeature: Feature {
    var interval: Duration = .seconds(30)
    @Constant var probe: any ServiceProbing
    @Need(RelayServices.Tunnels.self) var tunnels
    @Offer(RelayServices.ServiceLabels.self) var labels

    func run(_ context: FeatureContext) async throws {
        let board = ServiceLabelBoard()
        let schedule = ServiceProbeSchedule(board: board, probe: probe, interval: interval, context: context)
        let observation = tunnels.$phases.combineLatest(tunnels.$tunnels).sink { phases, profiles in
            schedule.follow(phases: phases, profiles: profiles)
        }
        try context.effect("website label observation", cancel: { observation.cancel() }) {}
        labels.set(board)
    }
}

/// Website Labels' working state: one probing task per running profile, owned by the feature's context,
/// and a semaphore that lets at most four probes run at once.
@MainActor
private final class ServiceProbeSchedule {
    private static let concurrentProbes = 4
    private let board: ServiceLabelBoard
    private let probe: any ServiceProbing
    private let interval: Duration
    private weak var context: FeatureContext?
    private var watching: [UUID: (task: Task<Void, Never>, rules: [UUID], urls: [URL])] = [:]
    private let probes = AsyncSemaphore(slots: concurrentProbes)

    init(board: ServiceLabelBoard, probe: any ServiceProbing, interval: Duration, context: FeatureContext) {
        self.board = board
        self.probe = probe
        self.interval = interval
        self.context = context
    }

    /// Stops watching profiles that are no longer running, dropping their labels, and starts watching
    /// profiles that now run.
    func follow(phases: [UUID: TunnelPhase], profiles: [Tunnel]) {
        let running = profiles.filter { phases[$0.id] == .running }
        let runningIDs = Set(running.map(\.id))
        for (id, entry) in watching where !runningIDs.contains(id) {
            entry.task.cancel()
            watching[id] = nil
            board.clear(entry.rules)
        }
        guard let context, context.isActive else { return }
        for profile in running {
            // A rule bound to another address is not asked, so it never shows "no response" for a refusal.
            let targets = profile.rules.compactMap { rule -> (rule: UUID, url: URL)? in
                guard let url = rule.localBrowserURL, HTTPServiceProbe.isLoopback(url) else { return nil }
                return (rule.id, url)
            }
            if let entry = watching[profile.id] {
                guard entry.urls != targets.map(\.url) else { continue }
                entry.task.cancel()
                watching[profile.id] = nil
                board.clear(entry.rules)
            }
            guard !targets.isEmpty else { continue }
            let task = try? context.task("website labels for profile \(profile.id)") { [weak self] in
                await self?.watch(targets)
            }
            guard let task else { continue }
            watching[profile.id] = (task, targets.map(\.rule), targets.map(\.url))
        }
    }

    private func watch(_ targets: [(rule: UUID, url: URL)]) async {
        while !Task.isCancelled {
            for target in targets {
                await probes.acquire()
                defer { probes.release() }
                guard let context else { return }
                let probe = probe
                // A result that arrives after the profile stopped or the feature was withdrawn is dropped.
                guard let label = try? await context.perform("service probe", { await probe.probe(target.url) }) else {
                    return
                }
                // A probe cut short by its profile stopping reports no response; that is not a finding.
                guard !Task.isCancelled else { return }
                board.record(label, for: target.rule)
            }
            try? await Task.sleep(for: interval)
        }
    }
}
