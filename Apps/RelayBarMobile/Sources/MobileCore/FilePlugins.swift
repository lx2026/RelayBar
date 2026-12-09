import Composition
import Foundation
import ReaderCore
import RelayTransport

package let logPlugin = PluginDescriptor(
  id: "log-follow", title: "Log Follow",
  summary: "Follow a growing text file.", symbol: "text.alignleft", isOnByDefault: false,
  group: "Pages")
package let deletePlugin = PluginDescriptor(
  id: "delete-undo", title: "Delete with Undo",
  summary: "Delete a file with five seconds to undo.", symbol: "trash", isOnByDefault: false,
  group: "Files")

package func canFollow(_ path: String) -> Bool {
  let ext = (path as NSString).pathExtension.lowercased()
  return Format.text.descriptor.extensions.contains(ext)
    || ["out", "err", "text", "md", "json", "csv", "tsv"].contains(ext)
}
/// Delete with Undo: the shared Delete action, which the screen asks about first and gives five seconds to undo. The
/// removal checks that this feature still runs once the wait is over, so a plugin turned off in the meantime removes
/// nothing. Its keys are at the window and the file list, places mobile does not have (`KeyPlace`): the app's keys
/// (`FileActionContribution.appKeys`) hold them whether or not this plugin is on, so it gives Delete without them.
struct DeleteFeature: Feature {
  @Contribute(ReaderKeys.FileActions.self) var actions
  @Need(Files.self) var files
  func run(_ context: FeatureContext) async throws {
    try actions.add(BuiltInActions.delete.withoutKeys().offered(by: context))
  }
}
/// Log Follow: a page that follows a growing file, and Follow log in a text file's row menu.
struct LogFeature: Feature {
  /// The page it gives, which follows a growing file.
  static let page = "log"
  @Contribute(ReaderKeys.FileActions.self) var actions
  @Contribute(Pages.self) var pages
  func run(_ context: FeatureContext) async throws {
    try pages.add(.init(id: Self.page) { view, path in view.log(path) })
    try actions.add(MobileActions.follow.offered(by: context))
  }
}

@MainActor package final class PendingRemoval: ObservableObject {
  package init() {}
  @Published package private(set) var submitted = false
  private var timer: Task<Void, Never>?
  package func schedule(
    wait: Duration = .seconds(5), remove: @escaping @MainActor () async throws -> Void,
    finish: @escaping @MainActor (String?) -> Void
  ) {
    guard timer == nil else { return }
    submitted = false
    timer = Task {
      do { try await Task.sleep(for: wait) } catch { return }
      // Undo can run after the sleep has finished but before this task resumes.
      guard !Task.isCancelled else { return }
      submitted = true
      do {
        try await remove()
        finish(nil)
      } catch { finish(error.localizedDescription) }
      timer = nil
    }
  }
  package func undo() {
    guard !submitted else { return }
    timer?.cancel()
    timer = nil
  }
}

package struct LogCursor: Sendable {
  package init() {}
  private var identity: SFTPTailIdentity?
  private var offset: UInt64?
  private var bytes = Data()
  package var text: String { String(decoding: bytes, as: UTF8.self) }
  mutating func append(_ addition: Data, reset: Bool) {
    if reset { bytes.removeAll() }
    bytes.append(addition)
    if bytes.count > 65536 { bytes = Data(bytes.suffix(65536)) }
  }
  package mutating func poll(_ path: String, files: any RemoteFiles) async throws {
    if let adapter = (files as? RemoteAdapter) ?? (files as? IndexedFiles<RemoteAdapter>)?.base {
      let client = try await adapter.session.sftp()
      let start: UInt64
      if let offset {
        start = offset
      } else {
        let size = try await files.stat(path).size ?? 0
        start = size - min(size, 65536)
      }
      let result = try await client.tail(path, offset: start, identity: identity)
      try Task.checkCancellation()
      append(result.bytes, reset: result.reset)
      offset = result.reset ? nil : result.nextOffset
      identity = result.reset ? nil : result.identity
    } else {
      let snapshot = try await files.read(path, limit: 2 << 20)
      try Task.checkCancellation()
      append(snapshot, reset: true)
    }
  }
}
