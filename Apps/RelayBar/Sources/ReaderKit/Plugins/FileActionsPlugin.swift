import Composition
import ReaderCore

extension Plugin {
    /// The reader's file actions, RelayBar's own and those both apps offer, as a built-in plugin at the reader's root;
    /// the remote realm sees them after its own.
    public static let fileActions = Plugin(builtIn: "file-actions", nodes: [
        .at(ReaderSite.self) { place in
            if place == .localRoot { FeatureNode("file-actions") { LibraryActionsFeature() } }
        }
    ])
}
