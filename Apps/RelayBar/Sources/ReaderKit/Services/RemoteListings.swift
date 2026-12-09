import DocumentReview
import Foundation

/// The reader's one record of what each remote folder held when it was last listed, shared by the session's client,
/// its folder trees and its documents' resources. Each asks for a listing no older than it needs. RelayBar keeps its
/// own record of what it listed, and every call is still checked against that.
///
/// Folders are keyed by their bytes: two folders whose names differ only in Unicode spelling are two folders on the
/// host, and one is never served the other's listing.
public final class RemoteListings: @unchecked Sendable {
  /// Enough for a tree's folders and a document's resources together; the least recently used listing goes first.
  public static let maximumFolders = 128
  public static let maximumFiles = 40_000
  private struct Key: Hashable { let source: String; let path: PathKey }
  private struct Listing {
    var result: ScanResult
    /// When the host listed it; nil once a refresh has set it aside, so only a download's check still reads it.
    var date: Date?
    var used: Date
    /// Files a person removed in the reader since the listing: a tree shows the folder without them.
    var removed: Set<PathKey> = []
  }
  private let lock = NSLock()
  private var listings: [Key: Listing] = [:]

  public init() {}

  /// Keeps what the host just listed for `path`, in place of anything kept for it before.
  public func record(_ result: ScanResult, source: String, path: String, at date: Date = .now) {
    lock.withLock {
      let key = Key(source: source, path: path.pathKey)
      listings[key] = Listing(result: result, date: date, used: date)
      var files = listings.values.reduce(0) { $0 + $1.result.files.count }
      for other in listings.keys.sorted(by: { listings[$0]!.used < listings[$1]!.used })
        where other != key && (listings.count > Self.maximumFolders || files > Self.maximumFiles) {
        if let gone = listings.removeValue(forKey: other) { files -= gone.result.files.count }
      }
    }
  }

  /// The host's latest listing of `path`, however old and whatever was removed since: what a download is checked
  /// against before RelayBar is asked for it.
  public func latest(source: String, path: String) -> ScanResult? {
    lock.withLock { listings[Key(source: source, path: path.pathKey)]?.result }
  }

  /// A listing of `path` made at or after `date` and not set aside since, or nil. `shown` leaves out the files a
  /// person removed in the reader since it was made, as a tree shows the folder.
  public func listing(source: String, path: String, notBefore date: Date, shown: Bool = false) -> ScanResult? {
    lock.withLock {
      let key = Key(source: source, path: path.pathKey)
      guard let listing = listings[key], let made = listing.date, made >= date else { return nil }
      listings[key]?.used = .now
      return shown ? Self.shown(listing) : listing.result
    }
  }

  /// The folders of `source` listed at or after `date` and not set aside since.
  public func folders(source: String, listedSince date: Date) -> [String] {
    lock.withLock {
      listings.compactMap { key, listing in
        key.source == source && (listing.date.map { $0 >= date } ?? false) ? String(decoding: key.path.bytes, as: UTF8.self) : nil
      }
    }
  }

  /// Sets aside every listing of `source` at or under `path`: no reader is served it again until the host lists the
  /// folder anew, though a download is still checked against it.
  public func setAside(source: String, under path: String, where contains: (String, String) -> Bool) {
    lock.withLock {
      for key in listings.keys where key.source == source && contains(String(decoding: key.path.bytes, as: UTF8.self), path) {
        listings[key]?.date = nil
      }
    }
  }

  /// Leaves `paths` out of every listing of `source` a tree is shown, until each folder is listed again.
  public func remove(_ paths: Set<PathKey>, source: String) {
    lock.withLock {
      for key in listings.keys where key.source == source { listings[key]?.removed.formUnion(paths) }
    }
  }

  public func clear() { lock.withLock { listings.removeAll() } }

  private static func shown(_ listing: Listing) -> ScanResult {
    guard !listing.removed.isEmpty else { return listing.result }
    let old = listing.result, removed = listing.removed
    var result = ScanResult(photos: old.photos.filter { !removed.contains($0.relativePath.pathKey) }, rootFolder: old.rootFolder,
                            files: old.files.filter { !removed.contains($0.relativePath.pathKey) })
    result.reviewLibrary = old.reviewLibrary; result.limitedHost = old.limitedHost
    return result
  }
}
