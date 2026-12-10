import Composition
import ReaderKit

extension Plugin {
    /// RelayBar's side of the reader's remote session: the six contracts over the broker, placed by the reader's tree
    /// beside the session that needs them while it shows remote folders, so they come and go with it. Built in.
    static let readerHostSession = Plugin(builtIn: "reader-host-session", nodes: [
        .at(MacReaderSites.RemoteSession.self) { _ in FeatureNode("host.session") { ReaderHostSessionFeature() } }
    ])
}
