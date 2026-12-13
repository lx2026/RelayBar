import DocumentReview
import RemoteHostContracts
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
  private struct Conflict: LocalizedError {
    var errorDescription: String? { "Comments changed again on the host. Review them and retry." }
  }
  private let context: FeatureContext
  private let session: any RemoteReviewing
  var isActive: Bool { context.isActive }
  init(context: FeatureContext, session: any RemoteReviewing) { self.context = context; self.session = session }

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
      try await CommentsFile.saving(change, document: document, lines: lines) {
        let before = try await self.readFile(target)
        guard before.state != .unreadable else { throw CommentsError.unreadable }
        return (before.state.file, before.stamp ?? "none")
      } write: { data, version, file in
        let saved = try await self.session.comments(library, path: target.path,
          text: String(decoding: data, as: UTF8.self), expected: version)
        if saved.conflict == true { throw Conflict() }
        guard let stamp = saved.fingerprint else { throw HostError("The host did not confirm the comment save.") }
        return CommentsSnapshot(state: .readable(file), stamp: stamp)
      } conflict: { $0 is Conflict }
    }
  }
}

struct RemoteCommentsFeature: Feature {
  @Need(ReaderServices.RelaySession.self) var session
  @Contribute(ReaderServices.CommentStores.self) var comments
  func run(_ context: FeatureContext) async throws {
    try comments.add(ReaderRemoteComments(context: context, session: session.review), id: "comments")
  }
}
