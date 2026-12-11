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

  /// Where a root's outcome is told: system log lines under the category RelayBar 40's carry-over used. Tests replace it.
  @MainActor public static var rootLog: (String) -> Void = {
    let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "com.lx2026.RelayBar", category: "carry-over")
    return { line in logger.notice("\(line, privacy: .public)") }
  }()
  /// Each root's outcomes told in this run, so a recent folder listed again and again is told once.
  @MainActor private static var told: Set<String> = []

  /// Resolves a root's bookmark, without asking the person anything. The catalog's own form is tried first. A
  /// bookmark the earlier, separate app made, which RelayBar 40 copied into the catalog, does not resolve in that form;
  /// its folder is then found by resolving it without a security scope, which follows a moved folder, and then from
  /// the bookmark's own record of its path.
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
}
