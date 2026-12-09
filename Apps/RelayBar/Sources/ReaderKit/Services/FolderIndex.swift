import Combine
import Foundation
import ReaderCore
import RemoteHostContracts

/// Where a library is: a folder on this Mac or a folder on a host.
public enum LibraryPlace: Hashable, Sendable {
  case local(rootID: UUID, root: URL)
  case host(HostSource, rootPath: String)

  public var isOnThisMac: Bool { if case .local = self { true } else { false } }
  /// The host of a library on a host, nil for one on this Mac.
  public var source: HostSource? { if case .host(let source, _) = self { source } else { nil } }
}

/// What a library's place offers, so a caller asks the index instead of asking whether the library is remote.
/// Whether a feature is on is still the feature's own answer; this says which feature the place uses.
public struct FolderIndexCapabilities: Equatable, Sendable {
  public enum Deletion: Equatable, Sendable {
    /// Files go to the Trash, and the last batch can be put back.
    case trash
    /// Files are deleted for good after a short delay that can be undone.
    case permanentAfterDelay
  }
  public var deletion: Deletion
  /// Files are copied to and from this Mac by upload, folder download and export through the host.
  public var transfersThroughHost: Bool
  /// The whole library is scanned on this Mac for search and subfolders; on a host the host walks it.
  public var scansOnThisMac: Bool
  /// The library's files change under it and are watched for changes.
  public var watchesChanges: Bool
  /// Delete, Archive and Restore run as the host's own commands on the files' paths there, rather than through the
  /// Trash and the Archive on this Mac.
  public var changesThroughHost: Bool
  /// The files and their text are read through the host: a search waits longer after typing and reads the host's
  /// text sources, and Quick Open asks the host for its names.
  public var readsThroughHost: Bool

  public static let local = FolderIndexCapabilities(deletion: .trash, transfersThroughHost: false, scansOnThisMac: true,
                                                    watchesChanges: true, changesThroughHost: false, readsThroughHost: false)
  public static let host = FolderIndexCapabilities(deletion: .permanentAfterDelay, transfersThroughHost: true,
                                                   scansOnThisMac: false, watchesChanges: false, changesThroughHost: true,
                                                   readsThroughHost: true)
}

/// The folder tree of an open library, on this Mac or on a host. Folder paths are the index's own: relative to the
/// root ("" is the root) on this Mac, absolute on a host. A caller never reads that form: it hands back the paths the
/// index and the library's files gave it, and asks the index what a path is (`contains`, `isTopOfDisk`,
/// `childFolders`).
@MainActor public protocol FolderIndex: AnyObject {
  var place: LibraryPlace { get }
  var capabilities: FolderIndexCapabilities { get }
  /// The folder the tree starts from.
  var rootFolder: String { get }
  /// Counts every change to what the tree holds.
  var revision: Int { get }
  /// Told before the tree changes, as its views are.
  var changes: AnyPublisher<Void, Never> { get }
  var expandedFolders: Set<String> { get }
  var loadingFolders: Set<String> { get }
  /// Why the folder could not be listed, if it could not.
  func error(at folder: String) -> String?
  func setExpanded(_ folder: String, _ isExpanded: Bool)
  /// Expands the folder's ancestors so it shows.
  func reveal(_ folder: String)
  /// The files of the listing held for the folder: empty for an empty folder, nil when none is held.
  func cachedFiles(at folder: String) -> [PhotoItem]?
  /// `items` without the files a person removed after the listing each came from was asked for: the one rule every
  /// list of the library's files is read through. On this Mac nothing is removed behind a listing's back.
  func leavingOutRemovals<Item>(_ items: [Item], file: (Item) -> PhotoItem) -> [Item]
  /// Paths named when the library was asked at `asked`, without those removed since.
  func leavingOutRemovals<Item>(_ items: [Item], listedAt asked: Date, path: (Item) -> String) -> [Item]
  /// Lists the folder, from what is held unless `force`.
  @discardableResult func list(_ folder: String, force: Bool) async throws -> ScanResult
  /// Whether the folder is the library's root or inside it.
  func contains(_ folder: String) -> Bool
  /// Whether the folder is the top of the disk it is on, which no command copies whole.
  func isTopOfDisk(_ folder: String) -> Bool
  /// The subfolders the listing held for the folder names, by path; empty when none is held.
  func childFolders(at folder: String) -> [String]
  /// What a result at the library's top level shows for its folder, nil for the window's own name of the library.
  var rootLabel: String? { get }
  /// The listings a search reads besides the window's files: on a host every listing still held; on this Mac none,
  /// as the whole-library scan covers the library.
  var searchListings: [[PhotoItem]] { get }
  /// The folders the tree has listed or named, for Quick Open to offer.
  var listedFolderNames: [QuickName] { get }
  /// The folders listed at or after `date`, whose listing is newer than names the host gave then.
  func foldersListed(since date: Date) -> Set<String>
  /// The reader removed these files: listings held anywhere leave them out from now on.
  func filesRemoved(_ files: [PhotoItem])
  /// The host's search and comment access for this library, nil on this Mac.
  var reviewLibrary: RemoteReviewLibrary? { get }
  /// The host has no Python 3, as its latest listing said; false on this Mac.
  var limitedHost: Bool { get }
  func stop()
  func shutdown() async
}

extension FolderIndex {
  public func leavingOutRemovals(_ files: [PhotoItem]) -> [PhotoItem] { leavingOutRemovals(files) { $0 } }
}

extension LocalFolderIndex: FolderIndex {
  public func leavingOutRemovals<Item>(_ items: [Item], file: (Item) -> PhotoItem) -> [Item] { items }
  public func leavingOutRemovals<Item>(_ items: [Item], listedAt asked: Date, path: (Item) -> String) -> [Item] { items }
  public var place: LibraryPlace { .local(rootID: rootID, root: root) }
  public var capabilities: FolderIndexCapabilities { .local }
  public var rootFolder: String { "" }
  public var changes: AnyPublisher<Void, Never> { objectWillChange.map { _ in }.eraseToAnyPublisher() }
  public var expandedFolders: Set<String> { expanded }
  public var loadingFolders: Set<String> { loading }
  public func error(at folder: String) -> String? { errors[folder] }
  public func setExpanded(_ folder: String, _ isExpanded: Bool) {
    if expanded.contains(folder) != isExpanded { toggle(folder) }
  }
  public func cachedFiles(at folder: String) -> [PhotoItem]? { results[folder]?.files }
  public func list(_ folder: String, force: Bool) async throws -> ScanResult { try await load(folder, force: force) }
  public var reviewLibrary: RemoteReviewLibrary? { nil }
  public var limitedHost: Bool { false }
  public func contains(_ folder: String) -> Bool { !folder.hasPrefix("/") && !folder.pathParts().contains("..") }
  public func isTopOfDisk(_ folder: String) -> Bool { folder.isEmpty && root.path == "/" }
  public func childFolders(at folder: String) -> [String] { results[folder]?.rootFolder.children.map(\.relativePath) ?? [] }
  public var rootLabel: String? { nil }
  public var searchListings: [[PhotoItem]] { [] }
  public var listedFolderNames: [QuickName] { results.values.flatMap { $0.rootFolder.children.map(\.quickName) } }
  public func foldersListed(since date: Date) -> Set<String> { [] }
  /// The Trash and the Archive change the folders on disk, which the tree is told of by the file system.
  public func filesRemoved(_ files: [PhotoItem]) {}
}

extension RemoteFolderIndex: FolderIndex {
  public var place: LibraryPlace { .host(source, rootPath: rootPath) }
  public var capabilities: FolderIndexCapabilities { .host }
  public var rootFolder: String { rootPath }
  public var changes: AnyPublisher<Void, Never> { objectWillChange.map { _ in }.eraseToAnyPublisher() }
  public var expandedFolders: Set<String> { expanded }
  public var loadingFolders: Set<String> { loading }
  public func error(at folder: String) -> String? { nodes[folder]?.error }
  public func list(_ folder: String, force: Bool) async throws -> ScanResult {
    if force { invalidate(folder) }
    return try await load(folder)
  }
  public func contains(_ folder: String) -> Bool { Self.contains(folder, in: rootPath) }
  public func isTopOfDisk(_ folder: String) -> Bool { folder == "/" }
  public func childFolders(at folder: String) -> [String] { nodes[folder]?.children ?? [] }
  public var rootLabel: String? { rootPath == "/" ? "/" : (rootPath as NSString).lastPathComponent }
  public var searchListings: [[PhotoItem]] { cachedListings }
  public var listedFolderNames: [QuickName] { nodes.values.map(\.quickName) }
  public func foldersListed(since date: Date) -> Set<String> { listed(since: date) }
  public func filesRemoved(_ files: [PhotoItem]) { remove(files) }
}
