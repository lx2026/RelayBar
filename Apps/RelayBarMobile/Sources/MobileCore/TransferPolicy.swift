import Combine
import Composition
import Foundation
import Network

/// One monitor per runtime. File operations consult it between bounded reads.
@MainActor package final class TransferPolicy: ObservableObject {
  private let monitor = NWPathMonitor()
  let changes = PassthroughSubject<Void, Never>()
  private var previous: NWPath?
  /// Set only through `receive`, the monitor's input.
  @Published package private(set) var costly = false
  init() {
    monitor.pathUpdateHandler = { [weak self] path in
      let expensive = path.isExpensive
      let constrained = path.isConstrained
      Task { @MainActor in
        guard let self else { return }
        let old = self.previous
        self.previous = path
        self.receive(expensive: expensive, constrained: constrained, moved: old != nil && old != path)
      }
    }
    monitor.start(queue: DispatchQueue(label: "reader.path"))
  }
  /// The monitor's input: what one path update says. The system's monitor calls it on each update; tests call it to
  /// stand for a network update.
  package func receive(expensive: Bool, constrained: Bool, moved: Bool) {
    costly = Self.restrict(enabled: true, expensive: expensive, constrained: constrained)
    if moved { changes.send() }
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
