import Composition
import Foundation

/// What the user chose in RelayBar's Settings. Saved profiles, history and access grants live in their own stores.
struct RelayBarPreferences: Codable, Equatable {
    var retryLimit = 10
    var automaticallyChecksForUpdates = false
    /// Only plugins the user switched away from their default are stored.
    var plugins = PluginChoices()

    @MainActor
    func validate() throws {
        guard TunnelStore.retryLimitRange.contains(retryLimit) else { throw CompositionError("Invalid SSH retry limit.") }
    }

    /// Read once, the first time the preference document is created.
    @MainActor
    static func legacy(_ defaults: UserDefaults) -> RelayBarPreferences {
        var value = RelayBarPreferences()
        let saved = defaults.object(forKey: "sshRetryLimit.v1") as? Int ?? 10
        value.retryLimit = min(max(saved, TunnelStore.retryLimitRange.lowerBound), TunnelStore.retryLimitRange.upperBound)
        value.automaticallyChecksForUpdates = defaults.bool(forKey: "SUEnableAutomaticChecks")
        return value
    }
}

extension RelayBarPreferences {
    /// A document saved before plugins existed has no `plugins` key and loads with every plugin at its default. One
    /// saved while the Remote Files window had its own preview limits still holds a `previews` key, which is ignored.
    /// A choice saved under a plugin's former id, such as Website Labels' `services`, is read as that plugin's.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        retryLimit = try container.decode(Int.self, forKey: .retryLimit)
        automaticallyChecksForUpdates = try container.decode(Bool.self, forKey: .automaticallyChecksForUpdates)
        plugins = (try container.decodeIfPresent(PluginChoices.self, forKey: .plugins) ?? PluginChoices())
            .renamingFormerIDs(of: RelayBarComposition.plugins.descriptors)
    }
}
