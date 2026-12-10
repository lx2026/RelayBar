import DocumentReview
import RemoteHostContracts
import Foundation
import PreviewSupport

/// Granted by the session when the user opens a root. A subfolder listing never widens it.
public struct RemoteReviewLibrary: Equatable, Sendable {
  public let id: UUID
  public let source: HostSource
  public let path: String
}

protocol RemoteReviewing: Sendable {
  func openReviewLibrary(source: HostSource, path: String) async throws -> ScanResult
  func names(_ library: RemoteReviewLibrary) async throws -> HostNames
  func searchLibrary(_ library: RemoteReviewLibrary, query: String) async throws -> SearchProgress
  /// Every file the library's search walk reaches, as the reader lists a host's files, for the search text sources.
  func searchFiles(_ library: RemoteReviewLibrary) async throws -> HostSearchWalk
  /// The bytes of files the walk listed, each only while it is the file the walk saw; nil for one the host did not give.
  func searchRead(_ library: RemoteReviewLibrary, _ reads: [HostSearchRead]) async throws -> [Data?]
  func comments(_ library: RemoteReviewLibrary, path: String, text: String?, expected: String?) async throws -> HostComments
}

extension RelayRemoteClient: RemoteReviewing {
  func openReviewLibrary(source: HostSource, path: String) async throws -> ScanResult {
    try await list(source: source, path: path, openLibrary: true)
  }

  func names(_ library: RemoteReviewLibrary) async throws -> HostNames {
    let names = try await call { try await $0.review.names(libraryID: library.id) }
    guard names.files.count <= 20_000, names.folders.count <= 3_000,
          names.files.count == names.modified.count else { throw HostError("Invalid host index.") }
    var seen = Set<String>()
    for path in names.files + names.folders {
      let parts = path.utf8.split(separator: 47, omittingEmptySubsequences: false)
      guard seen.insert(path).inserted, RemoteFileRules.validPath(library.path + "/" + path),
            parts.allSatisfy({ !$0.isEmpty && $0.first != 46 }) else { throw HostError("Invalid host index path.") }
    }
    return names
  }

  func searchLibrary(_ library: RemoteReviewLibrary, query: String) async throws -> SearchProgress {
    let result = try await call { try await $0.review.search(libraryID: library.id, query: query) }
    guard result.hits.count <= 200, (0...20000).contains(result.files),
          (0...3000).contains(result.folders), result.matched >= result.hits.count, result.matched <= result.files
    else { throw HostError("Invalid remote search results.") }
    var progress = SearchProgress()
    let rootID = Self.rootID(library.source.id)
    var seen = Set<String>()
    for hit in result.hits {
      let entry = hit.entry, path = entry.path, folder = (path as NSString).deletingLastPathComponent
      guard !entry.directory, entry.size >= 0, RemoteFileRules.validPath(path), path.isPath(inside: library.path),
            RemoteFileRules.validName(entry.name), entry.name.isSamePath((path as NSString).lastPathComponent),
            !ReaderReservedNames.isReserved(path: path), seen.insert(path).inserted else { throw HostError("Invalid remote search entry.") }
      let match: SearchHit.Match
      if let tier = SearchMatching.Tier(rawValue: hit.rank) { match = .name(tier) }
      else if hit.rank == 4, let snippet = hit.snippet, snippet.count <= 160, let line = hit.line, line >= 1 {
        match = .text(snippet: snippet, line: line)
      } else { throw HostError("Invalid remote match.") }
      let modified = entry.date
      var photo = PhotoItem(id: FavoriteRecord.makeKey(rootID: rootID, relativePath: path), rootID: rootID,
        url: Self.remoteURL(source: library.source.id, path: path), relativePath: path, folderRelativePath: folder,
        name: entry.name, kind: kinds.facts(forName: entry.name),
        fileSize: entry.size, createdAt: nil, modifiedAt: modified, fileIdentifier: nil)
      // Opening lists the parent. A thumbnail requested before then uses the usual fingerprint-checked listing renewal.
      photo.remote = RemoteAssetReference(source: library.source, listingID: library.id, entry: entry)
      let prefix = library.path == "/" ? "/" : library.path + "/"
      let relative = folder.isSamePath(library.path) ? "" : String(decoding: folder.utf8.dropFirst(prefix.utf8.count), as: UTF8.self)
      let row = SearchHit(photo: photo, match: match, folder: relative, time: modified?.timeIntervalSince1970 ?? 0)
      if row.isTextMatch { progress.textHits.append(row) } else { progress.nameHits.append(row) }
    }
    progress.nameHits.sort(by: SearchHit.nameOrder)
    progress.textHits.sort(by: SearchHit.textOrder)
    progress.covered = result.files
    progress.total = result.files
    progress.isComplete = true
    progress.notice = result.notice
    return progress
  }

  func searchFiles(_ library: RemoteReviewLibrary) async throws -> HostSearchWalk {
    let result = try await call { try await $0.review.searchFiles(libraryID: library.id) }
    let count = result.folders.reduce(0) { $0 + $1.files.count }
    guard count <= 20_000, result.folders.count <= 3_000 else { throw HostError("Invalid remote search files.") }
    let rootID = Self.rootID(library.source.id)
    var walk = HostSearchWalk(notice: result.notice)
    var folders = Set<String>()
    for folder in result.folders {
      let parts = folder.folder.utf8.split(separator: 47, omittingEmptySubsequences: false)
      let parent = folder.folder.isEmpty ? library.path : (library.path == "/" ? "/" : library.path + "/") + folder.folder
      guard folders.insert(folder.folder).inserted, folder.folder.isEmpty || parts.allSatisfy({ !$0.isEmpty && $0.first != 46 }),
            RemoteFileRules.validPath(parent), parent.isSamePath(library.path) || parent.isPath(inside: library.path),
            !ReaderReservedNames.isReserved(path: parent) else { throw HostError("Invalid remote search files.") }
      var names = Set<String>()
      var entries: [HostEntry] = []
      for file in folder.files {
        let path = (parent == "/" ? "/" : parent + "/") + file.name
        guard names.insert(file.name).inserted, RemoteFileRules.validName(file.name), !file.name.hasPrefix("."),
              file.size >= 0, file.modified >= 0, RemoteFileRules.validPath(path) else {
          throw HostError("Invalid remote search files.")
        }
        guard !ReaderReservedNames.isReserved(file.name) else { continue }
        let date = Date(timeIntervalSince1970: TimeInterval(file.modified) / 1_000_000_000)
        entries.append(HostEntry(name: file.name, path: path, directory: false, size: file.size,
                                 modified: HostTime.format(date), date: date))
        walk.reads[path] = HostSearchRead(path: path, size: file.size, modified: file.modified, inode: file.inode)
      }
      walk.files += Self.photos(entries, source: library.source, listingID: library.id, parent: parent, rootID: rootID,
                                limited: false, kinds: kinds).files
    }
    return walk
  }

  func searchRead(_ library: RemoteReviewLibrary, _ reads: [HostSearchRead]) async throws -> [Data?] {
    let replies = try await call { try await $0.review.searchRead(libraryID: library.id, reads: reads) }
    guard replies.count == reads.count else { throw HostError("Invalid remote search read.") }
    return try zip(reads, replies).map { read, reply in
      guard let data = reply.data else { return nil }
      guard Int64(data.count) == read.size else { throw HostError("Invalid remote search read.") }
      return data
    }
  }

  func comments(_ library: RemoteReviewLibrary, path: String, text: String?, expected: String?) async throws -> HostComments {
    let document = (library.path == "/" ? "" : library.path) + "/" + (try DocumentResources.normalized(path))
    return try await call { try await $0.review.comments(libraryID: library.id, document: document, text: text, expected: expected) }
  }
}
