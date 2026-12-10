import Composition
import ReaderCore

extension Plugin {
  /// Comments on mobile: a tool on a page (`CommentsTool`) that keeps each document's comments in the host's files,
  /// drawn by `CommentsViews`. Built in: it has no switch on mobile.
  package static let comments = Plugin(builtIn: CommentsTool.id, parts: [CommentsTool.part { _ in ReaderComments() }])
}
