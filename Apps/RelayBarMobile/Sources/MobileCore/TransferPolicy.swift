import Combine
import Composition
import Foundation
import Network

/// One monitor per runtime. File operations consult it between bounded reads.
@MainActor package final class TransferPolicy: ObservableObject {
  private let monitor = NWPathMonitor()
  let changes = PassthroughSubject<Void, Never>()
  private var previous: NWPath?
  /// Set by the path monitor; tests set it to stand for a costly network.
  @Published package internal(set) var costly = false
  init() {
    monitor.pathUpdateHandler = { [weak self] path in
      let costly = Self.restrict(
        enabled: true, expensive: path.isExpensive, constrained: path.isConstrained)
      Task { @MainActor in
        guard let self else { return }
        self.costly = costly
        let old = self.previous
        self.previous = path
        if let old, old != path { self.changes.send() }
      }
    }
    monitor.start(queue: DispatchQueue(label: "reader.path"))
  }
  deinit { monitor.cancel() }
  nonisolated static func restrict(enabled: Bool, expensive: Bool, constrained: Bool) -> Bool {
    enabled && (expensive || constrained)
  }
}

package protocol RangeFiles: RemoteFiles {
  func bytes(_ path: String, range: Range<UInt64>, interactive: Bool) async throws -> Data
}

package struct MediaSource: Sendable {
  package let path: String
  package let size: Int64
  let files: any RangeFiles
  package init(path: String, stamp: FileStamp, files: any RemoteFiles) throws {
    guard let ranged = files as? any RangeFiles, let length = stamp.size,
      let size = Int64(exactly: length), size > 0
    else { throw CompositionError("Media size unavailable.") }
    self.path = path
    self.size = size
    self.files = ranged
  }
  package func read(offset: Int64, length: Int, interactive: Bool) async throws -> Data {
    try Task.checkCancellation()
    guard offset >= 0, offset <= size, length >= 0 else { throw URLError(.badURL) }
    let count = min(size - offset, Int64(length))
    let bytes = try await files.bytes(
      path, range: UInt64(offset)..<UInt64(offset + count), interactive: interactive)
    try Task.checkCancellation()
    guard bytes.count == count else { throw CompositionError("The video changed during playback.") }
    return bytes
  }
}

package let dataSaverPlugin = PluginDescriptor(
  id: "data-saver", title: "Data Saver", summary: "Reduce remote data use.", symbol: "leaf", isOnByDefault: true,
  group: .network, position: 50)

extension MobilePlugin {
  /// Data Saver: the realm saves data, which holds transfers back on a costly network, gives no thumbnails there and
  /// defers the file index; its node follows the network for the thumbnail budget.
  static let dataSaver = MobilePlugin(dataSaverPlugin, declares: [.declare(MobileDeclarations.SavesData.self, true)]) {
    place in [FeatureNode("thumbnail-budget") { ThumbnailPolicyFeature(policy: place.policy) }]
  }
}

extension TransferPolicy {
  /// The largest file a host's thumbnail is made from: none on a costly network while the place saves data. Known from
  /// what the place declares, so a list's first paint starts no thumbnail fetch on a costly network.
  package static func thumbnailLimit(savesData: Bool, costly: Bool) -> Int {
    savesData && costly ? 0 : DocumentCache.thumbnailSourceLimit
  }
}

/// Data Saver's node: the thumbnail budget, following the network.
struct ThumbnailPolicyFeature: Feature {
  @Constant var policy: TransferPolicy
  @Offer(ThumbnailLimit.self) var limit
  func run(_ context: FeatureContext) async throws {
    let subscription = policy.$costly.removeDuplicates().sink { costly in
      limit.set(TransferPolicy.thumbnailLimit(savesData: true, costly: costly))
    }
    try context.effect("Thumbnail path monitor", cancel: { subscription.cancel() }) {}
  }
}
