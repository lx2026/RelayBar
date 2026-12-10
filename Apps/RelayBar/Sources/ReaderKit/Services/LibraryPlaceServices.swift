import Composition
import Foundation
import ReaderCore
import RemoteHostContracts

// What each kind of place can do, as the services its folder index hands out (`LibraryServices`). These are the only
// types that know a library on this Mac from one on a host; the store's parts use what they are given. Each looks its
// feature up when asked, so a feature switched off or on while the library is open is answered at once.

extension ReaderComposition {
  /// A library on this Mac: the Trash, the Archive beside it, Export Exact Copy…, the whole-library walk, and search
  /// over what the walk and the tree listed.
  func services(forLibraryAt root: URL, rootID: UUID) -> LibraryServices {
    LibraryServices(removal: TrashRemoval(self, root: root, rootID: rootID),
                    archiving: LocalArchiving(self, root: root),
                    exporting: LocalExporting(self, root: root),
                    libraryWalk: LocalLibraryWalk(self, root: root, rootID: rootID),
                    reading: LocalReading(self))
  }

  /// A library on a host: Delete, Archive and Restore as the host's commands, copies across, the walk below a folder,
  /// and search through the host when it can review its files.
  func services(forHost index: RemoteFolderIndex) -> LibraryServices {
    LibraryServices(removal: HostRemoval(self),
                    archiving: HostArchiving(self, index: index),
                    copying: HostCopying(self, source: index.source),
                    exporting: HostExporting(self),
                    folderWalk: HostFolderWalk(self, index: index),
                    reading: HostReading(self, index: index))
  }
}

extension ReaderFileFeatures: TrashUndo {
  func restoreLast() async throws -> TrashRestoreResult? {
    guard let trash else { return nil }
    return try await trash.restoreLast()
  }
}

extension ReaderFavoritesFeature: ChangeRecords {}

// MARK: This Mac

@MainActor private final class TrashRemoval: FileRemoval {
  private weak var previews: ReaderComposition?
  private let root: URL, rootID: UUID
  init(_ previews: ReaderComposition, root: URL, rootID: UUID) { self.previews = previews; self.root = root; self.rootID = rootID }
  var isAvailable: Bool { previews?.files.canTrash == true }
  var title: String { "Move to Trash" }
  var help: String { "Move selected items and companion files to Trash (⌫)" }
  var progressTitle: String { "Moving to Trash" }
  var isFinal: Bool { false }
  func remove(_ files: [PhotoItem], in folder: String, progress: @escaping @MainActor (Int) -> Void) async throws -> FileChange? {
    guard let feature = previews?.files.trash else { return nil }
    let result = try await feature.move(files, root: root, rootID: rootID, progress: progress)
    let moved = result.successes.count
    var change = FileChange(notice: "Moved \(moved) to Trash" + (result.unprocessed.isEmpty ? "" : " · \(result.unprocessed.count) not processed"),
                            failureSummary: "\(moved) moved; \(result.failures.count) could not be moved.")
    change.removed = result.successes.map(\.photo)
    change.processed = files.count - result.unprocessed.count
    change.failures = result.failures
    change.rebuildsTree = true
    if !result.partialRecoveries.isEmpty { change.relist = Set(result.partialRecoveries.map(\.photo.folderRelativePath)) }
    change.noticeAction = result.successes.isEmpty ? nil : "Undo"
    change.announcement = result.successes.isEmpty ? nil : change.notice
    return change
  }
  func cancel() { previews?.files.trash?.cancel() }
}

@MainActor private final class LocalArchiving: FileArchiving {
  private weak var previews: ReaderComposition?
  private let root: URL
  init(_ previews: ReaderComposition, root: URL) { self.previews = previews; self.root = root }
  var isAvailable: Bool { previews?.files.canArchive == true }
  func progressTitle(restoring: Bool) -> String { restoring ? "Restoring Archive" : "Archiving" }
  func apply(_ files: [PhotoItem], restoring: Bool, in folder: String,
             progress: @escaping @MainActor (Int) -> Void) async throws -> FileChange? {
    guard let feature = previews?.files.archive else { return nil }
    let result = try await feature.apply(files, root: root, restoring: restoring, progress: progress)
    let failed = Set(result.failures.map(\.photo.id))
    let moved = files.prefix(result.processed).filter { !failed.contains($0.id) }
    var change = FileChange(notice: "\(restoring ? "Restored" : "Archived") \(result.processed - result.failures.count)"
                              + (result.processed < files.count ? " · \(files.count - result.processed) not processed" : ""),
                            failureSummary: "\(result.failures.count) could not be \(restoring ? "restored" : "archived").")
    // What was archived leaves the folders it was in at once, listed or not; restored files return with the listings.
    if !restoring { change.removed = Array(moved); change.keepsArchived = true }
    change.processed = result.processed
    change.failures = result.failures
    // An archived file keeps the folder it came from as its folder.
    change.relist = Set(moved.map(\.folderRelativePath))
    change.selection = .first
    return change
  }
  func cancel() { previews?.files.archive?.cancel() }
}

@MainActor private final class LocalExporting: FileExporting {
  private weak var previews: ReaderComposition?
  private let root: URL
  /// The plan of a copy with companions, made when its replacements were asked and carried out as it was made.
  private var plans: [String: ReaderExportFeature.Plan] = [:]
  init(_ previews: ReaderComposition, root: URL) { self.previews = previews; self.root = root }
  var isAvailable: Bool { previews?.files.canExport == true }
  var showsTransfer: Bool { false }
  func size(of photo: PhotoItem, at target: ExportTarget) -> Int64? { nil }
  private static func key(_ photo: PhotoItem, _ folder: URL) -> String { photo.id + "|" + folder.path }
  /// A file alone replaces only what the panel asked about; a file with companions is planned first.
  func replacementsKnownNow(of photo: PhotoItem, at target: ExportTarget) -> [String]? {
    if case .file = target { return [] }
    return nil
  }
  func replacements(of photo: PhotoItem, at target: ExportTarget) async throws -> [String] {
    guard case .folder(let folder) = target else { return [] }
    guard let feature = previews?.files.exporter, feature.isActive else { throw CancellationError() }
    let plan = try await feature.plan(photo, root: root, folder: folder)
    plans[Self.key(photo, folder)] = plan
    return plan.replacementNames
  }
  func export(_ photo: PhotoItem, to target: ExportTarget,
              progress: @escaping @Sendable (RemoteTransferProgress) -> Void) async throws {
    switch target {
    case .file(let destination):
      guard let previews else { throw CancellationError() }
      try await previews.start()
      guard let feature = previews.files.exporter else { throw CancellationError() }
      try await feature.copy(photo, root: root, to: destination.url, replacing: destination.replacing)
    case .folder(let folder):
      guard let plan = plans.removeValue(forKey: Self.key(photo, folder)) else { throw CancellationError() }
      guard let feature = previews?.files.exporter else { throw CancellationError() }
      try await feature.export(plan, root: root)
    }
  }
}

@MainActor private final class LocalLibraryWalk: LibraryWalking {
  private weak var previews: ReaderComposition?
  let root: URL, rootID: UUID
  init(_ previews: ReaderComposition, root: URL, rootID: UUID) { self.previews = previews; self.root = root; self.rootID = rootID }
  private var feature: ReaderScanningFeature? { previews?.library.scanning }
  var isAvailable: Bool { feature?.isActive == true }
  var marksUnavailableWhenUnreadable: Bool { previews?.library.canScan == true }
  func authorize() throws -> URL {
    guard let feature else { throw CompositionError("Local scanning is unavailable.") }
    return try feature.authorizeLibraryScan(root: root, rootID: rootID)
  }
  func walk(authorized: URL, starts: [String], limits: LibraryScanLimits, inbox: LibraryScanInbox,
            emit: @escaping @Sendable (LibraryScanBatch) -> Void) async throws {
    guard let feature else { throw CompositionError("Local scanning is unavailable.") }
    try await feature.scanLibrary(root: root, authorized: authorized, rootID: rootID, starts: starts, limits: limits,
                                  inbox: inbox, emit: emit)
  }
  func relist(folders: [String], known: Set<String>, previous: [String: [String]], limit: Int) async throws -> LibraryScanBatch {
    guard let feature else { throw CompositionError("Local scanning is unavailable.") }
    return try await feature.relist(root: root, rootID: rootID, folders: folders, known: known, previous: previous, limit: limit)
  }
}

@MainActor private final class LocalReading: LibraryReading {
  private weak var previews: ReaderComposition?
  init(_ previews: ReaderComposition) { self.previews = previews }
  var readsAcrossConnection: Bool { false }
  var providerKey: String { "local" }
  func provider(listed: FileListSearch) -> any LibrarySearchProvider { listed }
  func textSources() -> SearchSources { previews?.searchSources(remote: false, reviewLibrary: false) ?? SearchSources() }
  var names: (any LibraryNames)? { nil }
}

// MARK: A host

@MainActor private final class HostRemoval: FileRemoval {
  private weak var previews: ReaderComposition?
  init(_ previews: ReaderComposition) { self.previews = previews }
  var isAvailable: Bool { previews?.files.canRemoteDelete == true }
  var title: String { "Delete" }
  var help: String { "Delete selected items and companion files permanently (⌫)" }
  var progressTitle: String { "Deleting" }
  var isFinal: Bool { true }
  func remove(_ files: [PhotoItem], in folder: String, progress: @escaping @MainActor (Int) -> Void) async throws -> FileChange? {
    guard let feature = previews?.files.remoteDelete else { return nil }
    let result = try await feature.delete(files, root: folder)
    let completed = result.removed.count
    var change = FileChange(notice: "\(completed) deleted"
                              + (result.processed < files.count ? " · \(files.count - result.processed) not processed" : ""),
                            failureSummary: "\(completed) deleted; \(result.failures.count) failed.")
    change.removed = files.filter { result.removed.contains($0.id) }
    change.processed = result.processed
    change.failures = result.failures
    if completed > 0 { change.announcement = completed == 1 && files.count == 1 ? "Deleted \(files[0].name)." : "Deleted \(completed) files." }
    return change
  }
  func cancel() { previews?.files.remoteDelete?.cancel() }
}

@MainActor private final class HostArchiving: FileArchiving {
  private weak var previews: ReaderComposition?
  private weak var index: RemoteFolderIndex?
  init(_ previews: ReaderComposition, index: RemoteFolderIndex) { self.previews = previews; self.index = index }
  /// A host with no Python 3 cannot archive.
  var isAvailable: Bool { previews?.files.canRemoteArchive == true && index?.limitedHost != true }
  func progressTitle(restoring: Bool) -> String { restoring ? "Restoring" : "Archiving" }
  func apply(_ files: [PhotoItem], restoring: Bool, in folder: String,
             progress: @escaping @MainActor (Int) -> Void) async throws -> FileChange? {
    guard let feature = previews?.files.remoteArchive else { return nil }
    let result = try await feature.apply(files, root: folder, restoring: restoring, progress: progress)
    let completed = result.removed.count
    var change = FileChange(notice: "\(completed) \(restoring ? "restored" : "archived")"
                              + (result.processed < files.count ? " · \(files.count - result.processed) not processed" : ""),
                            failureSummary: "\(completed) processed; \(result.failures.count) failed.")
    change.removed = files.filter { result.removed.contains($0.id) }
    change.processed = result.processed
    change.failures = result.failures
    return change
  }
  func cancel() { previews?.files.remoteArchive?.cancel() }
}

@MainActor private final class HostCopying: FolderCopying {
  private weak var previews: ReaderComposition?
  private let source: HostSource
  init(_ previews: ReaderComposition, source: HostSource) { self.previews = previews; self.source = source }
  var isAvailable: Bool { previews?.files.canRemoteTransfer == true }
  var peer: AnyHashable { source }
  func send(_ file: URL, into folder: String, replacing: Bool,
            progress: @escaping @Sendable (RemoteTransferProgress) -> Void) async throws {
    guard let feature = previews?.files.remoteTransfers else { throw CancellationError() }
    try await feature.upload(file, source: source, folder: folder, replacing: replacing, progress: progress)
  }
  func fetchFolder(_ folder: String, to destination: URL,
                   progress: @escaping @Sendable (RemoteTransferProgress) -> Void) async throws {
    guard let feature = previews?.files.remoteTransfers else { throw CancellationError() }
    try await feature.download(source: source, path: folder, directory: true, to: destination, progress: progress)
  }
}

@MainActor private final class HostExporting: FileExporting {
  private weak var previews: ReaderComposition?
  init(_ previews: ReaderComposition) { self.previews = previews }
  var isAvailable: Bool { previews?.files.canExport == true && previews?.files.canRemoteTransfer == true }
  var showsTransfer: Bool { true }
  /// Each file the copy writes: the file alone at the chosen place, or it and its companions into the folder.
  private func files(_ photo: PhotoItem, _ target: ExportTarget) -> [(path: String, destination: URL, size: Int64?)] {
    guard let remote = photo.remote else { return [] }
    switch target {
    case .file(let destination): return [(remote.entry.path, destination.url, remote.entry.size)]
    case .folder(let folder):
      return ([remote.entry] + remote.companions).map { ($0.path, folder.appendingPathComponent($0.name), $0.size) }
    }
  }
  func size(of photo: PhotoItem, at target: ExportTarget) -> Int64? {
    files(photo, target).reduce(Int64(0)) { $0 + ($1.size ?? 0) }
  }
  func replacements(of photo: PhotoItem, at target: ExportTarget) async throws -> [String] {
    replacementsKnownNow(of: photo, at: target) ?? []
  }
  func replacementsKnownNow(of photo: PhotoItem, at target: ExportTarget) -> [String]? {
    guard case .folder = target else { return [] }
    return files(photo, target).filter { FileManager.default.fileExists(atPath: $0.destination.path) }
      .map(\.destination.lastPathComponent)
  }
  func export(_ photo: PhotoItem, to target: ExportTarget,
              progress: @escaping @Sendable (RemoteTransferProgress) -> Void) async throws {
    guard let feature = previews?.files.remoteTransfers, let source = photo.remote?.source else { throw CancellationError() }
    let files = files(photo, target), total = size(of: photo, at: target)
    var before: Int64 = 0
    for file in files {
      let offset = before
      try await feature.download(source: source, path: file.path, directory: false, to: file.destination) { step in
        progress(RemoteTransferProgress(completed: offset + step.completed, total: total))
      }
      before += file.size ?? 0
    }
  }
}

@MainActor private final class HostFolderWalk: FolderWalking {
  private weak var previews: ReaderComposition?
  private weak var index: RemoteFolderIndex?
  init(_ previews: ReaderComposition, index: RemoteFolderIndex) { self.previews = previews; self.index = index }
  var isAvailable: Bool { previews?.remoteLibrary.feature?.isActive == true }
  func walk(from folder: String, publish: @escaping @MainActor (RemoteScanSnapshot) -> Void) async throws {
    guard let feature = previews?.remoteLibrary.feature, let index else { throw CancellationError() }
    try await feature.scan(index, path: folder, publish: publish)
  }
}

@MainActor private final class HostReading: LibraryReading {
  private weak var previews: ReaderComposition?
  private weak var index: RemoteFolderIndex?
  init(_ previews: ReaderComposition, index: RemoteFolderIndex) { self.previews = previews; self.index = index }
  var readsAcrossConnection: Bool { true }
  var providerKey: String { "remote|" + (index?.reviewLibrary?.id.uuidString ?? "") }
  func provider(listed: FileListSearch) -> any LibrarySearchProvider {
    guard let library = index?.reviewLibrary, let feature = previews?.remoteLibrary.feature else { return listed }
    return HostLibrarySearch(library: library, feature: feature, listed: listed)
  }
  /// A host reads text only when it can review its files.
  func textSources() -> SearchSources {
    previews?.searchSources(remote: true, reviewLibrary: index?.reviewLibrary != nil) ?? SearchSources()
  }
  var names: (any LibraryNames)? {
    guard let library = index?.reviewLibrary, let previews, previews.remoteLibrary.feature != nil else { return nil }
    return HostLibraryNames(previews, library: library)
  }
}

@MainActor private final class HostLibraryNames: LibraryNames {
  private weak var previews: ReaderComposition?
  private let library: RemoteReviewLibrary
  init(_ previews: ReaderComposition, library: RemoteReviewLibrary) { self.previews = previews; self.library = library }
  var id: UUID { library.id }
  func names() async throws -> HostNames {
    guard let feature = previews?.remoteLibrary.feature else { throw CancellationError() }
    return try await feature.names(library)
  }
}

extension ReaderComposition {
  /// The text a search reads besides names: Markdown and plain text, and with Prompt Search on an image's companions
  /// and PNG text. A library on a host is read through the host's realm, and only when the host can review its files.
  func searchSources(remote: Bool, reviewLibrary: Bool) -> SearchSources {
    if remote {
      guard reviewLibrary else { return SearchSources() }
      return runtime.service(ReaderServices.Search.self, realm: remoteRealm)?.current ?? SearchSources()
    }
    return runtime.service(ReaderServices.Search.self)?.current ?? SearchSources()
  }
}
