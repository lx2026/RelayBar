import Composition
import Foundation
import PreviewSupport
import ReaderCore

extension FeatureContext {
  /// Runs one search read as owned work of this feature, the one that gave the source: cancelled when the feature is
  /// withdrawn and joined before it finishes unloading, so a withdrawn feature or a cancelled caller gets an error,
  /// never text. The read itself runs off the main actor.
  func ownedSearchRead<T: Sendable>(_ read: @escaping @Sendable () async throws -> T) async throws -> T {
    try await perform("search text") { try await SearchReadHop.run(read) }
  }
}

private enum SearchReadHop {
  /// Leaves the main actor for the read, keeping the task's locals (the index's walker) and its cancellation.
  @concurrent static func run<T: Sendable>(_ read: @Sendable () async throws -> T) async throws -> T { try await read() }
}

/// How a source a plugin gives reads in a host's realm: each read owned by the feature that gave it, off the main
/// actor, one file at a time. Offered by the realm itself, whichever plugins are on.
struct SearchReadsFeature: Feature {
  /// The kinds of the mounted plugins.
  @Constant var kinds: KindCatalog
  @Offer(ReaderKeys.SearchReads.self) var reads
  func run(_ context: FeatureContext) async throws { reads.set(HostSearchReadPlace(kinds: kinds)) }
}

struct HostSearchReadPlace: SearchReadPlace {
  let kinds: KindCatalog
  var isOnHost: Bool { true }
  @MainActor func reads(for context: FeatureContext) throws -> SearchReads {
    SearchReads(run: { read in try await context.ownedSearchRead(read) })
  }
}

/// ReaderCore's `SearchTextAccess` over a host's files, one per index. Every read checks that the path resolves to
/// itself, that the bytes read are exactly the listed size and that the file is still as it was listed, as File Search
/// checked each document before it read sources; a read through it yields to pages a person opens.
struct HostSearchAccess: SearchTextAccess {
  let files: any RemoteFiles
  /// The files more than one read of this pass fetches, read once (S7: a `.txt` that is a document and an image's
  /// companion); nil outside a pass.
  var shared: SharedReads?

  private static func path(_ file: ViewerFile) throws -> String {
    guard case .host(_, let path) = file.place else { throw CompositionError("Search location changed.") }
    return path
  }

  func bytes(of file: ViewerFile, limit: Int) async throws -> Data {
    guard let shared else { return try await read(file, limit: limit) }
    let data = try await shared.bytes(SharedReads.key(file)) { try await read(file, limit: limit) }
    guard data.count <= limit else { throw CompositionError("File exceeds the reading limit.") }
    return data
  }

  private func read(_ file: ViewerFile, limit: Int) async throws -> Data {
    let path = try Self.path(file)
    guard let stamp = FileStamp(searchStamp: file.stamp), let size = stamp.size, size <= UInt64(limit) else {
      throw CompositionError("File exceeds the reading limit.")
    }
    guard try await files.resolve(path).isSamePath(path) else { throw CompositionError("The file moved.") }
    let data = try await files.read(path, limit: limit)
    guard size == UInt64(data.count), try await files.stat(path) == stamp else {
      throw CompositionError("The file changed while it was read.")
    }
    return data
  }

  /// No text for bytes holding a zero byte or not UTF-8.
  func text(of file: ViewerFile) async throws -> String? {
    let data = try await bytes(of: file, limit: PreviewLimits.companionBytes)
    return data.contains(0) ? nil : String(data: data, encoding: .utf8)
  }

  /// Each companion's text as both apps read a host's companions (`PromptText.hostCompanionText`), each read and
  /// checked as any file is.
  func hostCompanionText(of file: SearchFile) async -> [String?] {
    await PromptText.hostCompanionText(of: file) { try await bytes(of: $0, limit: PreviewLimits.companionBytes) }
  }
}

/// The files more than one read of one pass fetches: the first read's bytes are given to the others, so the file is
/// read once, and let go after its last use.
final class SharedReads: @unchecked Sendable {
  private let lock = NSLock()
  private var waiting: [String: (uses: Int, read: Task<Data, any Error>?)]

  /// `uses`: how many reads of the pass fetch each file, by `key`; a file fetched once is read as any file is.
  init(_ uses: [String: Int]) { waiting = uses.filter { $0.value > 1 }.mapValues { ($0, nil) } }

  /// A file as a pass fetches it: its path and the stamp it was listed with.
  static func key(_ file: ViewerFile) -> String { file.id + "\u{0}" + file.stamp }

  func bytes(_ key: String, read: @escaping @Sendable () async throws -> Data) async throws -> Data {
    let task: Task<Data, any Error>? = lock.withLock {
      guard var entry = waiting[key] else { return nil }
      let task = entry.read ?? Task { try await read() }
      entry.uses -= 1
      entry.read = task
      waiting[key] = entry.uses > 0 ? entry : nil
      return task
    }
    guard let task else { return try await read() }
    return try await task.value
  }
}
