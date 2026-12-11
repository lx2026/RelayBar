import Composition
import ReaderCore

extension ReaderPlugins {
    /// Comments attached to passages of documents, kept beside each document.
    public static let comments = PluginDescriptor(
        id: "comments",
        title: "Comments",
        summary: "Attach comments to passages of a document. They are saved beside it, for a coding agent or a person with a terminal to read.",
        symbol: "text.bubble",
        isOnByDefault: true,
        group: .pages,
        position: 60
    )
}

extension Plugin {
    /// Comments: a tool on a page (`CommentsTool`), drawn by `CommentsViews`. Add Comment and the comment commands are
    /// offered from the declaration, as build 44 showed them whenever the plugin was on; reading and keeping a
    /// document's comments needs the place's `comments` node, so while it is down the commands stay and comments do not
    /// work, which the Plugins window says.
    public static let comments = Plugin(
        describedBy: ReaderPlugins.comments,
        declares: [.declare(ReaderDeclarations.Comments.self, true, needs: "comments")],
        parts: [CommentsTool.part { context in DocumentComments(context.service(ReaderComposition.self)!) }],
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
