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

/// Each place the reader is mounted, in either app: a plugin's nodes here run wherever the reader does, given the place.
public enum ReaderSite: PluginSite { public typealias Environment = ReaderPlace }

/// What a plugin adds to the reader before any of its nodes loads: its kinds, the extensions it adds to other kinds,
/// its Settings > Previews rows, its checks and gallery boards. A part of a plugin (`Plugin.parts`), the same value in
/// both apps; the viewers, tools, actions, sources and sections it gives come from its nodes at `ReaderSite`.
public struct ReaderExtension: PluginPart, Identifiable {
    public let id: String
    public let settings: [PreviewSetting]
    public let kinds: [FileKindDefinition]
    /// Extensions it adds to kinds other extensions declare, on while its plugin is on.
    public let additions: [KindAddition]
    public let checks: [ReaderCheckContribution]
    public let boards: [GalleryBoardContribution]

    public init(id: String, settings: [PreviewSetting] = [], kinds: [FileKindDefinition] = [],
                additions: [KindAddition] = [], checks: [ReaderCheckContribution] = [], boards: [GalleryBoardContribution] = []) {
        self.id = id; self.settings = settings; self.kinds = kinds; self.additions = additions
        self.checks = checks; self.boards = boards
    }

    /// Its kinds and kind additions as a plugin declares them where it is placed, each holding from the declaration
    /// alone, or a kind needing `viewerNode` when one is named: the node that shows it.
    public func declarations(kindsNeed viewerNode: String? = nil) -> [PluginDeclaration] {
        kinds.map { kind in viewerNode.map { .declare(ReaderDeclarations.Kinds.self, kind.id, needs: $0) }
            ?? .declare(ReaderDeclarations.Kinds.self, kind.id) }
            + additions.map { .declare(ReaderDeclarations.KindAdditions.self, $0.id) }
    }
}

public extension Array where Element == Plugin {
    /// The catalog of every kind and addition these plugins' reader parts declare, in order.
    var catalog: KindCatalog { KindCatalog(plugins: self) }

    /// Every reader part of these plugins, in order.
    var readerExtensions: [ReaderExtension] { flatMap { $0.parts(ReaderExtension.self) } }
}
