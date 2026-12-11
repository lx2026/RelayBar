import Combine
import Foundation
import PreviewSupport

public struct RemoteScanSnapshot: Sendable {
  public let photos: [PhotoItem]
  public let files: [PhotoItem]
  public let folders: Int
  public let issues: [String]
  public let finished: Bool
  /// Folders met on the way down and not entered because of their name (`SkippedFolders`), by path.
  public var skipped: [String] = []
}

public enum RemoteSubfolderScan {
  /// Breadth-first, one directory request at a time. No file contents are fetched here. Folders named in
  /// `SkippedFolders` are not entered below `path`; `path` itself always is.
  @MainActor public static func run(index: RemoteFolderIndex, path: String,
    maximumFolders: Int = RemoteFolderIndex.maximumFolders,
    maximumAssets: Int = RemoteFolderIndex.maximumAssets,
    publish: (RemoteScanSnapshot) -> Void) async throws {
    var queue: [(String, Int)] = [(path, 0)], cursor = 0, folders = 0
    let found = Found()
    var issues: [String] = [], skipped: [String] = []
    // A file a person removes while the scan runs leaves what it found at once: everything found so far came from a
    // listing asked for before the removal, and a later listing already leaves the file out.
    let watch = index.removals.sink { paths in
      found.files.removeAll { paths.contains($0.relativePath.pathKey) }
      found.photos.removeAll { paths.contains($0.relativePath.pathKey) }
    }
    defer { watch.cancel() }
    var lastPublish = ContinuousClock.now
    while cursor < queue.count {
      try Task.checkCancellation()
      guard folders < maximumFolders else {
        issues.append("Stopped at \(maximumFolders) folders. Choose a smaller folder to continue."); break
      }
      let (current, depth) = queue[cursor]; cursor += 1; folders += 1
      do {
        let result = try await index.load(current)
        try Task.checkCancellation()
        let remaining = max(0, maximumAssets - found.files.count)
        let admitted = Array(result.files.prefix(remaining)), ids = Set(admitted.map(\.id))
        found.files.append(contentsOf: admitted)
        found.photos.append(contentsOf: result.photos.filter { ids.contains($0.id) })
        if result.files.count > remaining || (found.files.count == maximumAssets && (!result.rootFolder.children.isEmpty || cursor < queue.count)) {
          issues.append("Stopped at \(maximumAssets) files. Choose a smaller folder to continue."); break
        }
        if depth < RemoteFolderIndex.maximumDepth {
          // Queue only as many paths as can actually be visited, plus one sentinel for the limit notice.
          let room = max(0, maximumFolders + 1 - queue.count)
          let entered = result.rootFolder.children.filter { !SkippedFolders.contains($0.name) }
          skipped += result.rootFolder.children.filter { SkippedFolders.contains($0.name) }.map(\.relativePath)
          queue.append(contentsOf: entered.prefix(room).map { ($0.relativePath, depth + 1) })
        } else if !result.rootFolder.children.isEmpty {
          issues.append("Depth limit reached at \(current). Open that folder to continue.")
        }
      } catch is CancellationError { throw CancellationError() }
      catch {
        issues.append("\(current): \(error.localizedDescription)")
        // Don't hammer an offline host hundreds of times after repeated failures.
        if issues.count >= 3 { issues.append("Stopped after three folder errors. Refresh to retry."); break }
      }
      if folders == 1 || lastPublish.duration(to: .now) >= .milliseconds(150) {
        publish(RemoteScanSnapshot(photos: found.photos, files: found.files, folders: folders, issues: issues, finished: false,
                                   skipped: skipped))
        lastPublish = .now
      }
    }
    try Task.checkCancellation()
    publish(RemoteScanSnapshot(photos: found.photos, files: found.files, folders: folders, issues: issues, finished: true,
                               skipped: skipped))
  }

  /// What the scan has found so far, which a removal can shorten between its steps.
  @MainActor private final class Found {
    var photos: [PhotoItem] = []
    var files: [PhotoItem] = []
  }
}
