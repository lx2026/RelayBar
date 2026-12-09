import DocumentReview
import RemoteFileProtocol
import Composition
import Foundation

@MainActor protocol DocumentCommentServing: AnyObject {
  var isActive: Bool { get }
  func read(_ target: DocumentComments.Target, ifChangedSince prior: CommentsSnapshot?) async throws -> CommentsSnapshot?
  func modified(_ target: DocumentComments.Target) async throws -> Date?
  func apply(_ change: CommentChange, to target: DocumentComments.Target, document: CommentDocumentFacts,
             lines: [String: CommentLineRange]) async throws -> CommentsSnapshot
}

@MainActor final class ReaderRemoteComments: DocumentCommentServing {
  private let context: FeatureContext
  private let session: any RemoteReviewServing
  var isActive: Bool { context.isActive }
  init(context: FeatureContext, session: any RemoteReviewServing) { self.context = context; self.session = session }

  private func readFile(_ target: DocumentComments.Target) async throws -> CommentsSnapshot {
    guard let library = target.remote else { throw CancellationError() }
    let reply = try await session.comments(library, path: target.path, text: nil, expected: nil)
    guard let stamp = reply.fingerprint else { return CommentsSnapshot(state: .none, stamp: nil) }
    guard let text = reply.text, let file = try? CommentsFile(data: Data(text.utf8)) else {
      return CommentsSnapshot(state: .unreadable, stamp: stamp)
    }
    return CommentsSnapshot(state: .readable(file), stamp: stamp)
  }

  func modified(_ target: DocumentComments.Target) async throws -> Date? { target.modified }

  func read(_ target: DocumentComments.Target, ifChangedSince prior: CommentsSnapshot?) async throws -> CommentsSnapshot? {
    try await context.perform { [self] in
      let current = try await readFile(target)
      return prior?.stamp == current.stamp && prior != nil ? nil : current
    }
  }

  func apply(_ change: CommentChange, to target: DocumentComments.Target, document: CommentDocumentFacts,
             lines: [String: CommentLineRange]) async throws -> CommentsSnapshot {
    guard let library = target.remote else { throw CancellationError() }
    return try await context.perform { [self] in
      for _ in 0..<2 {
        let before = try await readFile(target)
        guard before.state != .unreadable else { throw CommentsError.unreadable }
        var file = before.state.file ?? CommentsFile(document: document)
        try file.apply(change)
        file.update(document: document, lines: lines)
        let text = String(decoding: try file.encoded(), as: UTF8.self)
        try Task.checkCancellation()
        let saved = try await session.comments(library, path: target.path, text: text, expected: before.stamp ?? "none")
        if saved.conflict == true { continue }
        guard let stamp = saved.fingerprint else { throw HostError("The host did not confirm the comment save.") }
        return CommentsSnapshot(state: .readable(file), stamp: stamp)
      }
      throw HostError("Comments changed again on the host. Review them and retry.")
    }
  }
}

struct RemoteCommentsFeature: Feature {
  @Need(ReaderServices.RelaySession.self) var session
  @Contribute(ReaderServices.CommentStores.self) var comments
  func run(_ context: FeatureContext) async throws {
    if let review = session as? any RemoteReviewServing {
      try comments.add(ReaderRemoteComments(context: context, session: review), id: "comments")
    }
  }
}
