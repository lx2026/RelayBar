import Foundation

/// Disposable media only. Favorites and folder bookmarks are stored separately.
public enum RemoteSessionStorage {
  /// In the process's temporary folder. `TMPDIR` names it when set, as it is for an app the system starts, so a
  /// second copy given its own folder never clears this one's.
  public static let root = URL(fileURLWithPath: ProcessInfo.processInfo.environment["TMPDIR"] ?? NSTemporaryDirectory(),
                               isDirectory: true)
    .appendingPathComponent("ReaderRemoteSession", isDirectory: true)

  public static func start() {
    clear()
    let oldCache = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("ReaderRemotePreviews-v1", isDirectory: true)
    try? FileManager.default.removeItem(at: oldCache)
  }

  public static func clear() { try? FileManager.default.removeItem(at: root) }
}
