import Foundation

/// An optional part of an app that a person may switch on or off. It names no features: the tree places it with
/// `FeatureNode.plugin(_:enabled:build:fallback:)`, and the runtime stamps the nodes it mounts there.
public struct PluginDescriptor: Identifiable, Equatable, Sendable {
    /// The stable key stored in the person's choices.
    public let id: String
    public let title: String
    /// One sentence saying what the plugin adds.
    public let summary: String
    /// An SF Symbol name.
    public let symbol: String
    public let isOnByDefault: Bool
    /// The heading the Plugins screen lists it under, which declares its own place among the headings.
    public let group: PluginHeading
    /// Its place within its heading: a smaller position comes first. Declared here, so the order the screen shows
    /// never follows where the tree happens to place the plugin.
    public let position: Int
    /// Plugins that must be on, in the same realm or one enclosing it, for this one's nodes to mount.
    public let requires: [String]
    /// Ids this plugin was stored under in earlier versions; a saved choice under one of them is read as this plugin's.
    public let formerIDs: [String]

    /// Declares a plugin.
    public init(id: String, title: String, summary: String, symbol: String, isOnByDefault: Bool, group: PluginHeading,
                position: Int, requires: [String] = [], formerIDs: [String] = []) {
        self.id = id
        self.title = title
        self.summary = summary
        self.symbol = symbol
        self.isOnByDefault = isOnByDefault
        self.group = group
        self.position = position
        self.requires = requires
        self.formerIDs = formerIDs
    }
}

/// A heading the Plugins screen lists plugins under, with its place among the headings: a smaller position comes first.
/// Each heading is declared once, here or beside the plugins that use it, and both apps list the same headings in the
/// same order.
public struct PluginHeading: Hashable, Sendable {
    public let title: String
    public let position: Int

    public init(title: String, position: Int) {
        self.title = title
        self.position = position
    }

    public static let previews = PluginHeading(title: "Previews", position: 10)
    public static let pages = PluginHeading(title: "Pages", position: 20)
    public static let network = PluginHeading(title: "Network", position: 30)
    public static let files = PluginHeading(title: "Files", position: 40)
    public static let appearance = PluginHeading(title: "Appearance", position: 50)
}

/// The person's plugin choices, stored as overrides of each plugin's default.
/// Encodes as a plain JSON object of plugin ids, such as `{"services": true}`.
public struct PluginChoices: Codable, Equatable, Sendable {
    /// The plugins whose state differs from their default, and any pinned choice.
    public private(set) var overrides: [String: Bool]

    /// No overrides: every plugin follows its default.
    public init() {
        overrides = [:]
    }

    /// Whether the plugin is on, after any override.
    public func isEnabled(_ plugin: PluginDescriptor) -> Bool {
        overrides[plugin.id] ?? plugin.isOnByDefault
    }

    /// Records a choice. A choice equal to the default removes the override instead of storing it.
    public mutating func set(_ plugin: PluginDescriptor, enabled: Bool) {
        if enabled == plugin.isOnByDefault {
            overrides[plugin.id] = nil
        } else {
            overrides[plugin.id] = enabled
        }
    }

    /// Records a choice and keeps it even when it equals the default, for a plugin whose default
    /// can differ from one launch to the next.
    public mutating func pin(_ plugin: PluginDescriptor, enabled: Bool) {
        overrides[plugin.id] = enabled
    }

    /// Drops whatever is stored under `id`, such as the choice of a plugin that no longer exists.
    public mutating func remove(_ id: String) {
        overrides[id] = nil
    }

    /// The same choices with each plugin's former ids read as its own. A choice already stored under the current id wins.
    public func renamingFormerIDs(of catalog: [PluginDescriptor]) -> PluginChoices {
        var next = self
        for plugin in catalog {
            for former in plugin.formerIDs {
                guard let value = next.overrides.removeValue(forKey: former) else { continue }
                if next.overrides[plugin.id] == nil { next.overrides[plugin.id] = value }
            }
        }
        return next
    }

    /// Reads a plain object of plugin ids.
    public init(from decoder: Decoder) throws {
        overrides = try decoder.singleValueContainer().decode([String: Bool].self)
    }

    /// Writes a plain object of plugin ids.
    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(overrides)
    }
}
