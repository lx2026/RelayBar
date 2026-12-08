import Composition
import DocumentReview
import Foundation
import MarkdownRendering
import PreviewSupport
import RelayTransport

/// Why a path on the host could not be opened, in words a person can act on.
package enum HostFileReason {
  package static func describe(_ error: any Error) -> String {
    switch error as? SFTPError {
    case .noSuchFile: "No such file or folder."
    case .permissionDenied: "Permission denied."
    default: error.localizedDescription
    }
  }
}

/// What Go to opens for a path on the host (Task 117): a folder, or the folder a file is in with that file on show.
package enum PathOpening: Equatable, Sendable {
  case folder(String)
  case file(folder: String, path: String)

  package static func open(_ path: String, files: any RemoteFiles) async throws -> Self {
    let stamp: FileStamp
    do { stamp = try await files.stat(path) } catch {
      throw CompositionError(HostFileReason.describe(error))
    }
    return stamp.directory ? .folder(path) : .file(folder: (path as NSString).deletingLastPathComponent, path: path)
  }
}

/// What the reader does with a tapped link (Task 117), as RelayBar's reader does: Copy on a code block, a jump within
/// the page, HTTP, HTTPS and email links handed to the system, a file beside the page opened in the reader, and a
/// short notice for every other link.
package enum ReaderLink: Equatable, Sendable {
  case copy(Int)
  case anchor(String)
  case external(URL)
  case file(String)
  case refused(String)

  /// Brings the element a jump within the page names into view, or the top of the page for an empty name.
  package static let scrollScript = """
    const target = fragment === '' ? document.body : (document.getElementById(fragment) ?? document.getElementsByName(fragment)[0]);
    target?.scrollIntoView();
    """

  /// `page` is the page's own address, whose path is the document's path on the host.
  package static func classify(_ url: URL, page: URL, token: String) -> Self {
    if !token.isEmpty, let index = MarkdownRenderer.copiedBlockIndex(from: url, referenceToken: token) {
      return .copy(index)
    }
    if url.scheme == page.scheme {
      guard url.host == page.host, url.user == nil, url.port == nil else {
        return .refused(ReaderLinkNotice.refused(url))
      }
      let path = url.path(percentEncoded: false)
      return path == page.path(percentEncoded: false) ? .anchor(url.fragment(percentEncoded: false) ?? "") : .file(path)
    }
    if ReaderLinkNotice.externalSchemes.contains(url.scheme?.lowercased() ?? "") { return .external(url) }
    return .refused(ReaderLinkNotice.refused(url))
  }

  /// A linked file opens when it is a file the reader may show; otherwise the notice names the link as written beside
  /// the page.
  package static func open(_ path: String, from page: String, files: any RemoteFiles) async -> Self {
    let folder = (page as NSString).deletingLastPathComponent
    let prefix = folder == "/" ? "/" : folder + "/"
    let refused = Self.refused(ReaderLinkNotice.missing(path.hasPrefix(prefix) ? String(path.dropFirst(prefix.count)) : path))
    guard !ReaderReservedNames.isReserved(path: path),
      let stamp = try? await files.stat(path), !stamp.directory,
      let target = try? await files.resolve(path), !ReaderReservedNames.isReserved(path: target)
    else { return refused }
    return .file(path)
  }
}

/// Copies a video from the host for playback on the device a mebibyte at a time (Task 117). Each step reports the
/// bytes so far; a cancelled or failed copy leaves nothing behind.
package enum MediaDownload {
  package static let step = 1 << 20

  package static func copy(
    _ source: MediaSource, to file: URL, progress: @escaping @MainActor (Int64) -> Void
  ) async throws {
    do {
      try Data().write(to: file)
      let handle = try FileHandle(forWritingTo: file)
      defer { try? handle.close() }
      var done: Int64 = 0
      while done < source.size {
        let data = try await source.read(offset: done, length: step, interactive: false)
        try Task.checkCancellation()
        try handle.write(contentsOf: data)
        done += Int64(data.count)
        await progress(done)
      }
    } catch {
      try? FileManager.default.removeItem(at: file)
      // A cancel that lands during a read surfaces from the transport as its own error; it is still a cancellation.
      throw Task.isCancelled ? CancellationError() : error
    }
  }
}
