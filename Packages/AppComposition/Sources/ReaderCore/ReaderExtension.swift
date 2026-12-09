import Composition
import Foundation

/// The keys the reader's extensions contribute to while they run. A kind is not among them: kinds and their additions
/// are static values of an extension (`ReaderExtension.kinds`, `.additions`), read before any feature loads, because a
/// listing on any thread and Settings > Previews with the reader closed need them.
public enum ReaderKeys {
    public enum FileViewers: ReaderContributionKey { public typealias Entry = FileViewerDefinition }
    public enum ViewerViews: ReaderContributionKey { public typealias Entry = ViewerViewContribution }
    public enum PageTools: ReaderContributionKey { public typealias Entry = PageToolContribution }
    public enum FileActions: ReaderContributionKey { public typealias Entry = FileActionContribution }
    public enum SearchTextSources: ReaderContributionKey { public typealias Entry = SearchTextSourceContribution }
    public enum DetailsSections: ReaderContributionKey { public typealias Entry = DetailsSectionContribution }
    public enum TypingFields: ReaderContributionKey { public typealias Entry = TypingFieldEntry }
    public enum ReaderChecks: ReaderContributionKey { public typealias Entry = ReaderCheckContribution }
    public enum GalleryBoards: ReaderContributionKey { public typealias Entry = GalleryBoardContribution }
}

/// A row of the Mac's Settings > Previews: on or off and a size limit, kept in the reader's preferences under `id`.
public struct PreviewSetting: Sendable, Identifiable, Equatable {
    public let id: String
    public let title: String
    public let maximumBytes: Int64
    public let order: Int
    public init(id: String, title: String, maximumBytes: Int64, order: Int) {
        self.id = id; self.title = title; self.maximumBytes = maximumBytes; self.order = order
    }
}

/// Where the reader is mounted: this Mac's root, RelayBar's remote realm, or one host's realm on mobile.
public enum ReaderPlace: Hashable, Sendable { case localRoot, remoteRealm, host(UUID) }

/// One capability, the same value in both apps. Its kinds, the extensions it adds to other kinds, settings, checks and
/// boards are static, read before any feature loads; its viewers, tools, actions, sources and sections come from the
/// features it runs.
public struct ReaderExtension: Sendable, Identifiable {
    public let id: String
    /// Switchable on the Plugins screen; nil when built in.
    public let plugin: PluginDescriptor?
    public let settings: [PreviewSetting]
    public let kinds: [FileKindDefinition]
    /// Extensions it adds to kinds other extensions declare, on while its plugin is on.
    public let additions: [KindAddition]
    public let checks: [ReaderCheckContribution]
    public let boards: [GalleryBoardContribution]
    /// The features it runs in each place the reader is mounted.
    public let features: @MainActor @Sendable (ReaderPlace) -> [FeatureNode]

    public init(id: String, plugin: PluginDescriptor? = nil, settings: [PreviewSetting] = [], kinds: [FileKindDefinition] = [],
                additions: [KindAddition] = [], checks: [ReaderCheckContribution] = [], boards: [GalleryBoardContribution] = [],
                features: @escaping @MainActor @Sendable (ReaderPlace) -> [FeatureNode] = { _ in [] }) {
        self.id = id; self.plugin = plugin; self.settings = settings; self.kinds = kinds; self.additions = additions
        self.checks = checks
        self.boards = boards; self.features = features
    }
}

/// The same extension with the app's half: its views and any action only that app has. Each app declares its list
/// where its tree is declared; one line mounts one plugin.
public struct ReaderPlugin: Sendable, Identifiable {
    public let shared: ReaderExtension
    public let appFeatures: @MainActor @Sendable (ReaderPlace) -> [FeatureNode]
    public init(shared: ReaderExtension, appFeatures: @escaping @MainActor @Sendable (ReaderPlace) -> [FeatureNode] = { _ in [] }) {
        self.shared = shared; self.appFeatures = appFeatures
    }
    public var id: String { shared.id }

    /// Everything the plugin runs at `place`: the shared features, then the app's.
    @MainActor public func features(at place: ReaderPlace) -> [FeatureNode] { shared.features(place) + appFeatures(place) }
}

public extension Array where Element == ReaderPlugin {
    /// The catalog of every kind and addition these plugins declare, in order.
    var catalog: KindCatalog { KindCatalog(extensions: map(\.shared)) }
}
