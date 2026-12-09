import Composition
import Foundation

/// The kernel's contribution keys the reader's extensions give to while they run: their viewers and the views each
/// app draws them with, tools on a page, file actions, search text sources, details sections and typing fields. A kind
/// is not among them, nor are checks and gallery boards: those are static values of an extension (`ReaderExtension`),
/// read before any feature loads, because a listing on any thread, Settings > Previews with the reader closed, the
/// interface check and the gallery need them.
public enum ReaderKeys {
    public enum FileViewers: ContributionKey { public typealias Entry = FileViewerDefinition }
    public enum ViewerViews: ContributionKey { public typealias Entry = ViewerViewContribution }
    public enum PageTools: ContributionKey { public typealias Entry = PageToolContribution }
    /// A host's realm sees its own actions first, then the app's.
    public enum FileActions: ContributionKey { public typealias Entry = FileActionContribution }
    /// Each place reads its own: this Mac's sources are not a host's, and a host's are not another's.
    public enum SearchTextSources: ContributionKey {
        public typealias Entry = SearchTextSourceContribution
        public static let inherits = false
    }
    public enum DetailsSections: ContributionKey { public typealias Entry = DetailsSectionContribution }
    public enum TypingFields: ContributionKey { public typealias Entry = TypingFieldEntry }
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

    /// The plugins input's own nodes at `place`: each switchable plugin that runs features there, placed with its
    /// declarations, its features mounted while it is on. A plugin whose features the tree places itself runs none
    /// here (its `features` are empty). The Plugins screens list what this places with no change of their own.
    @MainActor func placedFeatures(at place: ReaderPlace, enabled: (PluginDescriptor) -> Bool) -> [FeatureNode] {
        compactMap { plugin in
            guard let descriptor = plugin.shared.plugin else { return nil }
            let features = plugin.features(at: place)
            guard !features.isEmpty else { return nil }
            return FeatureNode.plugin(descriptor, enabled: enabled(descriptor), declares: plugin.shared.declarations) {
                features
            }
        }
    }

    /// What the extensions of `plugin` among these declare wherever the tree places it: their kinds and the kinds
    /// they add to. The tree passes these with the plugin's node, so a place knows them before anything loads.
    func declarations(of plugin: PluginDescriptor) -> [PluginDeclaration] {
        filter { $0.shared.plugin?.id == plugin.id }.flatMap(\.shared.declarations)
    }
}

public extension ReaderExtension {
    /// Its kinds and kind additions, as declarations of the place where its plugin is mounted.
    var declarations: [PluginDeclaration] {
        kinds.map { .declare(ReaderDeclarations.Kinds.self, $0.id) }
            + additions.map { .declare(ReaderDeclarations.KindAdditions.self, $0.id) }
    }
}

public extension Array where Element == ReaderExtension {
    /// The plugin whose extension declares what a file of this name is listed as in `catalog`: the extension of its
    /// kind, or of the addition that lists it. Nil for a kind no plugin switches. Read from the extensions' own
    /// declarations, so the notice for a file whose plugin is off can never name another.
    func plugin(listing name: String, in catalog: KindCatalog) -> PluginDescriptor? {
        let facts = catalog.facts(forName: name)
        if let addition = facts.addition {
            return first { $0.additions.contains { $0.id == addition } }?.plugin
        }
        return first { $0.kinds.contains { $0.id == facts.id } }?.plugin
    }
}
