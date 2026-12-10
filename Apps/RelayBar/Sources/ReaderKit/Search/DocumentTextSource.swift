import Composition
import DocumentReview
import Foundation
import PreviewSupport
import ReaderCore

/// The text of Markdown and plain-text files on this Mac, for library search. Core: no plugin switches it off. Each
/// read is owned work of the feature that gave the source, so it is joined before that feature finishes unloading.
enum ReaderDocumentText {
  /// Markdown, and plain text; HTML, JSON, CSV and code match by name only.
  static let extensions = SearchTextMatch.extensions
  /// The largest file whose text is searched.
  static let maximumBytes = Int64(PreviewLimits.companionBytes)

  static func reads(_ file: SearchFile) -> Bool {
    !file.file.isOnHost && !file.isArchived && !file.isCompanion && file.file.size <= maximumBytes
      && extensions.contains((file.file.name as NSString).pathExtension.lowercased())
  }

  /// The source: each file read whole as UTF-8, or no text when it is larger than 2 MiB, holds a zero byte or is not
  /// UTF-8. A read throws when the file changed since it was listed or cannot be read.
  @MainActor static func source(_ work: ReaderFeatureWork) -> SearchTextSourceContribution {
    SearchTextSourceContribution(
      id: "documents", order: 0, reads: { reads($0) },
      read: { file, access in
        try await work.run(roots: []) { try await access.text(of: file.file).map { SearchTextResult(text: $0) } }
      },
      batch: { access in
        { files in try await work.readSearchBatch(files) { file in try await access.text(of: file.file).map { SearchTextResult(text: $0) } } }
      })
  }
}

/// Library search's reader for document text on this Mac, mounted once at the root.
struct DocumentTextFeature: Feature {
  @Need(ReaderServices.LocalAccess.self) var access
  @Contribute(ReaderKeys.SearchTextSources.self) var text

  func run(_ context: FeatureContext) async throws {
    let work = ReaderFeatureWork(context, access: access)
    try context.effect("document text", cancel: { work.cancel() }) {}
    let source = ReaderDocumentText.source(work)
    try text.add(source, order: source.order)
  }
}

/// Library search in one place: collects the text sources the place's features give and offers them with the place's
/// way to its files, the folder on this Mac or the session with a host. Like the other media nodes, it waits for its
/// place's files.
struct LibrarySearchFeature: Feature {
  @Need(ReaderServices.MediaSource.self) var source
  @Collect(ReaderKeys.SearchTextSources.self) var sources
  @Offer(ReaderServices.Search.self) var search

  func run(_ context: FeatureContext) async throws {
    search.set(ReaderSearchPlace(sources: sources, local: source.isRemote ? nil : source.access,
                                 remote: source.session.map { MediaRemoteAccess(context, session: $0) }))
  }
}
