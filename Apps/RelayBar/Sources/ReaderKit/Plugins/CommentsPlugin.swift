import Composition
import ReaderCore

extension ReaderPlugins {
    /// Comments attached to passages of documents, kept beside each document.
    public static let comments = CommentsTool.descriptor
}

extension Plugin {
    /// Comments: drawn by `CommentsViews`. Add Comment and the comment commands are offered from the declaration,
    /// as build 44 showed them whenever the plugin was on; reading and keeping a document's comments needs the place's
    /// `comments` node, so while it is down the commands stay and comments do not work, which the Plugins window says.
    public static let comments = SharedPlugins.comments.adding(
        nodes: [
            .at(MacReaderSites.Documents.self) { site in
                switch site.place {
                case .remoteRealm:
                    FeatureNode("comments") { RemoteCommentsFeature() }
                default:
                    if site.isRunning {
                        FeatureNode("comments") { CommentsFeature(makeStorage: { LocalCommentStorage(root: $0) }) }
                    }
                }
            }
        ])
}
