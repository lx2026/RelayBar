import CoreData
import Foundation
import OSLog
import SwiftData

/// The reader's catalog: recent folders, favourites, and the folder baselines and opened times beside them.
/// Models are only ever added. SwiftData adds a new model's table to an existing store when it opens it and
/// leaves the existing rows alone; the store is never deleted or replaced.
public enum ReaderCatalogStore {
  public static let models: [any PersistentModel.Type] = [LibraryRootRecord.self, FavoriteRecord.self, OpenedFileRecord.self, FolderBaselineRecord.self]
  public static let schema = Schema(models)

  /// Opens the catalog at `url`.
  public static func open(at url: URL) throws -> ModelContainer {
    try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: url))
  }

  /// The bookmark a library root is kept by: the one form the catalog makes and resolves.
  public static func bookmark(for url: URL) throws -> Data {
    try url.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil)
  }

  /// What became of a root whose bookmark the catalog's own form could not resolve.
  public enum RootOutcome: String, Sendable {
    /// Found from the earlier app's bookmark; the catalog remakes the bookmark in its own form.
    case relocated
    /// Not found; the folder is listed as unavailable and looked for again the next time it is used.
    case unreadable
  }

  /// Where a root's outcome is told: RelayBar's carry-over lines in the system log. Tests replace it.
  @MainActor public static var rootLog: (String) -> Void = {
    let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "com.lx2026.RelayBar", category: "carry-over")
    return { line in logger.notice("\(line, privacy: .public)") }
  }()
  /// Each root's outcomes told in this run, so a recent folder listed again and again is told once.
  @MainActor private static var told: Set<String> = []

  /// Resolves a root's bookmark, without asking the person anything. The catalog's own form is tried first. A
  /// bookmark the earlier, separate app made does not resolve in that form; its folder is then found by resolving it
  /// without a security scope, which follows a moved folder, and then from the bookmark's own record of its path.
  /// Such a folder is returned with `isStale` set, so the caller remakes the bookmark in the catalog's form. When
  /// neither finds it, the first error is thrown. Nothing is resolved before a root is used.
  @MainActor static func resolve(_ bookmark: Data, root: UUID, isStale: inout Bool) throws -> URL {
    do {
      return try URL(resolvingBookmarkData: bookmark, options: [.withSecurityScope, .withoutUI], relativeTo: nil, bookmarkDataIsStale: &isStale)
    } catch {
      guard let url = earlierLocation(bookmark) else {
        tell(.unreadable, root: root)
        throw error
      }
      tell(.relocated, root: root)
      isStale = true
      return url
    }
  }

  /// The folder an earlier app's bookmark names, if it is there.
  private static func earlierLocation(_ bookmark: Data) -> URL? {
    var stale = false
    if let url = try? URL(resolvingBookmarkData: bookmark, options: [.withoutUI, .withoutMounting], relativeTo: nil,
                          bookmarkDataIsStale: &stale) {
      return url
    }
    guard let path = URL.resourceValues(forKeys: [.pathKey], fromBookmarkData: bookmark)?.path else { return nil }
    var directory: ObjCBool = false
    guard FileManager.default.fileExists(atPath: path, isDirectory: &directory), directory.boolValue else { return nil }
    return URL(fileURLWithPath: path, isDirectory: true)
  }

  /// One line per root and outcome in a run, in fixed words only.
  @MainActor private static func tell(_ outcome: RootOutcome, root: UUID) {
    guard told.insert("\(root.uuidString) \(outcome.rawValue)").inserted else { return }
    rootLog("root result=\(outcome.rawValue)")
  }

  /// What a carried-over catalog held.
  public struct CarriedCatalog: Equatable, Sendable {
    public var roots = 0
    public var favorites = 0
    public var openedFiles = 0
    public var baselines = 0
  }

  /// Copies the catalog at `source` to `destination` with SQLite's own backup, which takes the source's locks and reads
  /// its write-ahead log, so the copy is whole even while another app has the source open. The source is opened
  /// read-only and never changed. Records are copied as they are, with their identifiers and bookmarks, and only
  /// counted; no folder is looked at, so nothing is asked of the person at launch. The copy is opened once, to bring
  /// an earlier schema up to date and to leave it in one file, then renamed into place, so a failure leaves nothing at
  /// `destination`. An existing `destination` is never replaced.
  public static func carryOver(from source: URL, to destination: URL) throws -> CarriedCatalog {
    let files = FileManager.default
    guard !files.fileExists(atPath: destination.path) else { throw CocoaError(.fileWriteFileExists) }
    let folder = destination.deletingLastPathComponent()
    try files.createDirectory(at: folder, withIntermediateDirectories: true)
    let copy = folder.appendingPathComponent(".\(destination.lastPathComponent).\(UUID().uuidString).carry")
    let removeCopy = { for suffix in ["", "-wal", "-shm", "-journal"] { try? files.removeItem(atPath: copy.path + suffix) } }
    do {
      guard let model = NSManagedObjectModel.makeManagedObjectModel(for: models) else { throw CocoaError(.coreData) }
      try NSPersistentStoreCoordinator(managedObjectModel: model).replacePersistentStore(
        at: copy, destinationOptions: nil, withPersistentStoreFrom: source,
        sourceOptions: [NSReadOnlyPersistentStoreOption: true], type: .sqlite)
      // SwiftData keeps persistent history, and Core Data opens such a store read-only unless it keeps it too. A
      // rollback journal leaves the copy in one file to rename; SwiftData returns it to a write-ahead log when it opens it.
      let coordinator = NSPersistentStoreCoordinator(managedObjectModel: model)
      let store = try coordinator.addPersistentStore(type: .sqlite, at: copy, options: [
        NSMigratePersistentStoresAutomaticallyOption: true, NSInferMappingModelAutomaticallyOption: true,
        NSPersistentHistoryTrackingKey: true, NSSQLitePragmasOption: ["journal_mode": "DELETE"]])
      let context = NSManagedObjectContext(concurrencyType: .privateQueueConcurrencyType)
      context.persistentStoreCoordinator = coordinator
      let carried = try context.performAndWait {
        func count(_ model: any PersistentModel.Type) throws -> Int {
          try context.count(for: NSFetchRequest<NSManagedObject>(entityName: String(describing: model)))
        }
        return try CarriedCatalog(roots: count(LibraryRootRecord.self), favorites: count(FavoriteRecord.self),
                                  openedFiles: count(OpenedFileRecord.self), baselines: count(FolderBaselineRecord.self))
      }
      try coordinator.remove(store)
      // Everything must be in the one file that is renamed.
      for suffix in ["-wal", "-journal"] where files.fileExists(atPath: copy.path + suffix) { throw CocoaError(.fileWriteUnknown) }
      try files.moveItem(at: copy, to: destination)
      removeCopy()
      return carried
    } catch {
      removeCopy()
      throw error
    }
  }
}
