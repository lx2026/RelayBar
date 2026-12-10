import Composition
import Foundation
import PreviewSupport
import ReaderCore
import RemoteHostContracts

/// A PDF, read whole and opened by the shared reader, which takes away its untrusted actions and names a lock: from this
/// Mac under the folder's access, from a host through the session's download of originals and its disk cache, the path
/// Open in Default App takes, never the document path. For a tile, the first page of a PDF on this Mac (Task 118).
package struct PDFPreviewFormat: Feature {
    let descriptor: PreviewDescriptor
    package init(descriptor: PreviewDescriptor) { self.descriptor = descriptor }
    @Contribute(ReaderServices.PreviewFormats.self) var previews
    @Need(ReaderServices.LocalAccess.self) var access
    @Need(ReaderServices.MediaSource.self) var source
    @Need(ReaderServices.Thumbnails.self) var thumbnails

    /// Opens on any thread; the reader is handed to the main actor once, and used only there after.
    private struct Opened: @unchecked Sendable { let reading: PDFReading }

    package func run(_ context: FeatureContext) async throws {
        let remote = source.isRemote, session = source.session, access = access, thumbnails = thumbnails
        let limit = Int(descriptor.maximumBytes), title = descriptor.title
        try previews.register(descriptor, in: context) { request in
            try context.checkActive()
            let photo = request.photo
            guard photo.kind == PDFDeclarations.kind.id, (photo.remote != nil) == remote else { throw CompositionError("Preview location changed.") }
            if request.tile, remote { throw CompositionError("Preview unavailable for this file.") }
            let url: URL
            let place: (root: URL, path: String)
            let lease: ReaderLocalAccessLease?
            if remote {
                guard let session else { throw CompositionError("Preview location changed.") }
                url = try await session.files.resolve(photo, allowVideo: false).url
                place = (url.deletingLastPathComponent(), url.lastPathComponent)
                lease = nil
            } else {
                url = photo.url
                place = photo.libraryPlace
                lease = try access.acquire([photo.url], rootID: photo.rootID)
            }
            defer { lease?.release() }
            try context.checkActive()
            if request.tile {
                // A tile's first page is made as an image's thumbnail is: off the main thread, a few at a time, and
                // kept in the thumbnail cache by the file's path, date and size, so a changed file is drawn again.
                let image = try await thumbnails.image(photo, pixels: request.pixels, priority: request.priority,
                                                       cacheImage: request.cacheImage)
                try Task.checkCancellation()
                guard let image else { throw CompositionError("Preview unavailable for this file.") }
                return PreviewResource(ReaderPreviewContent(image: image))
            }
            let read = Task.detached(priority: .userInitiated) { () throws -> Opened in
                // Read whole, so the file is not held open or mapped while it is on show; by its real bytes, at most
                // the limit, stopping when the person moves on.
                let data = try PDFFileRead.read(root: place.root, path: place.path, limit: limit, title: title)
                try Task.checkCancellation()
                return Opened(reading: try PDFReading(data: data))
            }
            let opened = try await withTaskCancellationHandler { try await read.value } onCancel: { read.cancel() }
            try Task.checkCancellation()
            return PreviewResource(ReaderPreviewContent(opened: opened.reading))
        }
    }
}

/// A PDF's bytes read for the viewer and for file search: opened as a Markdown file's bytes are
/// (`DocumentResources.descriptor`, refusing a symbolic link anywhere in the path and anything but a regular file,
/// never blocking on a FIFO), a megabyte at a time, stopping when the task is cancelled; refused once its real bytes
/// pass the limit, whatever size it was listed with; and refused when it changes while it is read, in the words a local
/// document uses. PDFKit is handed the bytes, never the path.
enum PDFFileRead {
    static let chunk = 1 << 20

    /// `path` below `root`, each component checked as the Markdown read checks it.
    static func read(root: URL, path: String, limit: Int, title: String) throws -> Data {
        let fd = try DocumentResources.descriptor(root: root, path: path)
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? handle.close() }
        let over = CompositionError("This file exceeds the \(title) preview limit.")
        let before = try DocumentResources.stamp(fd)
        guard before.1 <= limit else { throw over }
        var data = Data()
        data.reserveCapacity(min(limit, before.1))
        while true {
            try Task.checkCancellation()
            guard let part = try handle.read(upToCount: chunk), !part.isEmpty else { break }
            data.append(part)
            guard data.count <= limit else { throw over }
        }
        guard try DocumentResources.stamp(fd).0 == before.0, data.count == before.1 else {
            throw HostError("File is changing. Retry shortly.")
        }
        return data
    }

    /// The file at `url`, its own name checked: for a host's PDF in the session's cache.
    static func read(_ url: URL, limit: Int, title: String) throws -> Data {
        try read(root: url.deletingLastPathComponent(), path: url.lastPathComponent, limit: limit, title: title)
    }
}

/// The text of PDFs on this Mac, for library search (Task 118), while PDF is on in Settings: off, a PDF is found by
/// name only, as before it had a viewer. Its own source, so text read while it was on is not used once it is off. Each
/// read runs off the main thread, checks through the search's access that the file is as it was listed, stops when
/// cancelled, reads at most `maximumPages` pages and `maximumCharacters` characters, nothing of a locked or damaged
/// file, and lets go of the document before the next file.
enum ReaderPDFText {
  static let maximumBytes = PDFDeclarations.maximumBytes
  static let maximumCharacters = PreviewLimits.companionBytes
  static let maximumPages = 2_000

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
      id: "pdf", order: 1, reads: { reads($0) },
      read: { file, access in try await work.run(roots: []) { try await read(file, access) } },
      batch: { access in { files in try await work.readSearchBatch(files) { try await read($0, access) } } })
  }
}

/// Library search's reader for PDF text on this Mac, mounted while PDF is on in Settings.
package struct PDFTextFeature: Feature {
  package init() {}
  @Need(ReaderServices.LocalAccess.self) var access
  @Contribute(ReaderKeys.SearchTextSources.self) var text

  package func run(_ context: FeatureContext) async throws {
    let work = ReaderFeatureWork(context, access: access)
    try context.effect("pdf text", cancel: { work.cancel() }) {}
    let source = ReaderPDFText.source(work)
    try text.add(source, order: source.order)
  }
}

