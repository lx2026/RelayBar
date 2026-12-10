import Composition
import Foundation
import PreviewSupport
import ReaderCore

/// Where the reader's tree on this Mac places plugin nodes, in each place it is mounted. A plugin's file names the
/// site; the tree places every plugin of the app's list there and names none.
public enum MacReaderSites {
    /// Beside each place's preview formats, at this Mac's root and in the remote realm.
    public enum Formats: PluginSite { public typealias Environment = ReaderFormatsSite }
    /// Beside each place's documents, at this Mac's root and in the remote realm.
    public enum Documents: PluginSite { public typealias Environment = ReaderDocumentsSite }
    /// Where the reader's remote session gets RelayBar's contracts: placed beside the session, at this Mac's root, while
    /// the reader shows remote folders. A node here comes and goes with the session that needs it.
    public enum RemoteSession: PluginSite { public typealias Environment = Void }
}

/// What a node beside a place's preview formats is built from.
public struct ReaderFormatsSite {
    public let place: ReaderPlace
    /// The catalog of the app's plugins.
    public let kinds: KindCatalog
    /// The running reader's preference document; nil when the tree is only read for where it places plugins.
    let document: ReaderPreferenceDocument?
    /// Whether the site answers as with every Settings > Previews row on, for the check at launch.
    var everySetting = false

    /// The preview format of the Settings > Previews row `id`, with its chosen limit, while the running reader has that
    /// row on; nil while it is off, and whenever the tree is only read for where it places plugins. A plugin's format
    /// node is placed only while this answers, so switching a row reloads that format alone.
    @MainActor
    public func format(_ id: String) -> PreviewDescriptor? {
        if everySetting { return ReaderComposition.descriptors.first { $0.id == id } }
        guard let document, document.preview(id).enabled,
              let base = ReaderComposition.descriptors.first(where: { $0.id == id }) else { return nil }
        return document.descriptor(base)
    }
}

/// What a node beside a place's documents is built from.
public struct ReaderDocumentsSite {
    public let place: ReaderPlace
    /// Where a document's comments are kept on this Mac; nil when the tree is only read for where it places plugins.
    public let commentStorage: (@Sendable (URL) -> any CommentStorage)?
    /// The running reader's preference document; nil when the tree is only read for where it places plugins.
    let document: ReaderPreferenceDocument?
    /// Whether the site answers as with every Settings > Previews row on, for the check at launch.
    var everySetting = false

    /// Whether the running reader has the Settings > Previews row `id` on; false whenever the tree is only read for
    /// where it places plugins.
    @MainActor
    public func isOn(_ id: String) -> Bool { everySetting || (document?.preview(id).enabled ?? false) }
}

public extension MacReaderSites {
    /// Each site of the reader's tree on this Mac, in each place, as it is with every Settings > Previews row on and
    /// comments kept: what the check at launch builds each plugin's nodes from, so a `needs` naming a node a plugin
    /// brings only behind a row that is off is checked all the same (`[Plugin].refusals(at:)`).
    @MainActor
    static func everySetting(kinds: KindCatalog) -> [PluginSiteEnvironment] {
        let storage: @Sendable (URL) -> any CommentStorage = { LocalCommentStorage(root: $0) }
        return [ReaderPlace.localRoot, .remoteRealm].flatMap { place -> [PluginSiteEnvironment] in [
            .site(Formats.self, ReaderFormatsSite(place: place, kinds: kinds, document: nil, everySetting: true)),
            .site(Documents.self, ReaderDocumentsSite(place: place, commentStorage: storage, document: nil, everySetting: true)),
            .site(ReaderSite.self, place),
        ] } + [.site(RemoteSession.self), .site(ReaderActionSite.self)]
    }
}
