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
/// - what a tree shows is what that tree last loaded, so its grid and its search change only when the tree loads, and
///   only that tree's own work can let it go: another tree's work never evicts it;
/// - a removal reaches every tree of the host at once, and everything read from a listing leaves the file out: what a
///   tree loads or shows, and, through `onRemoval`, what its owner already took from an earlier load.
///
/// Memory stays bounded: listings no tree shows are held to `maximumFolders` folders and `maximumFiles` files, and
/// each tree's shown listings to the same again, its least recently used going first. With `n` trees open that is at
/// most `(n + 1) × maximumFolders` folders, and `(2n + 1) × maximumFiles` files, since a folder a tree shows also keeps
/// the host's latest listing of it.
///
/// Folders are keyed by their bytes: two folders whose names differ only in Unicode spelling are two folders on the
/// host, and one is never served the other's listing.
public final class RemoteListings: @unchecked Sendable {
  /// Enough for a tree's folders and a document's resources together; the least recently used listing goes first.
  /// The limit holds for the listings no tree shows, and for each tree's own shown listings.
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
    /// The same listing without the files at `paths`.
    func leavingOut(_ paths: Set<PathKey>) -> Listing {
      let old = result
      var kept = ScanResult(photos: old.photos.filter { !paths.contains($0.relativePath.pathKey) }, rootFolder: old.rootFolder,
                            files: old.files.filter { !paths.contains($0.relativePath.pathKey) })
      kept.reviewLibrary = old.reviewLibrary; kept.limitedHost = old.limitedHost
      return Listing(result: kept, asked: asked, made: made)
    }
  }
  private struct Folder {
    /// The host's latest listing, by when it was asked for.
    var newest: Listing
    /// What each tree last loaded for this folder, until it loads again, goes or lets it go under its own limit.
    var shown: [UUID: Shown] = [:]
    var used: Date
    /// A refresh set the folder aside at this time: a listing asked for before then is served to no document.
    var setAside: Date?
    func isCurrent(_ listing: Listing) -> Bool { setAside.map { listing.asked >= $0 } ?? true }
  }
  private struct Shown {
    var listing: Listing
    /// When the tree last loaded or read it: the tree lets its least recently used listing go first.
    var used: Date
    var asked: Date { listing.asked }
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
  /// Removals forgotten past `maximumRemovals` while a load of their folder asked before them is still on its way, by
  /// folder: the listing it brings leaves them out. Kept until the folder has no load in flight.
  private var exclusions: [Key: [PathKey: Date]] = [:]
  /// When the host was asked for each listing kept or handed out, by the listing's id, so a file taken from it is read
  /// through the same rule wherever it is held. The oldest are forgotten past `maximumListingDates`; a file from a listing
  /// no longer known counts as listed before every removal.
  private var listingAsked: [UUID: Date] = [:]
  static let maximumListingDates = 8_192
  /// Each tree's word that a removal reached its host, by tree. Called on the main actor, where removals are made.
  private var observers: [UUID: (source: String, removed: @MainActor (Set<PathKey>) -> Void)] = [:]

  public init() {}

  /// Keeps what the host listed for `path` when asked at `asked`, unless a listing asked for later is already kept.
  public func record(_ result: ScanResult, source: String, path: String, askedAt asked: Date, at made: Date = .now) {
    lock.withLock {
      let key = Key(source: source, path: path.pathKey)
      keep(excluding(Listing(result: result, asked: asked, made: made), key: key), key: key)
    }
  }

  /// Keeps what a tree loaded for `path` as the listing that tree shows, and as the host's latest unless a later one
  /// is kept. `viewer` names the tree.
  func show(_ result: ScanResult, source: String, path: String, askedAt asked: Date, viewer: UUID, at made: Date = .now) {
    lock.withLock {
      let key = Key(source: source, path: path.pathKey)
      let listing = excluding(Listing(result: result, asked: asked, made: made), key: key)
      keep(listing, key: key)
      folders[key]?.shown[viewer] = Shown(listing: listing, used: made)
      trimShown(viewer: viewer, keeping: key)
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
      if asks[ask.key]?.isEmpty == true { asks.removeValue(forKey: ask.key); exclusions.removeValue(forKey: ask.key) }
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
      guard let folder = folders[key], let shown = folder.shown[viewer], shown.listing.made >= date else { return nil }
      folders[key]?.shown[viewer]?.used = .now
      return without(removals[source] ?? [:], shown.listing)
    }
  }

  /// The folders of `source` that `viewer` loaded, whose listing arrived at or after `date` and was not set aside.
  func shownFolders(source: String, viewer: UUID, since date: Date) -> [String] {
    lock.withLock {
      folders.compactMap { key, folder in
        guard key.source == source, let shown = folder.shown[viewer], shown.listing.made >= date else { return nil }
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

  /// Leaves `paths` out of what every tree shows of `source`, until a listing asked for after now is loaded, and tells
  /// every other tree of `source` at once, so what its owner took from an earlier load leaves them out too. `viewer`
  /// names the tree that removed them, which its owner has already told.
  @MainActor public func remove(_ paths: Set<PathKey>, source: String, by viewer: UUID? = nil, at date: Date = .now) {
    let told = lock.withLock { () -> [@MainActor (Set<PathKey>) -> Void] in
      var kept = removals[source] ?? [:]
      for path in paths {
        let parent = (String(decoding: path.bytes, as: UTF8.self) as NSString).deletingLastPathComponent
        kept[path] = Removal(date: date, folder: (parent.isEmpty ? "/" : parent).pathKey)
      }
      if kept.count > Self.maximumRemovals {
        for (path, removal) in kept.sorted(by: { $0.value.date < $1.value.date }).prefix(kept.count - Self.maximumRemovals) {
          kept.removeValue(forKey: path)
          bakeIn(path, removedAt: removal.date, key: Key(source: source, path: removal.folder))
        }
      }
      removals[source] = kept
      return observers.compactMap { id, observer in id != viewer && observer.source == source ? observer.removed : nil }
    }
    guard !paths.isEmpty else { return }
    for removed in told { removed(paths) }
  }

  /// `viewer`'s owner is told of each removal from `source` that another tree makes.
  func observe(viewer: UUID, source: String, _ removed: @escaping @MainActor (Set<PathKey>) -> Void) {
    lock.withLock { observers[viewer] = (source, removed) }
  }

  /// Forgets what `viewer` showed: the tree has gone. What only it showed is held to the shared limit from now on.
  func forget(viewer: UUID) {
    lock.withLock {
      observers.removeValue(forKey: viewer)
      for key in folders.keys { folders[key]?.shown.removeValue(forKey: viewer) }
      trimShared(keeping: nil)
    }
  }

  /// How many folders are kept, and how many files their listings hold, shown or not: what the memory bound counts.
  var keptCounts: (folders: Int, files: Int) {
    lock.withLock {
      (folders.count, folders.values.reduce(0) { total, folder in
        folder.shown.values.reduce(total + folder.newest.result.files.count) {
          $0 + ($1.asked == folder.newest.asked ? 0 : $1.listing.result.files.count)
        }
      })
    }
  }

  /// `result`, listed for `source` when asked at `asked`, without the files a person removed after that: what a load
  /// hands its caller, read through the same rule as what a tree shows.
  func leavingOutRemovals(_ result: ScanResult, source: String, path: String, askedAt asked: Date) -> ScanResult {
    lock.withLock {
      noteAsked(result, at: asked)
      let listing = excluding(Listing(result: result, asked: asked, made: asked), key: Key(source: source, path: path.pathKey))
      return without(removals[source] ?? [:], listing)
    }
  }

  /// `items` without the files a person removed after the listing each came from was asked for: the one rule every
  /// list of a host's files is read through, whoever holds it (a window's files, a scan's snapshot, search results).
  /// A file whose listing is not known counts as listed before every removal.
  func leavingOutRemovals<Item>(_ items: [Item], source: String, file: (Item) -> PhotoItem) -> [Item] {
    lock.withLock {
      guard let removed = removals[source], !removed.isEmpty else { return items }
      return items.filter { item in
        let photo = file(item)
        let asked = photo.remote.flatMap { listingAsked[$0.listingID] } ?? .distantPast
        return Self.keeps(photo.relativePath, listedAt: asked, removed)
      }
    }
  }

  /// `items`, paths the host named when asked at `asked` (as Quick Open's names of a host), without those removed since.
  func leavingOutRemovals<Item>(_ items: [Item], source: String, listedAt asked: Date, path: (Item) -> String) -> [Item] {
    lock.withLock {
      guard let removed = removals[source], !removed.isEmpty else { return items }
      return items.filter { Self.keeps(path($0), listedAt: asked, removed) }
    }
  }

  /// The rule: a file listed when the host was asked at `asked` stays unless a person removed it after that.
  private static func keeps(_ path: String, listedAt asked: Date, _ removed: [PathKey: Removal]) -> Bool {
    removed[path.pathKey].map { $0.date <= asked } ?? true
  }

  /// Remembers when the listing `result` came from was asked for.
  private func noteAsked(_ result: ScanResult, at asked: Date) {
    guard let id = result.files.first(where: { $0.remote != nil })?.remote?.listingID
            ?? result.photos.first(where: { $0.remote != nil })?.remote?.listingID else { return }
    if let known = listingAsked[id], known <= asked { return }
    listingAsked[id] = asked
    if listingAsked.count > Self.maximumListingDates {
      for (old, _) in listingAsked.sorted(by: { $0.value < $1.value }).prefix(listingAsked.count - Self.maximumListingDates / 2) {
        listingAsked.removeValue(forKey: old)
      }
    }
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
  /// folders no tree shows go past the limits.
  private func keep(_ listing: Listing, key: Key) {
    noteAsked(listing.result, at: listing.asked)
    if var folder = folders[key] {
      if listing.asked >= folder.newest.asked { folder.newest = listing }
      folder.used = listing.made
      folders[key] = folder
    } else {
      folders[key] = Folder(newest: listing, used: listing.made)
    }
    trimShared(keeping: key)
  }

  /// Past the limits, the least recently used folders that no tree shows go. A folder a tree shows is that tree's:
  /// only its own work lets it go.
  private func trimShared(keeping key: Key?) {
    let unshown = folders.filter { $0.value.shown.isEmpty }
    var count = unshown.count, files = unshown.values.reduce(0) { $0 + $1.newest.result.files.count }
    for (other, folder) in unshown.sorted(by: { $0.value.used < $1.value.used })
      where other != key && (count > Self.maximumFolders || files > Self.maximumFiles) {
      folders.removeValue(forKey: other)
      count -= 1; files -= folder.newest.result.files.count
    }
  }

  /// Past the limits, `viewer` lets its own least recently used shown listings go, as each window's own cache did;
  /// a folder it lets go that no other tree shows is held to the shared limit from then on.
  private func trimShown(viewer: UUID, keeping key: Key) {
    let mine = folders.compactMap { other, folder in folder.shown[viewer].map { (other, $0) } }
    var count = mine.count, files = mine.reduce(0) { $0 + $1.1.listing.result.files.count }
    guard count > Self.maximumFolders || files > Self.maximumFiles else { return }
    for (other, shown) in mine.sorted(by: { $0.1.used < $1.1.used })
      where other != key && (count > Self.maximumFolders || files > Self.maximumFiles) {
      folders[other]?.shown.removeValue(forKey: viewer)
      count -= 1; files -= shown.listing.result.files.count
    }
    trimShared(keeping: key)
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

  /// The removal of `path` from `key`'s folder at `date` is forgotten: it is written into every listing of the folder
  /// kept from before it, the host's latest and what each tree shows, so no tree's folder is let go for it; a load of
  /// the folder asked before it and still on its way leaves the file out when it arrives.
  private func bakeIn(_ path: PathKey, removedAt date: Date, key: Key) {
    if var folder = folders[key] {
      if folder.newest.asked < date { folder.newest = folder.newest.leavingOut([path]) }
      for (viewer, shown) in folder.shown where shown.asked < date { folder.shown[viewer]?.listing = shown.listing.leavingOut([path]) }
      folders[key] = folder
    }
    if asks[key]?.values.contains(where: { $0 < date }) == true { exclusions[key, default: [:]][path] = date }
  }

  /// `listing` without the forgotten removals of its folder made after it was asked for.
  private func excluding(_ listing: Listing, key: Key) -> Listing {
    guard let excluded = exclusions[key] else { return listing }
    let paths = Set(excluded.filter { $0.value > listing.asked }.keys)
    return paths.isEmpty ? listing : listing.leavingOut(paths)
  }

  private func without(_ removed: [PathKey: Removal], _ listing: Listing) -> ScanResult {
    func kept(_ path: String) -> Bool { Self.keeps(path, listedAt: listing.asked, removed) }
    guard !removed.isEmpty else { return listing.result }
    let old = listing.result
    var result = ScanResult(photos: old.photos.filter { kept($0.relativePath) }, rootFolder: old.rootFolder,
                            files: old.files.filter { kept($0.relativePath) })
    result.reviewLibrary = old.reviewLibrary; result.limitedHost = old.limitedHost
    return result
  }
}
