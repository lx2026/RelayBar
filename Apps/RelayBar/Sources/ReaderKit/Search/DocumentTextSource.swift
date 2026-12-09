import Composition
import DocumentReview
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

  /// A file's searchable text: the file read as UTF-8.
  nonisolated static func text(_ photo: PhotoItem) throws -> SearchTextRead? {
    try SidecarReader.searchableText(photo.mediaFile).map { SearchTextRead(text: $0) }
  }

  nonisolated let rule = SearchTextRule(source: "documents", reads: { ReaderDocumentTextFeature.reads($0) },
                                        stamp: { $0.mediaFile.contentID })

  let supportsBatches = true
  func readBatch(_ photos: [PhotoItem]) async throws -> [SearchTextRead?] {
    try await work.readSearchBatch(photos) {
      { photo in try ReaderDocumentTextFeature.text(photo) }
    }
  }

  /// The whole file as UTF-8 text, or nil when it is larger than 2 MiB, holds a zero byte or is not UTF-8. Throws when
  /// the file changed since it was listed or cannot be read.
  func read(_ photo: PhotoItem) async throws -> SearchTextRead? {
    let photo = photo
    return try await work.run(roots: [photo.url], rootID: photo.rootID) { try ReaderDocumentTextFeature.text(photo) }
  }
}

/// Library search's reader for document text on this Mac, mounted once at the root.
struct DocumentTextFeature: Feature {
  @Need(ReaderServices.LocalAccess.self) var access
  @Contribute(ReaderServices.SearchTextSources.self) var text

  func run(_ context: FeatureContext) async throws {
    let feature = ReaderDocumentTextFeature(context, access: access)
    try context.effect("document text", cancel: { feature.cancel() }) {}
    try text.add(feature, id: feature.rule.source, order: 0)
  }
}

/// The text of PDFs on this Mac, for library search (Task 118), while PDF is on in Settings: off, a PDF is found by
/// name only, as before it had a viewer. Its own source, so text read while it was on is not used once it is off. Each
/// read runs off the main thread under the folder's access, checks the file is as it was listed, stops when cancelled,
/// reads at most `maximumPages` pages and `maximumCharacters` characters, nothing of a locked or damaged file, and lets
/// go of the document before the next file.
@MainActor final class ReaderPDFTextFeature: BatchedSearchTextSource {
  nonisolated static let maximumBytes = Int64(PreviewLimits.pdf)
  nonisolated static let maximumCharacters = PreviewLimits.companionBytes
  nonisolated static let maximumPages = 2_000

  private let work: ReaderFeatureWork
  var isActive: Bool { work.isActive }
  init(_ context: FeatureContext, access: ReaderLocalAccessFeature) {
    work = ReaderFeatureWork(context, access: access)
  }
  func cancel() { work.cancel() }

  nonisolated static func reads(_ photo: PhotoItem) -> Bool {
    photo.remote == nil && photo.archiveID == nil && photo.companionOwnerID == nil && photo.format == .pdf
      && photo.fileSize <= maximumBytes
  }

  /// A PDF's text through the shared reader; nil when it is locked or damaged. Throws when the file changed since it
  /// was listed, or the search was cancelled.
  nonisolated static func text(_ photo: PhotoItem) throws -> SearchTextRead? {
    try photo.mediaFile.validate()
    let place = PDFFileRead.place(of: photo)
    return try text(root: place.root, path: place.path)
  }

  /// The text of the PDF at `path` below `root`, its bytes read as the viewer reads them.
  nonisolated static func text(root: URL, path: String) throws -> SearchTextRead? {
    let data = try PDFFileRead.read(root: root, path: path, limit: Int(maximumBytes), title: "PDF")
    return try autoreleasepool {
      try PDFReading.searchText(data: data, maximumCharacters: maximumCharacters, maximumPages: maximumPages)
        .map { SearchTextRead(text: $0) }
    }
  }

  nonisolated let rule = SearchTextRule(source: "pdf", reads: { ReaderPDFTextFeature.reads($0) },
                                        stamp: { $0.mediaFile.contentID })

  let supportsBatches = true
  func readBatch(_ photos: [PhotoItem]) async throws -> [SearchTextRead?] {
    try await work.readSearchBatch(photos) {
      { photo in try ReaderPDFTextFeature.text(photo) }
    }
  }

  func read(_ photo: PhotoItem) async throws -> SearchTextRead? {
    let photo = photo
    return try await work.run(roots: [photo.url], rootID: photo.rootID) { try ReaderPDFTextFeature.text(photo) }
  }
}

/// Library search's reader for PDF text on this Mac, mounted while PDF is on in Settings.
struct PDFTextFeature: Feature {
  @Need(ReaderServices.LocalAccess.self) var access
  @Contribute(ReaderServices.SearchTextSources.self) var text

  func run(_ context: FeatureContext) async throws {
    let feature = ReaderPDFTextFeature(context, access: access)
    try context.effect("pdf text", cancel: { feature.cancel() }) {}
    try text.add(feature, id: feature.rule.source, order: 1)
  }
}

/// Library search in one place: collects the text sources the place's features give and offers them together. Like
/// the other media nodes, it waits for its place's files.
struct LibrarySearchFeature: Feature {
  @Need(ReaderServices.MediaSource.self) var source
  @Collect(ReaderServices.SearchTextSources.self) var sources
  @Offer(ReaderServices.Search.self) var search

  func run(_ context: FeatureContext) async throws { search.set(sources) }
}
