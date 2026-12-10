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
  /// The files `reads` can accept: those of its extensions.
  static let asks = SearchFileFilter.extensions(extensions)

  static func reads(_ file: SearchFile) -> Bool {
    !file.file.isOnHost && !file.isArchived && !file.isCompanion && file.file.size <= maximumBytes
      && extensions.contains((file.file.name as NSString).pathExtension.lowercased())
  }

  /// The source: each file read whole as UTF-8, or no text when it is larger than 2 MiB, holds a zero byte or is not
  /// UTF-8. A read throws when the file changed since it was listed or cannot be read.
  @MainActor static func source(_ work: ReaderFeatureWork) -> SearchTextSourceContribution {
    SearchTextSourceContribution(
      id: "documents", order: 0, reads: { reads($0) }, asks: asks,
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

/// The text of PDFs on this Mac, for library search (Task 118), while PDF is on in Settings: off, a PDF is found by
/// name only, as before it had a viewer. Its own source, so text read while it was on is not used once it is off. Each
/// read runs off the main thread, checks through the search's access that the file is as it was listed, stops when
/// cancelled, reads at most `maximumPages` pages and `maximumCharacters` characters, nothing of a locked or damaged
/// file, and lets go of the document before the next file.
enum ReaderPDFText {
  static let maximumBytes = Int64(PreviewLimits.pdf)
  static let maximumCharacters = PreviewLimits.companionBytes
  static let maximumPages = 2_000
  /// The files `reads` can accept: PDFs.
  static let asks = SearchFileFilter.kinds(["pdf"])

  static func reads(_ file: SearchFile) -> Bool {
    !file.file.isOnHost && !file.isArchived && !file.isCompanion && file.file.kind == "pdf"
      && file.file.size <= maximumBytes
  }

  /// A PDF's text from its bytes through the shared reader; nil when it is locked or damaged.
  static func text(_ data: Data) throws -> SearchTextResult? {
    try autoreleasepool {
      try PDFReading.searchText(data: data, maximumCharacters: maximumCharacters, maximumPages: maximumPages)
        .map { SearchTextResult(text: $0) }
    }
  }

  /// The text of the PDF at `path` below `root`, its bytes read as the viewer reads them.
  static func text(root: URL, path: String) throws -> SearchTextResult? {
    try text(PDFFileRead.read(root: root, path: path, limit: Int(maximumBytes), title: "PDF"))
  }

  @MainActor static func source(_ work: ReaderFeatureWork) -> SearchTextSourceContribution {
    let read: @Sendable (SearchFile, any SearchTextAccess) async throws -> SearchTextResult? = { file, access in
      try text(try await access.bytes(of: file.file, limit: Int(maximumBytes)))
    }
    return SearchTextSourceContribution(
      id: "pdf", order: 1, reads: { reads($0) }, asks: asks,
      read: { file, access in try await work.run(roots: []) { try await read(file, access) } },
      batch: { access in { files in try await work.readSearchBatch(files) { try await read($0, access) } } })
  }
}

/// Library search's reader for PDF text on this Mac, mounted while PDF is on in Settings.
struct PDFTextFeature: Feature {
  @Need(ReaderServices.LocalAccess.self) var access
  @Contribute(ReaderKeys.SearchTextSources.self) var text

  func run(_ context: FeatureContext) async throws {
    let work = ReaderFeatureWork(context, access: access)
    try context.effect("pdf text", cancel: { work.cancel() }) {}
    let source = ReaderPDFText.source(work)
    try text.add(source, order: source.order)
  }
}

/// Library search in one place: collects the text sources the place's features give and offers them with the place's
/// way to its files, the folder on this Mac or the session with a host. Like the other media nodes, it waits for its
/// place's files.
struct LibrarySearchFeature: Feature {
  /// The catalog of the reader's plugins: which files are images, videos and documents.
  @Constant var kinds: KindCatalog
  @Need(ReaderServices.MediaSource.self) var source
  @Collect(ReaderKeys.SearchTextSources.self) var sources
  @Offer(ReaderServices.Search.self) var search
  @Offer(ReaderKeys.SearchReads.self) var reads

  func run(_ context: FeatureContext) async throws {
    Self.offer(context, kinds: kinds, source: source, sources: sources, budgets: [], search: search, reads: reads)
  }

  @MainActor static func offer(_ context: FeatureContext, kinds: KindCatalog, source: ReaderMediaSource,
                               sources: Contributions<SearchTextSourceContribution>, budgets: [SearchReadBudget],
                               search: Slot<ReaderSearchPlace>, reads: Slot<any SearchReadPlace>) {
    reads.set(ReaderSearchReadPlace(kinds: kinds, isOnHost: source.isRemote, access: source.access))
    search.set(ReaderSearchPlace(sources: sources, budgets: budgets, local: source.isRemote ? nil : source.access,
                                 remote: source.session.map { MediaRemoteAccess(context, session: $0) }))
  }
}

/// Library search in the remote realm: the same, with what each source may read on a host as the plugins placed there
/// declare it, so a plugin switched for the host reloads it with the budgets that are on.
struct HostLibrarySearchFeature: Feature {
  @Constant var kinds: KindCatalog
  @Need(ReaderServices.MediaSource.self) var source
  @Collect(ReaderKeys.SearchTextSources.self) var sources
  @Offer(ReaderServices.Search.self) var search
  @Offer(ReaderKeys.SearchReads.self) var reads
  @Declared(ReaderDeclarations.SearchReads.self) var budgets

  func run(_ context: FeatureContext) async throws {
    LibrarySearchFeature.offer(context, kinds: kinds, source: source, sources: sources, budgets: budgets,
                               search: search, reads: reads)
  }
}

/// How a source a plugin gives reads in one of the reader's places: each read owned by the feature that gave the
/// source, off the main thread; on this Mac a short run of files in one worker that pauses while a document opens.
struct ReaderSearchReadPlace: SearchReadPlace {
  let kinds: KindCatalog
  let isOnHost: Bool
  let access: ReaderLocalAccessFeature?

  @MainActor func reads(for context: FeatureContext) throws -> SearchReads {
    let work = ReaderFeatureWork(context, access: access)
    try context.effect("search reads", cancel: { work.cancel() }) {}
    let run: @Sendable (@escaping @Sendable () async throws -> SearchTextResult?) async throws -> SearchTextResult? = { read in
      let text = try await work.run(roots: []) { try await read() }
      guard await work.isActive else { throw CancellationError() }
      return text
    }
    // On a host a batch's files are read together, so the host search gathers their reads into few requests.
    guard !isOnHost else {
      return SearchReads(run: run, batch: { files, read in
        try await withThrowingTaskGroup(of: (Int, SearchTextResult?).self) { group in
          for (index, file) in files.enumerated() { group.addTask { (index, try? await run { try await read(file) }) } }
          var values = [SearchTextResult?](repeating: nil, count: files.count)
          for try await (index, value) in group { values[index] = value }
          guard await work.isActive else { throw CancellationError() }
          return values
        }
      })
    }
    return SearchReads(run: run, batch: { files, read in try await work.readSearchBatch(files, read: read) })
  }
}
