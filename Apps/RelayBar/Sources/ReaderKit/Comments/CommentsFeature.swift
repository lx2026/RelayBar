import DocumentReview
import Composition
import Foundation

/// Comments on local documents, present while the Comments plugin is on. Every read and write runs off the main
/// thread under the library's folder access and is joined before the feature finishes unloading.
@MainActor
public final class ReaderCommentsFeature: DocumentCommentServing {
  private let work: ReaderFeatureWork
  private let makeStorage: @Sendable (URL) -> any CommentStorage
  var isActive: Bool { work.isActive }

  init(_ context: FeatureContext, access: ReaderLocalAccessFeature, makeStorage: @escaping @Sendable (URL) -> any CommentStorage) {
    work = ReaderFeatureWork(context, access: access); self.makeStorage = makeStorage
  }
  func cancel() { work.cancel() }

  func read(_ target: DocumentComments.Target, ifChangedSince prior: CommentsSnapshot?) async throws -> CommentsSnapshot? {
    guard case .local(let root) = target.location else { throw CancellationError() }
    let storage = makeStorage(root)
    return try await work.run(roots: [root], rootID: target.rootID) {
      if let prior, try storage.stamp(documentPath: target.path) == prior.stamp { return nil }
      return try storage.read(documentPath: target.path)
    }
  }
  func modified(_ target: DocumentComments.Target) async throws -> Date? {
    guard case .local(let root) = target.location else { throw CancellationError() }
    let storage = makeStorage(root)
    return try await work.run(roots: [root], rootID: target.rootID) { try storage.modified(documentPath: target.path) }
  }
  func apply(_ change: CommentChange, to target: DocumentComments.Target, document: CommentDocumentFacts,
             lines: [String: CommentLineRange]) async throws -> CommentsSnapshot {
    guard case .local(let root) = target.location else { throw CancellationError() }
    let storage = makeStorage(root)
    return try await work.run(roots: [root], rootID: target.rootID) {
      try storage.apply(change, documentPath: target.path, document: document, lines: lines)
    }
  }
}

struct CommentsFeature: Feature {
  @Constant var makeStorage: @Sendable (URL) -> any CommentStorage
  @Need(ReaderServices.LocalAccess.self) var access
  @Contribute(ReaderServices.CommentStores.self) var comments

  func run(_ context: FeatureContext) async throws {
    let feature = ReaderCommentsFeature(context, access: access, makeStorage: makeStorage)
    try context.effect("comments", cancel: { feature.cancel() }) {}
    try comments.add(feature, id: "comments")
  }
}
