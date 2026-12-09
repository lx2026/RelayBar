import DocumentReview
import Foundation

/// The reader's one record of what each remote folder held when it was last listed, shared by the session's client,
/// its folder trees and its documents' resources. Each asks for a listing no older than it needs. RelayBar keeps its
/// own record of what it listed, and every call is still checked against that.
///
/// Several writers record here: a tree loading a folder, a download renewing a listing RelayBar has forgotten, a
/// document reading its resources and a transfer listing a folder again. Each says when it asked the host, so
///
/// - a listing asked for before another already kept never replaces it;
/// - a listing asked for before a folder was refreshed is kept for a download's check but served to no document, and
///   the tree that refreshed it shows it no longer; another tree keeps what it loaded, as each tree kept its own;
/// - a listing asked for before a person removed a file never shows that file again, in any tree: a removal is kept
///   while any tree's load of its folder asked before it is in flight or shown, and across `clear()`;
/// - what a tree shows is what that tree last loaded, so its grid and its search change only when the tree loads.
///
/// Folders are keyed by their bytes: two folders whose names differ only in Unicode spelling are two folders on the
/// host, and one is never served the other's listing.
public final class RemoteListings: @unchecked Sendable {
  /// Enough for a tree's folders and a document's resources together; the least recently used listing goes first.
  public static let maximumFolders = 128
  public static let maximumFiles = 40_000
  /// Removals remembered per host until a listing asked for after them replaces every older one of their folder.
  /// Past this, the oldest is forgotten and no listing of its folder asked before it is shown again.
  static let maximumRemovals = 20_000
  fileprivate struct Key: Hashable { let source: String; let path: PathKey }
  private struct Listing {
    let result: ScanResult
    /// When the host was asked for it, and when it arrived.
    let asked: Date
    let made: Date
  }
  private struct Folder {
    /// The host's latest listing, by when it was asked for.
    var newest: Listing
    /// What each tree last loaded for this folder, until it loads again or goes.
    var shown: [UUID: Listing] = [:]
    var used: Date
    /// A refresh set the folder aside at this time: a listing asked for before then is served to no document.
    var setAside: Date?
    func isCurrent(_ listing: Listing) -> Bool { setAside.map { listing.asked >= $0 } ?? true }
    var fileCount: Int {
      shown.values.reduce(newest.result.files.count) { $0 + ($1.asked == newest.asked ? 0 : $1.result.files.count) }
    }
  }
  private struct Removal { let date: Date; let folder: PathKey }
  /// A tree's load of a folder, from when it asked the host until its listing is shown or the load ends.
  struct Ask: Hashable, Sendable { fileprivate let id: UUID; fileprivate let key: Key }
  private let lock = NSLock()
  private var folders: [Key: Folder] = [:]
  /// Files a person removed in the reader, by host, with when.
  private var removals: [String: [PathKey: Removal]] = [:]
  /// Each tree's loads in flight, by folder, with when each asked.
  private var asks: [Key: [UUID: Date]] = [:]
  /// A removal forgotten past `maximumRemovals`: no listing of the folder asked before this is shown.
  private var floors: [Key: Date] = [:]

  public init() {}

  /// Keeps what the host listed for `path` when asked at `asked`, unless a listing asked for later is already kept.
  public func record(_ result: ScanResult, source: String, path: String, askedAt asked: Date, at made: Date = .now) {
    lock.withLock { keep(Listing(result: result, asked: asked, made: made), key: Key(source: source, path: path.pathKey)) }
  }

  /// Keeps what a tree loaded for `path` as the listing that tree shows, and as the host's latest unless a later one
  /// is kept. `viewer` names the tree.
  func show(_ result: ScanResult, source: String, path: String, askedAt asked: Date, viewer: UUID, at made: Date = .now) {
    lock.withLock {
      let key = Key(source: source, path: path.pathKey)
      let listing = Listing(result: result, asked: asked, made: made)
      keep(listing, key: key)
      if floors[key].map({ asked >= $0 }) ?? true { folders[key]?.shown[viewer] = listing }
      pruneRemovals(source: source, folder: key.path)
    }
  }

  /// A tree asks the host for `path` at `asked`. Until `settled`, no removal in that folder made after `asked` is
  /// forgotten, so the listing this load brings still leaves out what was removed.
  func asking(source: String, path: String, at asked: Date) -> Ask {
    let ask = Ask(id: UUID(), key: Key(source: source, path: path.pathKey))
    lock.withLock { asks[ask.key, default: [:]][ask.id] = asked }
    return ask
  }

  /// The load `ask` has ended: its listing was shown, or it failed or was cancelled.
  func settled(_ ask: Ask) {
    lock.withLock {
      asks[ask.key]?.removeValue(forKey: ask.id)
      if asks[ask.key]?.isEmpty == true { asks.removeValue(forKey: ask.key); floors.removeValue(forKey: ask.key) }
      pruneRemovals(source: ask.key.source, folder: ask.key.path)
    }
  }

  /// Whether a removal of `path` is still kept.
  func remembersRemoval(of path: String, source: String) -> Bool {
    lock.withLock { removals[source]?[path.pathKey] != nil }
  }

  /// The host's latest listing of `path`, however old and whatever was removed since: what a download is checked
  /// against before RelayBar is asked for it.
  public func latest(source: String, path: String) -> ScanResult? {
    lock.withLock { folders[Key(source: source, path: path.pathKey)]?.newest.result }
  }

  /// The host's latest listing of `path` if it arrived at or after `date` and was not set aside since, or nil.
  public func listing(source: String, path: String, notBefore date: Date) -> ScanResult? {
    lock.withLock {
      let key = Key(source: source, path: path.pathKey)
      guard let folder = folders[key], folder.isCurrent(folder.newest), folder.newest.made >= date else { return nil }
      folders[key]?.used = .now
      return folder.newest.result
    }
  }

  /// What `viewer` last loaded for `path`, if it arrived at or after `date` and was not set aside since, without the
  /// files a person removed after it was asked for.
  func shown(source: String, path: String, viewer: UUID, notBefore date: Date = .distantPast) -> ScanResult? {
    lock.withLock {
      let key = Key(source: source, path: path.pathKey)
      guard let folder = folders[key], let listing = folder.shown[viewer], listing.made >= date else { return nil }
      folders[key]?.used = .now
      return without(removals[source] ?? [:], listing)
    }
  }

  /// The folders of `source` that `viewer` loaded, whose listing arrived at or after `date` and was not set aside.
  func shownFolders(source: String, viewer: UUID, since date: Date) -> [String] {
    lock.withLock {
      folders.compactMap { key, folder in
        guard key.source == source, let listing = folder.shown[viewer], listing.made >= date else { return nil }
        return String(decoding: key.path.bytes, as: UTF8.self)
      }
    }
  }

  /// `viewer` refreshed `path`: sets aside every listing of `source` at or under it, and every listing of those
  /// folders asked for before now, so no document is served one until the host lists the folder anew, though a
  /// download is still checked against it; and `viewer` no longer shows them. Another tree keeps what it loaded.
  func setAside(source: String, under path: String, viewer: UUID, where contains: (String, String) -> Bool, at date: Date = .now) {
    lock.withLock {
      for key in folders.keys where key.source == source && contains(String(decoding: key.path.bytes, as: UTF8.self), path) {
        folders[key]?.setAside = date
        folders[key]?.shown.removeValue(forKey: viewer)
        pruneRemovals(source: source, folder: key.path)
      }
    }
  }

  /// Leaves `paths` out of what every tree shows of `source`, until a listing asked for after now is loaded.
  public func remove(_ paths: Set<PathKey>, source: String, at date: Date = .now) {
    lock.withLock {
      var kept = removals[source] ?? [:]
      for path in paths {
        let parent = (String(decoding: path.bytes, as: UTF8.self) as NSString).deletingLastPathComponent
        kept[path] = Removal(date: date, folder: (parent.isEmpty ? "/" : parent).pathKey)
      }
      if kept.count > Self.maximumRemovals {
        for (path, removal) in kept.sorted(by: { $0.value.date < $1.value.date }).prefix(kept.count - Self.maximumRemovals) {
          kept.removeValue(forKey: path)
          raiseFloor(Key(source: source, path: removal.folder), to: removal.date)
        }
      }
      removals[source] = kept
    }
  }

  /// Forgets what `viewer` showed: the tree has gone.
  func forget(viewer: UUID) {
    lock.withLock { for key in folders.keys { folders[key]?.shown.removeValue(forKey: viewer) } }
  }

  /// Forgets every listing. A removal goes too, unless a tree's load of its folder asked before it is still in flight,
  /// since the listing that load brings must still leave the file out.
  public func clear() {
    lock.withLock {
      folders.removeAll()
      for (source, kept) in removals {
        removals[source] = kept.filter { _, removal in
          (asks[Key(source: source, path: removal.folder)]?.values.min()).map { $0 < removal.date } ?? false
        }
      }
      removals = removals.filter { !$0.value.isEmpty }
    }
  }

  /// Keeps `listing` as the folder's latest unless a later-asked one is kept, and lets the least recently used
  /// folders go past the limits.
  private func keep(_ listing: Listing, key: Key) {
    if var folder = folders[key] {
      if listing.asked >= folder.newest.asked { folder.newest = listing }
      folder.used = listing.made
      folders[key] = folder
    } else {
      folders[key] = Folder(newest: listing, used: listing.made)
    }
    var files = folders.values.reduce(0) { $0 + $1.fileCount }
    for other in folders.keys.sorted(by: { folders[$0]!.used < folders[$1]!.used })
      where other != key && (folders.count > Self.maximumFolders || files > Self.maximumFiles) {
      if let gone = folders.removeValue(forKey: other) { files -= gone.fileCount }
    }
  }

  /// A removal is forgotten once every listing of its folder kept, shown or still on its way to a tree was asked for
  /// after it: the host's word is final.
  private func pruneRemovals(source: String, folder: PathKey) {
    let key = Key(source: source, path: folder)
    guard var kept = removals[source], let entry = folders[key] else { return }
    var oldest = entry.shown.values.reduce(entry.newest.asked) { min($0, $1.asked) }
    if let pending = asks[key]?.values.min() { oldest = min(oldest, pending) }
    for (path, removal) in kept where removal.folder == folder && removal.date <= oldest { kept.removeValue(forKey: path) }
    removals[source] = kept
  }

  /// A removal of `key`'s folder made at `date` is forgotten: no tree shows a listing of it asked before then.
  private func raiseFloor(_ key: Key, to date: Date) {
    for (viewer, listing) in folders[key]?.shown ?? [:] where listing.asked < date { folders[key]?.shown.removeValue(forKey: viewer) }
    if asks[key]?.values.contains(where: { $0 < date }) == true { floors[key] = max(floors[key] ?? date, date) }
  }

  private func without(_ removed: [PathKey: Removal], _ listing: Listing) -> ScanResult {
    func kept(_ path: String) -> Bool { removed[path.pathKey].map { $0.date <= listing.asked } ?? true }
    guard !removed.isEmpty else { return listing.result }
    let old = listing.result
    var result = ScanResult(photos: old.photos.filter { kept($0.relativePath) }, rootFolder: old.rootFolder,
                            files: old.files.filter { kept($0.relativePath) })
    result.reviewLibrary = old.reviewLibrary; result.limitedHost = old.limitedHost
    return result
  }
}
