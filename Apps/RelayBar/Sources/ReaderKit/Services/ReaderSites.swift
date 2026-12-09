import Composition
import Foundation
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
}

/// What a node beside a place's documents is built from.
public struct ReaderDocumentsSite {
    public let place: ReaderPlace
    /// Where a document's comments are kept on this Mac; nil when the tree is only read for where it places plugins.
    public let commentStorage: (@Sendable (URL) -> any CommentStorage)?
}
