import Composition
import Foundation

/// What a row of the Plugins list says about one plugin, as drawn: read from the composer's plugins, its choices and
/// the plugin's report, at the last step before drawing. Both apps draw the same rows from the same reading.
public struct PluginRow: Identifiable, Equatable, Sendable {
    public var id: String { plugin.id }
    public let plugin: PluginDescriptor
    /// The global switch.
    public let isOn: Bool
    /// Where the switch's state comes from, such as "plugin default".
    public let source: String
    /// The hosts whose own choice differs from the global one, such as "Off for studio only"; nil when none does.
    public let exceptions: String?
    /// What the plugin is doing; nil when it is on and nothing of it is placed yet.
    public let status: PluginRowStatus?

    /// The words VoiceOver reads for the row, the switch aside: its title, On or Off, the source, the summary and status.
    public var accessibilityLabel: String {
        [plugin.title, isOn ? "On" : "Off", source, plugin.summary, exceptions, status?.text, status?.stillInEffect, status?.notWorking]
            .compactMap { $0 }.joined(separator: ", ")
    }
}

/// One line of state under a plugin: the state of its feature in trouble, a running one or its first, or Off.
public struct PluginRowStatus: Equatable, Sendable {
    /// Every state a row can show, each drawn with its own mark and word.
    public enum Kind: String, CaseIterable, Sendable {
        case running, waiting, changing, failed, stuck, refused, off
    }
    public let kind: Kind
    /// The word, the host it is on where the app has hosts, and the reason: "Failed on studio · reason".
    public let text: String
    /// The feature Retry retries, while it failed. A refusal has none: pressing it could not change the outcome.
    public let retry: String?
    /// What the plugin still does while that feature fails: "Still in effect: Saves data".
    public let stillInEffect: String?
    /// What the plugin declares but does not do until that feature runs again:
    /// "Not working until fixed: Renders .ipynb files (Failed: reason)".
    public let notWorking: String?

    public init(kind: Kind, text: String, retry: String?, stillInEffect: String?, notWorking: String? = nil) {
        self.kind = kind; self.text = text; self.retry = retry; self.stillInEffect = stillInEffect
        self.notWorking = notWorking
    }

    /// A failure a person must see: drawn in ink, not muted.
    public var isTrouble: Bool { kind == .failed || kind == .stuck || kind == .refused }
}

/// A heading of the Plugins list with its rows, in the declared order.
public struct PluginRowGroup: Identifiable, Equatable, Sendable {
    public var id: String { title }
    public let title: String
    public let rows: [PluginRow]
}

extension PluginReport.NodeState.State {
    var rowKind: PluginRowStatus.Kind {
        switch self {
        case .running: .running
        case .waiting: .waiting
        case .changing: .changing
        case .failed: .failed
        case .stuck: .stuck
        case .refused: .refused
        }
    }
}

extension PluginComposer {
    /// The list as drawn: each group in its declared order with its rows.
    public func rows(hostRealms: [String]?, realmTitle: (String) -> String) -> [PluginRowGroup] {
        groups.map { group in
            PluginRowGroup(title: group.title, rows: group.plugins.map { row($0, hostRealms: hostRealms, realmTitle: realmTitle) })
        }
    }

    /// One plugin's row.
    public func row(_ plugin: PluginDescriptor, hostRealms: [String]?, realmTitle: (String) -> String) -> PluginRow {
        PluginRow(plugin: plugin, isOn: isEnabled(plugin), source: effectiveState(for: plugin, in: nil).source.label,
                  exceptions: exceptions(plugin, hostRealms: hostRealms, realmTitle: realmTitle),
                  status: status(plugin, hostRealms: hostRealms, realmTitle: realmTitle))
    }

    /// The hosts' realms a row asks about: the saved hosts where the app keeps them, otherwise the realms that run.
    private func realms(_ hostRealms: [String]?) -> [String] {
        hostRealms ?? graph.nodes.filter(\.isContainer).map(\.id)
    }

    /// The hosts whose own choice differs from the global one.
    func exceptions(_ plugin: PluginDescriptor, hostRealms: [String]?, realmTitle: (String) -> String) -> String? {
        let global = isEnabled(plugin)
        let differing = realms(hostRealms).filter { hostChoice(for: plugin, in: $0) == (global ? .off : .on) }.map(realmTitle)
        guard !differing.isEmpty else { return nil }
        return (global ? "Off for " : "On for ") + differing.formatted() + " only"
    }

    /// The state of its feature in trouble, otherwise a running one or its first, with its place and the reason; Off
    /// when it is off everywhere and nothing of it is placed. Read from the plugin's report.
    ///
    /// The place is named, "Failed on studio", where the app keeps hosts and the feature is in a host's realm, and in
    /// either app whenever the plugin's features stand in more than one place and their states differ.
    func status(_ plugin: PluginDescriptor, hostRealms: [String]?, realmTitle: (String) -> String) -> PluginRowStatus? {
        let members = members(of: plugin).filter { !$0.isContainer }
        guard let node = trouble(in: members) ?? members.first(where: { $0.phase.kind == .running }) ?? members.first else {
            // Off app-wide but on for a host: the host's choice says so, and no "Off" beside it.
            let onSomewhere = realms(hostRealms).contains { hostChoice(for: plugin, in: $0) == .on }
            return isEnabled(plugin) || onSomewhere ? nil : PluginRowStatus(kind: .off, text: "Off", retry: nil, stillInEffect: nil)
        }
        let report = report(of: plugin)
        let state = report.places.flatMap(\.nodes).first { $0.id == node.id } ?? self.state(of: node)
        let places = Set(members.map { $0.container ?? "" })
        let differ = places.count > 1 && Set(members.map(\.kind)).count > 1
        let place: String
        if let realm = node.container, supportsHostChoices || differ {
            place = " on " + realmTitle(realm)
        } else {
            place = node.container == nil && differ ? " app-wide" : ""
        }
        return PluginRowStatus(kind: state.state.rowKind,
                               text: [state.word + place, state.reason].compactMap { $0 }.joined(separator: " · "),
                               retry: state.canRetry ? node.id : nil,
                               stillInEffect: state.isFailing ? report.stillInEffect : nil,
                               notWorking: state.isFailing ? report.notWorking : nil)
    }
}
