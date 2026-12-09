import Composition
import Foundation
import os
import PreviewSupport
import ReaderCore

/// The library's search text cache, keyed by file. One copy in `PreviewSupport` serves both apps.
public typealias SearchTextCache = KeyedSearchTextCache<PhotoItem.ID>

extension PhotoItem {
  /// The file as library search's sources see it (ReaderCore's `SearchFile`), below `root`, the library's folder on
  /// this Mac: its kind as listed, its content identifier as listed as its stamp (as the search cache has always keyed
  /// it), and its companions, whose content identifiers join its own in the group's stamp.
  func searchFile(root: URL) -> SearchFile {
    SearchFile(file: viewerFile(root: root, stamp: contentID), isArchived: archiveID != nil,
               isCompanion: companionOwnerID != nil,
               companions: companions.map { companion in
                 ViewerFile(id: Self.companionID(companion, rootID: rootID), name: companion.url.lastPathComponent,
                            kind: .file, place: .local(rootID: rootID, root: root, path: companion.relativePath),
                            size: companion.size, modified: companion.modifiedAt, stamp: companion.contentID)
               },
               groupStamp: metadataContentID)
  }

  /// The same, below the library's folder worked out from the file's own path.
  var searchFile: SearchFile { searchFile(root: PDFFileRead.place(of: self).root) }

  private func viewerFile(root: URL, stamp: String) -> ViewerFile {
    let place: ViewerFile.Place = remote.map { .host(source: $0.source.id, path: $0.entry.path) }
      ?? .local(rootID: rootID, root: root, path: relativePath)
    return ViewerFile(id: id, name: name, kind: kind, place: place, size: fileSize, modified: modifiedAt, stamp: stamp)
  }

  /// A companion's id among the files library search reads: its path within the library, as a favourite's key.
  static func companionID(_ companion: AssetFile, rootID: UUID) -> String {
    FavoriteRecord.makeKey(rootID: rootID, relativePath: companion.relativePath)
  }
}

/// What library search reads in one place besides names: the text sources the place's features give, and the place's
/// way to its files, the library's folder on this Mac or the session with a host.
@MainActor final class ReaderSearchPlace {
  let sources: Contributions<SearchTextSourceContribution>
  let local: ReaderLocalAccessFeature?
  let remote: (any RemoteFileReading)?
  init(sources: Contributions<SearchTextSourceContribution>, local: ReaderLocalAccessFeature?, remote: (any RemoteFileReading)?) {
    self.sources = sources; self.local = local; self.remote = remote
  }

  /// The sources as they are now, in order, with this place's access.
  var current: SearchSources {
    SearchSources(entries: sources.entries.sorted { $0.order < $1.order },
                  lend: local.map { local in { try local.borrowSearchRoot($0) } }, remote: remote)
  }
}

/// The text sources of one search, in reading order, and the place's way to the files they read.
struct SearchSources {
  var entries: [SearchTextSourceContribution] = []
  /// Lends the library's folder on this Mac for a batch of reads; nil where nothing is lent.
  var lend: (@MainActor (UUID) throws -> (path: String, lease: ReaderLocalAccessLease))?
  /// The session with the host whose library is searched.
  var remote: (any RemoteFileReading)?
}

/// ReaderCore's `SearchTextAccess` on the Mac, one per search. Library search admits the files it is about to read and
/// lends their folder for each batch; a source reaches only an admitted file, checked against the file as listed, below
/// the lent folder and reached without following a link. A host's companion text comes through the place's session.
final class LibrarySearchAccess: SearchTextAccess, @unchecked Sendable {
  private struct Admitted {
    var files: [String: (asset: AssetFile, owner: PhotoItem)] = [:]
    var folders: [UUID: (prefix: String, count: Int)] = [:]
  }
  private let admitted = OSAllocatedUnfairLock(initialState: Admitted())
  private let remote: (any RemoteFileReading)?

  init(remote: (any RemoteFileReading)?) { self.remote = remote }

  /// Lets sources read these files, and their companions, until they are dismissed.
  func admit(_ photos: [PhotoItem]) {
    admitted.withLock { state in
      for photo in photos {
        state.files[photo.id] = (photo.mediaFile, photo)
        for companion in photo.companions { state.files[PhotoItem.companionID(companion, rootID: photo.rootID)] = (companion, photo) }
      }
    }
  }

  func dismiss(_ photos: [PhotoItem]) {
    admitted.withLock { state in
      for photo in photos {
        state.files[photo.id] = nil
        for companion in photo.companions { state.files[PhotoItem.companionID(companion, rootID: photo.rootID)] = nil }
      }
    }
  }

  /// The library's folder with `rootID` is lent at `path` while a batch reads below it.
  func lent(_ rootID: UUID, path: String) {
    let prefix = path == "/" ? "/" : path + "/"
    admitted.withLock { $0.folders[rootID] = ($0.folders[rootID]?.prefix ?? prefix, ($0.folders[rootID]?.count ?? 0) + 1) }
  }

  func returned(_ rootID: UUID) {
    admitted.withLock { state in
      guard let folder = state.folders[rootID] else { return }
      state.folders[rootID] = folder.count > 1 ? (folder.prefix, folder.count - 1) : nil
    }
  }

  /// An admitted local file of the library, inside its lent folder.
  private func local(_ file: ViewerFile) throws -> (asset: AssetFile, owner: PhotoItem) {
    guard let found = admitted.withLock({ $0.files[file.id] }), found.owner.remote == nil else { throw CancellationError() }
    let prefix = admitted.withLock { $0.folders[found.owner.rootID]?.prefix }
    guard let prefix, found.asset.url.standardizedFileURL.path.localPathRemainder(after: prefix) != nil else {
      throw CancellationError()
    }
    return found
  }

  func bytes(of file: ViewerFile, limit: Int) async throws -> Data {
    let (asset, owner) = try local(file)
    try SearchReadTiming.measure("validation") { try asset.validate() }
    let place: (root: URL, path: String) = asset == owner.mediaFile ? PDFFileRead.place(of: owner)
      : (asset.url.deletingLastPathComponent(), asset.url.lastPathComponent)
    return try SearchReadTiming.measure("read") { try PDFFileRead.read(root: place.root, path: place.path, limit: limit, title: "search") }
  }

  func text(of file: ViewerFile) async throws -> String? {
    try SidecarReader.searchableText(try local(file).asset)
  }

  /// Each companion's text the host gives, nil for one it could not read; a companion too large or not text has
  /// none to give and is left out.
  func hostCompanionText(of file: SearchFile) async -> [String?] {
    guard let remote, let owner = admitted.withLock({ $0.files[file.file.id]?.owner }), owner.remote != nil else { return [] }
    return await remote.companionText(owner).map(\.text).compactMap { text in
      if text.hasPrefix(RelayRemoteClient.unreadableCompanionPrefix) { return .some(nil) }
      if text == RelayRemoteClient.oversizedCompanionText || text == SidecarReader.binaryCompanionText { return nil }
      return .some(text)
    }
  }
}

/// The release probe sums elapsed worker time. Detached file jobs explicitly inherit the observer.
enum SearchReadTiming {
  @TaskLocal static var observe: (@Sendable (String, Duration) -> Void)?
  /// Reports the time spent reading a batch and matching its text.
  @TaskLocal static var observeRead: (@Sendable (Duration, Duration) -> Void)?
  static func start() -> ContinuousClock.Instant? { observe == nil ? nil : .now }
  static func end(_ name: String, _ start: ContinuousClock.Instant?) {
    if let start { observe?(name, start.duration(to: .now)) }
  }
  static func measure<T>(_ name: String, _ body: () throws -> T) rethrows -> T {
    let start = start()
    defer { end(name, start) }
    return try body()
  }
}

/// A document open goes straight to its reader. Search workers park between files until
/// the open finishes or is superseded, without holding the main actor or the root owner.
final class SearchReadPriority: Sendable {
  @TaskLocal static var current: SearchReadPriority?
  private let opening = OSAllocatedUnfairLock(initialState: false)
  func setOpening(_ value: Bool) { opening.withLock { $0 = value } }
  func waitForDocument() async throws {
    while opening.withLock({ $0 }) { try await Task.sleep(for: .milliseconds(2)) }
  }
}
