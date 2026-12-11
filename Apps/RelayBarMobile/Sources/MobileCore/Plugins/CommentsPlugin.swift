import Composition
import DocumentReview
import ReaderCore

/// Stable reference wrapper for a host's `ReviewFiles`, giving each offered `CommentAccess` an object identity.
package final class ReviewAccess: ReviewFiles {
  private let base: any ReviewFiles
  package init(_ base: any ReviewFiles) { self.base = base }
  package func comments(for path: String) async throws -> CommentsFile? {
    try await base.comments(for: path)
  }
  package func apply(_ change: CommentChange, for path: String, facts: CommentDocumentFacts,
                     lines: [String: CommentLineRange]) async throws -> CommentsFile {
    try await base.apply(change, for: path, facts: facts, lines: lines)
  }
}

/// The host's comments storage while the Comments plugin's node is active in the host's realm.
package enum CommentAccess: ServiceKey {
  package typealias Value = any ReviewFiles
}

struct MobileCommentsFeature: Feature {
  @Need(Files.self) var files
  @Offer(CommentAccess.self) var access

  func run(_ context: FeatureContext) async throws {
    if let review = files.reviewFiles { access.set(ReviewAccess(review)) }
  }
}

extension Plugin {
  /// Comments on mobile: the shared switchable plugin, offering the host's review files through its `comments` node
  /// so switching Comments off for a host (or a failed node) hides comments on that host.
  package static let comments = SharedPlugins.comments.adding(
    nodes: [
      .at(MobileSites.HostFiles.self) { _ in
        [FeatureNode("comments") { MobileCommentsFeature() }]
      }
    ])
}
