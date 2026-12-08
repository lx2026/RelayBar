import Composition
import Foundation
import PreviewSupport

/// The text of Markdown and plain-text files on this Mac, for library search. Core: no plugin switches it off. Each
/// read is owned work under the folder access the realm holds, so it is joined before the feature finishes unloading.
@MainActor final class ReaderDocumentTextFeature: BatchedSearchTextSource {
  /// Markdown, and plain text; HTML, JSON, CSV and code match by name only.
  nonisolated static let extensions = SearchTextMatch.extensions
  /// The largest file whose text is searched.
  nonisolated static let maximumBytes = Int64(PreviewLimits.companionBytes)

  private let work: ReaderFeatureWork
  var isActive: Bool { work.isActive }
  init(_ context: FeatureContext, access: ReaderLocalAccessFeature) {
    work = ReaderFeatureWork(context, access: access)
  }
  func cancel() { work.cancel() }

  nonisolated static func reads(_ photo: PhotoItem) -> Bool {
    photo.remote == nil && photo.archiveID == nil && photo.companionOwnerID == nil && photo.fileSize <= maximumBytes
      && extensions.contains((photo.name as NSString).pathExtension.lowercased())
  }

  nonisolated let rule = SearchTextRule(source: "documents", reads: { ReaderDocumentTextFeature.reads($0) },
                                        stamp: { $0.mediaFile.contentID })

  let supportsBatches = true
  func readBatch(_ photos: [PhotoItem]) async throws -> [SearchTextRead?] {
    try await work.readSearchBatch(photos) {
      { photo in try SidecarReader.searchableText(photo.mediaFile).map { SearchTextRead(text: $0) } }
    }
  }

  /// The whole file as UTF-8 text, or nil when it is larger than 2 MiB, holds a zero byte or is not UTF-8. Throws when
  /// the file changed since it was listed or cannot be read.
  func read(_ photo: PhotoItem) async throws -> SearchTextRead? {
    let file = photo.mediaFile
    let text = try await work.run(roots: [photo.url], rootID: photo.rootID) { try SidecarReader.searchableText(file) }
    return text.map { SearchTextRead(text: $0) }
  }
}

/// Library search's reader for document text on this Mac, mounted once at the root.
struct DocumentTextFeature: Feature {
  @Need(ReaderServices.LocalAccess.self) var access
  @Offer(ReaderServices.DocumentText.self) var text

  func run(_ context: FeatureContext) async throws {
    let feature = ReaderDocumentTextFeature(context, access: access)
    try context.effect("document text", cancel: { feature.cancel() }) {}
    text.set(feature)
  }
}
