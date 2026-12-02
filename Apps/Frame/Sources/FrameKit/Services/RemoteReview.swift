import DocumentReview
import BridgeProtocol
import Foundation
import PreviewSupport

/// Granted by the authenticated connection when the user opens a root. A subfolder listing never widens it.
public struct RemoteReviewLibrary: Equatable, Sendable {
  public let id: UUID
  public let source: BridgeSource
  public let path: String
  public let capabilities: Set<String>
}

protocol RemoteReviewServing: Sendable {
  func openReviewLibrary(source: BridgeSource, path: String) async throws -> ScanResult
  func names(_ library: RemoteReviewLibrary) async throws -> BridgeNames
  func searchLibrary(_ library: RemoteReviewLibrary, query: String) async throws -> SearchProgress
  func comments(_ library: RemoteReviewLibrary, path: String, text: String?, expected: String?) async throws -> BridgeComments
}

extension RelayRemoteClient: RemoteReviewServing {
  func openReviewLibrary(source: BridgeSource, path: String) async throws -> ScanResult {
    try await list(source: source, path: path, openLibrary: true)
  }

  func names(_ library: RemoteReviewLibrary) async throws -> BridgeNames {
    var request = BridgeRequest("names")
    request.libraryID = library.id
    let reply = try await operation(request, replyTimeout: listingTimeout)
    defer { release(reply.jobID) }
    guard let names = reply.asset?.names, names.files.count <= 20_000, names.folders.count <= 3_000,
          names.files.count == names.modified.count else { throw BridgeError("Invalid host index.") }
    var seen = Set<String>()
    for path in names.files + names.folders {
      let parts = path.utf8.split(separator: 47, omittingEmptySubsequences: false)
      guard seen.insert(path).inserted, FrameBridgeEnvironment.validPath(library.path + "/" + path),
            parts.allSatisfy({ !$0.isEmpty && $0.first != 46 }) else { throw BridgeError("Invalid host index path.") }
    }
    return names
  }

  func searchLibrary(_ library: RemoteReviewLibrary, query: String) async throws -> SearchProgress {
    var request = BridgeRequest("search")
    request.libraryID = library.id
    request.query = query
    let response = try await operation(request, replyTimeout: listingTimeout)
    defer { release(response.jobID) }
    guard let result = response.asset?.search, result.hits.count <= 200, (0...20000).contains(result.files),
          (0...3000).contains(result.folders), result.matched >= result.hits.count, result.matched <= result.files
    else { throw BridgeError("Invalid remote search results.") }
    var progress = SearchProgress()
    let prefix = library.path == "/" ? "/" : library.path + "/"
    let rootID = Self.rootID(library.source.id)
    var seen = Set<String>()
    for hit in result.hits {
      let entry = hit.entry, path = entry.path, folder = (path as NSString).deletingLastPathComponent
      guard !entry.directory, entry.size >= 0, FrameBridgeEnvironment.validPath(path), path.hasPrefix(prefix),
            FrameBridgeEnvironment.validName(entry.name), entry.name == (path as NSString).lastPathComponent,
            !FrameReservedNames.isReserved(path: path), seen.insert(path).inserted else { throw BridgeError("Invalid remote search entry.") }
      let match: SearchHit.Match
      if let tier = SearchMatching.Tier(rawValue: hit.rank) { match = .name(tier) }
      else if hit.rank == 4, let snippet = hit.snippet, snippet.count <= 160, let line = hit.line, line >= 1 {
        match = .text(snippet: snippet, line: line)
      } else { throw BridgeError("Invalid remote match.") }
      let modified = ChangeTracking.parse(entry.modified)
      var photo = PhotoItem(id: FavoriteRecord.makeKey(rootID: rootID, relativePath: path), rootID: rootID,
        url: Self.remoteURL(source: library.source.id, path: path), relativePath: path, folderRelativePath: folder,
        name: entry.name, format: .browsing(pathExtension: (entry.name as NSString).pathExtension),
        fileSize: entry.size, createdAt: nil, modifiedAt: modified, fileIdentifier: nil)
      // Opening lists the parent. A thumbnail requested before then uses the usual fingerprint-checked listing renewal.
      photo.remote = RemoteAssetReference(source: library.source, listingID: library.id, entry: entry)
      let relative = folder == library.path ? "" : String(folder.dropFirst(prefix.count))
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

  func comments(_ library: RemoteReviewLibrary, path: String, text: String?, expected: String?) async throws -> BridgeComments {
    var request = BridgeRequest(text == nil ? "readComments" : "saveComments")
    request.libraryID = library.id
    request.path = (library.path == "/" ? "" : library.path) + "/" + (try DocumentResources.normalized(path))
    request.commentText = text
    request.fingerprint = expected
    let reply = try await operation(request, replyTimeout: listingTimeout)
    defer { release(reply.jobID) }
    guard let comments = reply.asset?.comments else { throw BridgeError("Invalid remote comments response.") }
    return comments
  }
}
