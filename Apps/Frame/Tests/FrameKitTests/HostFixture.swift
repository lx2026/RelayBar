import BridgeProtocol
import Foundation
@testable import FrameKit

/// A remote file host whose answers a test supplies, one closure per call. A call the test gave no answer for is
/// refused, as RelayBar refuses a call it cannot serve.
@MainActor final class HostFixture: RemoteFileHost {
  typealias List = @Sendable (_ sourceID: String, _ path: String, _ openLibrary: Bool, _ recheck: Bool) async throws -> BridgeListing
  typealias Fetch = @Sendable (_ listingID: UUID, _ entry: String, _ path: String, _ directory: URL,
                               _ progress: @escaping @Sendable (Int64) -> Void) async throws -> URL
  typealias Preview = @Sendable (_ listingID: UUID, _ path: String, _ pixels: Int, _ fingerprint: String?) async throws -> BridgeAssetResult
  typealias Change = @Sendable (_ change: BridgeChange, _ listingID: UUID, _ path: String, _ recordID: UUID?) async throws -> UUID?
  typealias Delete = @Sendable (_ root: String, _ targets: [BridgeDeleteTarget]) async throws -> [BridgeDeleteOutcome]
  typealias Transfer = @Sendable (_ path: String, _ local: URL, _ progress: @escaping @Sendable (Int64, Int64?) -> Void) async throws -> Void
  typealias Comments = @Sendable (_ libraryID: UUID, _ document: String, _ text: String?, _ expected: String?) async throws -> BridgeComments

  private let catalogAnswer: @Sendable () async throws -> BridgeCatalog
  private let listAnswer: List
  private let statsAnswer: @Sendable (_ root: String, _ paths: [String]) async throws -> [BridgeEntry]
  private let fetchAnswer: Fetch
  private let previewAnswer: Preview
  private let changeAnswer: Change
  private let archivedAnswer: @Sendable (_ root: String) async throws -> BridgeArchive
  private let deleteAnswer: Delete
  private let uploadAnswer: Transfer
  private let downloadAnswer: Transfer
  private let hostsAnswer: @Sendable (_ call: String) async throws -> Void
  private let namesAnswer: @Sendable (_ libraryID: UUID) async throws -> BridgeNames
  private let searchAnswer: @Sendable (_ libraryID: UUID, _ query: String) async throws -> BridgeSearchResult
  private let commentsAnswer: Comments
  private let onClose: @MainActor @Sendable () -> Void
  private(set) var closed = 0

  nonisolated init(catalog: @escaping @Sendable () async throws -> BridgeCatalog = { BridgeCatalog(sources: [], removableSources: [], locations: []) },
                   list: @escaping List = { _, _, _, _ in throw BridgeError("No listing expected.") },
                   stats: @escaping @Sendable (String, [String]) async throws -> [BridgeEntry] = { _, _ in throw BridgeError("No stat expected.") },
                   fetch: @escaping Fetch = { _, _, _, _, _ in throw BridgeError("No fetch expected.") },
                   preview: @escaping Preview = { _, _, _, _ in throw BridgeError("No preview expected.") },
                   change: @escaping Change = { _, _, _, _ in throw BridgeError("No change expected.") },
                   archived: @escaping @Sendable (String) async throws -> BridgeArchive = { _ in throw BridgeError("No archive expected.") },
                   delete: @escaping Delete = { _, _ in throw BridgeError("No delete expected.") },
                   upload: @escaping Transfer = { _, _, _ in throw BridgeError("No upload expected.") },
                   download: @escaping Transfer = { _, _, _ in throw BridgeError("No download expected.") },
                   hosts: @escaping @Sendable (String) async throws -> Void = { _ in },
                   names: @escaping @Sendable (UUID) async throws -> BridgeNames = { _ in throw BridgeError("No index expected.") },
                   search: @escaping @Sendable (UUID, String) async throws -> BridgeSearchResult = { _, _ in throw BridgeError("No search expected.") },
                   comments: @escaping Comments = { _, _, _, _ in throw BridgeError("No comments expected.") },
                   onClose: @escaping @MainActor @Sendable () -> Void = {}) {
    catalogAnswer = catalog; listAnswer = list; statsAnswer = stats; fetchAnswer = fetch; previewAnswer = preview
    changeAnswer = change; archivedAnswer = archived; deleteAnswer = delete; uploadAnswer = upload; downloadAnswer = download
    hostsAnswer = hosts; namesAnswer = names; searchAnswer = search; commentsAnswer = comments; self.onClose = onClose
  }

  /// A host that lists `entries` for any folder, each under that folder, and refuses everything else.
  nonisolated static func listing(_ entries: [BridgeEntry]) -> HostFixture {
    HostFixture(list: { _, _, _, _ in BridgeListing(id: UUID(), entries: entries) })
  }

  func catalog() async throws -> BridgeCatalog { try await catalogAnswer() }
  func list(sourceID: String, path: String, openLibrary: Bool, recheck: Bool) async throws -> BridgeListing {
    try await listAnswer(sourceID, path, openLibrary, recheck)
  }
  func documentStats(sourceID: String, root: String, paths: [String]) async throws -> [BridgeEntry] { try await statsAnswer(root, paths) }
  func fetch(listingID: UUID, name: String, path: String, into directory: URL,
             progress: @escaping @Sendable (Int64) -> Void) async throws -> URL {
    try await fetchAnswer(listingID, name, path, directory, progress)
  }
  func preview(listingID: UUID, name: String, path: String, pixels: Int, fingerprint: String?) async throws -> BridgeAssetResult {
    try await previewAnswer(listingID, path, pixels, fingerprint)
  }
  func change(_ change: BridgeChange, sourceID: String, root: String, listingID: UUID, name: String, path: String,
              recordID: UUID?) async throws -> UUID? {
    try await changeAnswer(change, listingID, path, recordID)
  }
  func archived(sourceID: String, root: String) async throws -> BridgeArchive { try await archivedAnswer(root) }
  func delete(sourceID: String, root: String, targets: [BridgeDeleteTarget]) async throws -> [BridgeDeleteOutcome] {
    try await deleteAnswer(root, targets)
  }
  func upload(_ file: URL, sourceID: String, folder: String, replacing: Bool,
              progress: @escaping @Sendable (Int64, Int64?) -> Void) async throws {
    try await uploadAnswer(folder, file, progress)
  }
  func download(sourceID: String, path: String, directory: Bool, to destination: URL,
                progress: @escaping @Sendable (Int64, Int64?) -> Void) async throws {
    try await downloadAnswer(path, destination, progress)
  }
  func addHost(name: String, sshHost: String) async throws -> BridgeSource {
    try await hostsAnswer("addHost")
    return BridgeSource(id: String(repeating: "d", count: 64), name: name.isEmpty ? sshHost : name)
  }
  func removeHost(sourceID: String) async throws { try await hostsAnswer("removeHost") }
  func recordOpen(sourceID: String, path: String) async throws { try await hostsAnswer("recordOpen") }
  func removeRecent(id: UUID) async throws { try await hostsAnswer("removeRecent") }
  func clearRecents() async throws { try await hostsAnswer("clearRecents") }
  func names(libraryID: UUID) async throws -> BridgeNames { try await namesAnswer(libraryID) }
  func search(libraryID: UUID, query: String) async throws -> BridgeSearchResult { try await searchAnswer(libraryID, query) }
  func comments(libraryID: UUID, document: String, text: String?, expected: String?) async throws -> BridgeComments {
    try await commentsAnswer(libraryID, document, text, expected)
  }
  func close() { closed += 1; onClose() }
}

extension FrameRemoteLink {
  /// A link whose every session is `host`.
  convenience init(host: HostFixture, progress: @escaping @Sendable (String, String?) -> Void = { _, _ in }) {
    self.init(connector: { _ in host }, progress: progress)
  }
}

extension BridgeCatalog {
  static func fixture(_ sources: [BridgeSource] = [], locations: [BridgeLocation] = [], removable: [String] = []) -> BridgeCatalog {
    BridgeCatalog(sources: sources, removableSources: removable, locations: locations)
  }
}
