import Composition
import Foundation
import os
import PreviewSupport
import ReaderCore
import RemoteHostContracts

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
  let budgets: [SearchReadBudget]
  let local: ReaderLocalAccessFeature?
  let remote: (any RemoteFileReading)?
  init(sources: Contributions<SearchTextSourceContribution>, budgets: [SearchReadBudget] = [], local: ReaderLocalAccessFeature?,
       remote: (any RemoteFileReading)?) {
    self.sources = sources; self.budgets = budgets; self.local = local; self.remote = remote
  }

  /// The sources as they are now, in order, with this place's access.
  var current: SearchSources {
    SearchSources(entries: sources.entries.sorted { $0.order < $1.order },
                  lend: local.map { local in { try local.borrowSearchRoot($0) } }, remote: remote, budgets: budgets)
  }
}

/// The text sources of one search, in reading order, and the place's way to the files they read.
struct SearchSources {
  var entries: [SearchTextSourceContribution] = []
  /// Lends the library's folder on this Mac for a batch of reads; nil where nothing is lent.
  var lend: (@MainActor (UUID) throws -> (path: String, lease: ReaderLocalAccessLease))?
  /// The session with the host whose library is searched.
  var remote: (any RemoteFileReading)?
  /// What each source may read on a host beyond the folders already listed, as its plugin declares it.
  var budgets: [SearchReadBudget] = []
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
  /// Set for a host search whose walk listed files; nil elsewhere.
  private let hostReads: HostSearchReads?
  private let scratch = ScratchRegions()

  /// Called in tests between opening a file and checking it, to change the file in that window.
  private let afterOpening: (@Sendable () throws -> Void)?

  init(remote: (any RemoteFileReading)?, hostReads: HostSearchReads? = nil, afterOpening: (@Sendable () throws -> Void)? = nil) {
    self.remote = remote; self.hostReads = hostReads; self.afterOpening = afterOpening
  }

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


  /// The file's bytes, read below its library's folder with every folder between checked and no link followed, into
  /// memory they own: a PDF document made from them may outlive the read. The file is opened first, then checked
  /// against the file as listed, and the open file must be the very entry that was checked: a regular file of
  /// exactly the listed size, on the same device and inode as its path names. A file swapped for another at any
  /// point before the check is refused.
  func bytes(of file: ViewerFile, limit: Int) async throws -> Data {
    if file.isOnHost { return try await hostFile(file, limit: limit) }
    return try read(file, limit: limit, lent: false)
  }

  /// A host file's bytes, read by the host search's own reads where its walk listed the file.
  private func hostFile(_ file: ViewerFile, limit: Int) async throws -> Data {
    guard let data = try await hostBytes(of: file, limit: limit) else { throw CompositionError("This file exceeds the search limit.") }
    return data
  }

  /// The same, read into one of this search's scratch regions, given back when the bytes are dropped. Only Prompt
  /// Search reads this way, as it read PNGs into its own per-search buffers at build 44: it copies the text chunks out
  /// and drops the bytes before its read returns.
  func lentBytes(of file: ViewerFile, limit: Int) async throws -> Data {
    if file.isOnHost { return try await hostFile(file, limit: limit) }
    return try read(file, limit: limit, lent: true)
  }

  /// How many scratch regions this search has mapped: at most one per read lent bytes at the same moment.
  var scratchRegionCount: Int { scratch.mapped }

  private func read(_ file: ViewerFile, limit: Int, lent: Bool) throws -> Data {
    let (asset, owner) = try local(file)
    let place: (root: URL, path: String) = asset == owner.mediaFile ? PDFFileRead.place(of: owner)
      : (asset.url.deletingLastPathComponent(), asset.url.lastPathComponent)
    let fd = try SearchReadTiming.measure("validation") { () throws -> Int32 in
      let fd = try DocumentResources.descriptor(root: place.root, path: place.path)
      do {
        try afterOpening?()
        try asset.validate()
        try Self.identify(fd, as: asset)
        return fd
      } catch {
        close(fd)
        throw error
      }
    }
    defer { close(fd) }
    return try SearchReadTiming.measure("read") {
      let before = try DocumentResources.stamp(fd)
      guard before.1 <= limit else { throw CompositionError("This file exceeds the search limit.") }
      guard before.1 > 0 else { return Data() }
      // A PNG larger than a scratch region is read as build 44 read it (`mappedIfSafe`): mapped from the file opened
      // and identified above where the volume is local and fixed, otherwise read into memory of its own, so a share
      // or a disk that goes away mid-read cannot take the mapping with it.
      let oversized = lent && before.1 > ScratchRegions.capacity
      if oversized && Self.mayMap(fd) { return try Self.map(fd, count: before.1, stamp: before.0) }
      let useScratch = lent && !oversized
      let region = useScratch ? try scratch.take() : UnsafeMutableRawPointer.allocate(byteCount: before.1, alignment: 16)
      let scratch = scratch
      let giveBack = { useScratch ? scratch.give(region) : region.deallocate() }
      do {
        var offset = 0
        while offset < before.1 {
          try Task.checkCancellation()
          let count = Darwin.read(fd, region + offset, before.1 - offset)
          if count < 0, errno == EINTR { continue }
          guard count > 0 else { throw AssetError("File could not be read completely.") }
          offset += count
        }
        guard try DocumentResources.stamp(fd).0 == before.0 else { throw HostError("File is changing. Retry shortly.") }
      } catch {
        giveBack()
        throw error
      }
      return Data(bytesNoCopy: region, count: before.1, deallocator: .custom { _, _ in giveBack() })
    }
  }

  /// How many lent reads were mapped from their file because they were larger than a scratch region.
  static let mappedReads = OSAllocatedUnfairLock(initialState: 0)

  /// Whether a file on this descriptor's volume may be mapped, as `mappedIfSafe` decides: only on a local volume that
  /// is not removable. Tests replace the answer to read a file as if it were on a share.
  static let volumeAllowsMapping = OSAllocatedUnfairLock<(@Sendable (statfs) -> Bool)?>(initialState: nil)

  static func mayMap(_ fd: Int32) -> Bool {
    var volume = statfs()
    guard fstatfs(fd, &volume) == 0 else { return false }
    if let answer = volumeAllowsMapping.withLock({ $0 }) { return answer(volume) }
    return mayMap(volumeFlags: volume.f_flags)
  }

  /// Local and not removable: a network share or a removable disk is read instead.
  static func mayMap(volumeFlags flags: UInt32) -> Bool {
    flags & UInt32(MNT_LOCAL) != 0 && flags & UInt32(MNT_REMOVABLE) == 0
  }

  /// The open file's bytes as a read-only mapping, unmapped when the bytes are dropped; refused if the file changed
  /// while it was mapped.
  private static func map(_ fd: Int32, count: Int, stamp: String) throws -> Data {
    let address = mmap(nil, count, PROT_READ, MAP_PRIVATE, fd, 0)
    guard let address, address != MAP_FAILED else { throw AssetError("File could not be read completely.") }
    guard (try? DocumentResources.stamp(fd).0) == stamp else {
      munmap(address, count)
      throw HostError("File is changing. Retry shortly.")
    }
    mappedReads.withLock { $0 += 1 }
    return Data(bytesNoCopy: address, count: count, deallocator: .custom { pointer, size in munmap(pointer, size) })
  }

  /// The open file is the listed one: regular, of exactly its listed size, and the entry its path names now.
  private static func identify(_ fd: Int32, as asset: AssetFile) throws {
    var opened = stat(), listed = stat()
    guard fstat(fd, &opened) == 0, lstat(asset.url.path, &listed) == 0, opened.st_mode & S_IFMT == S_IFREG,
          Int64(opened.st_size) == asset.size, opened.st_dev == listed.st_dev, opened.st_ino == listed.st_ino else {
      throw AssetError("\(asset.relativePath) changed since it was scanned.")
    }
  }

  /// A document's or companion's whole text, read through `bytes(of:limit:)` and so checked as every source's bytes
  /// are; nil for one over 2 MiB, with a zero byte or not UTF-8.
  func text(of file: ViewerFile) async throws -> String? {
    if file.isOnHost {
      guard file.size <= Int64(SidecarReader.maximumBytes) else { return nil }
      return SidecarReader.searchableText(data: try await hostFile(file, limit: SidecarReader.maximumBytes))
    }
    let asset = try local(file).asset
    guard asset.size <= SidecarReader.maximumBytes else {
      try SearchReadTiming.measure("validation") { try asset.validate() }
      return nil
    }
    return SidecarReader.searchableText(data: try await bytes(of: file, limit: SidecarReader.maximumBytes))
  }

  /// Each companion's text as both apps read a host's companions (`PromptText.hostCompanionText`): its bytes, read
  /// through the host search's own reads where the search walk listed it, otherwise from the folder's listing.
  func hostCompanionText(of file: SearchFile) async -> [String?] {
    guard let remote, let owner = admitted.withLock({ $0.files[file.file.id]?.owner }), let reference = owner.remote else {
      return []
    }
    let hostReads = hostReads
    return await PromptText.hostCompanionText(of: file) { companion in
      guard let entry = reference.companions.first(where: { $0.name == companion.name }) else {
        throw HostError("The companion is no longer listed.")
      }
      if let hostReads, let read = hostReads.walk.reads[entry.path], read.size == entry.size {
        return try await hostReads.read(read)
      }
      return try await remote.companionBytes(owner, companion: entry, limit: PreviewLimits.companionBytes)
    }
  }

  /// The host search's own reads, where its walk listed the file: its bytes only while it is the file the walk saw.
  func hostBytes(of file: ViewerFile, limit: Int) async throws -> Data? {
    guard let hostReads, case .host(_, let path) = file.place, let read = hostReads.walk.reads[path],
          read.size == file.size, read.size <= Int64(limit) else { return nil }
    return try await hostReads.read(read)
  }
}

/// A host search's way to read the files its walk listed (`HostSearchWalk`), through the library's session.
struct HostSearchReads: Sendable {
  let walk: HostSearchWalk
  /// One file's bytes; throws when the host gave none (it changed or could not be read).
  let read: @Sendable (HostSearchRead) async throws -> Data
}

/// What a host's search walk gave: every file it reached as the reader lists a host's files, the read that reaches
/// each, and the walk's notice.
struct HostSearchWalk: Sendable {
  var files: [PhotoItem] = []
  var reads: [String: HostSearchRead] = [:]
  var notice: String?
}

/// Scratch regions for one search's lent reads (Prompt Search's PNGs), each lent to one read at a time and taken back
/// when its bytes are dropped, so a search reads its files without a new allocation per file. A read touches only the
/// pages it fills; the regions are unmapped once the search and the last of its bytes are gone.
///
/// The bound: a region is mapped only when every mapped one is lent, and a lent read drops its bytes before it
/// returns, so a search maps at most one region per batch worker reading at the same moment, and holds at most that
/// many times the largest PNG it read (each region at most 32 MiB). Build 44 held the same: one 32 MiB buffer per
/// batch worker, kept for the search, touched only as far as the largest PNG it read. Documents and PDFs are read
/// into bytes they own, freed when dropped, as they were then.
private final class ScratchRegions: @unchecked Sendable {
  static let capacity = 32 << 20
  private let free = OSAllocatedUnfairLock(uncheckedState: [UnsafeMutableRawPointer]())
  private let count = OSAllocatedUnfairLock(initialState: 0)
  var mapped: Int { count.withLock { $0 } }
  func take() throws -> UnsafeMutableRawPointer {
    if let region = free.withLockUnchecked({ $0.popLast() }) { return region }
    let address = mmap(nil, Self.capacity, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANON, -1, 0)
    guard let address, address != MAP_FAILED else { throw POSIXError(.ENOMEM) }
    count.withLock { $0 += 1 }
    return address
  }
  func give(_ region: UnsafeMutableRawPointer) { free.withLockUnchecked { $0.append(region) } }
  deinit {
    for region in free.withLockUnchecked({ $0 }) { munmap(region, Self.capacity) }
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
