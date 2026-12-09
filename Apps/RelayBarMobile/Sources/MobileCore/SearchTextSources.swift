import Composition
import Foundation
import PreviewSupport
import ReaderCore

/// The text of documents on a host, for File Search: Markdown and plain text up to 2 MiB, read whole as UTF-8, or no
/// text when the file holds a zero byte or is not UTF-8. File Search's own source: its plugin gives it beside the index.
enum MobileDocumentText {
  /// The id its text is cached and saved under: the one document text had before File Search read sources, so text a
  /// build saved before is found without reading the document again.
  static let id = IndexedBody.source
  static let maximumBytes = Int64(PreviewLimits.companionBytes)

  static func reads(_ file: SearchFile) -> Bool {
    file.file.isOnHost && !file.isArchived && file.file.size <= maximumBytes
      && SearchTextMatch.extensions.contains((file.file.name as NSString).pathExtension.lowercased())
  }

  /// `own` runs each read as owned work of the feature that gave the source.
  static func source(
    own: @escaping @Sendable (@escaping @Sendable () async throws -> SearchTextResult?) async throws -> SearchTextResult?
  ) -> SearchTextSourceContribution {
    SearchTextSourceContribution(
      id: id, order: 0, reads: { reads($0) },
      read: { file, access in try await own { try await access.text(of: file.file).map { SearchTextResult(text: $0) } } })
  }
}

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

/// File Search's document text source, while File Search runs in the realm.
struct DocumentTextFeature: Feature {
  @Contribute(ReaderKeys.SearchTextSources.self) var sources
  func run(_ context: FeatureContext) async throws {
    let source = MobileDocumentText.source { try await context.ownedSearchRead($0) }
    try sources.add(source, order: source.order)
  }
}

/// ReaderCore's `SearchTextAccess` over a host's files, one per index. Every read checks that the path resolves to
/// itself, that the bytes read are exactly the listed size and that the file is still as it was listed, as File Search
/// checked each document before it read sources; a read through it yields to pages a person opens.
struct HostSearchAccess: SearchTextAccess {
  let files: any RemoteFiles

  private static func path(_ file: ViewerFile) throws -> String {
    guard case .host(_, let path) = file.place else { throw CompositionError("Search location changed.") }
    return path
  }

  func bytes(of file: ViewerFile, limit: Int) async throws -> Data {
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

  /// Each companion's text, within the companion budget, read and checked as any file is; a companion larger than a
  /// companion may be, or not text, is left out, and nil stands for one that could not be read.
  func hostCompanionText(of file: SearchFile) async -> [String?] {
    var remaining = PreviewLimits.companionCharacters
    var failed = Set<Int>()
    let read = await CompanionText.read(Array(file.companions.enumerated()), remaining: &remaining) { item -> String? in
      let (index, companion) = item
      guard companion.size <= Int64(PreviewLimits.companionBytes) else { return nil }
      do {
        return PromptText.companionText(
          data: try await bytes(of: companion, limit: PreviewLimits.companionBytes), name: companion.name)
      } catch {
        failed.insert(index)
        return ""
      }
    }
    return read.map { failed.contains($0.name.offset) ? nil : $0.text }
  }
}
