import Composition
import Foundation
import ReaderCore
import RelayTransport

package let logPlugin = PluginDescriptor(
  id: "log-follow", title: "Log Follow",
  summary: "Follow a growing text file.", symbol: "text.alignleft", isOnByDefault: false,
  group: .pages, position: 50)
package let deletePlugin = PluginDescriptor(
  id: "delete-undo", title: "Delete with Undo",
  summary: "Delete a file with five seconds to undo.", symbol: "trash", isOnByDefault: false,
  group: .files, position: 10)

/// Whether Log Follow offers to follow a file: a text file, as the catalog of the mounted reader plugins names text.
package func canFollow(_ path: String, kinds: KindCatalog) -> Bool {
  let ext = (path as NSString).pathExtension.lowercased()
  return Format.text.descriptor(.all(kinds)).extensions.contains(ext)
    || ["out", "err", "text", "md", "json", "csv", "tsv"].contains(ext)
}
struct DeleteFeature: Feature {
  @Contribute(ReaderKeys.FileActions.self) var actions
  @Need(Files.self) var files
  func run(_ context: FeatureContext) async throws {
    // The screen asks first and gives five seconds to undo; the feature's own step runs once the person agrees, so a
    // plugin turned off in the meantime removes nothing.
    try actions.add(
      FileActionContribution(
        id: "delete", placements: [.mobileFileMenu(order: FileMenuOrder.delete)], role: .destructive,
        title: { _ in "Delete…" },
        isVisible: { action in action.target.map { action.host.canRemove($0) } ?? false }
      ) { action in
        guard let target = action.target else { return }
        action.host.remove(target) { try context.checkActive() }
      })
  }
}
struct LogFeature: Feature {
  /// The page it gives, which follows a growing file.
  static let page = "log"
  @Constant var kinds: KindCatalog
  @Contribute(ReaderKeys.FileActions.self) var actions
  @Contribute(Pages.self) var pages
  func run(_ context: FeatureContext) async throws {
    try pages.add(.init(id: Self.page) { view, path in view.log(path) })
    try actions.add(
      FileActionContribution(
        id: "follow", placements: [.mobileFileMenu(order: FileMenuOrder.follow)], title: { _ in "Follow log" },
        isVisible: { action in
          guard case .file(let file)? = action.target else { return false }
          return canFollow(FileActionContext.Target.file(file).path, kinds: kinds)
        }
      ) { action in
        try context.checkActive()
        if case .file(let file)? = action.target { action.host.show(file, page: "log") }
      })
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

extension MobilePlugin {
  /// Log Follow: a file menu item that follows a growing text file on the log page it gives.
  static let logFollow = MobilePlugin(logPlugin, declares: [.declare(MobileDeclarations.Pages.self, LogFeature.page)]) { place in
    [FeatureNode("pages.follow") { LogFeature(kinds: place.kinds) }]
  }
  /// Delete with Undo: a file menu item that deletes with five seconds to undo.
  static let deleteWithUndo = MobilePlugin(deletePlugin) { _ in [FeatureNode("actions.remove") { DeleteFeature() }] }
}
