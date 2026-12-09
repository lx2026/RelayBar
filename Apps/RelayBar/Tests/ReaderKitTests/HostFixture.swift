import RemoteHostContracts
import Foundation
@testable import ReaderKit

/// A remote file host whose answers a test supplies, one closure per call. A call the test gave no answer for is
/// refused, as RelayBar refuses a call it cannot serve.
@MainActor final class HostFixture: RemoteFileHost {
  typealias List = @Sendable (_ sourceID: String, _ path: String, _ openLibrary: Bool, _ recheck: Bool) async throws -> HostListing
  typealias Fetch = @Sendable (_ listingID: UUID, _ entry: String, _ path: String, _ directory: URL,
                               _ progress: @escaping @Sendable (Int64) -> Void) async throws -> URL
  typealias Preview = @Sendable (_ listingID: UUID, _ path: String, _ pixels: Int, _ fingerprint: String?) async throws -> HostAssetResult
  typealias Change = @Sendable (_ change: HostChange, _ listingID: UUID, _ path: String, _ recordID: UUID?) async throws -> UUID?
  typealias Delete = @Sendable (_ root: String, _ targets: [HostDeleteTarget]) async throws -> [HostDeleteOutcome]
  typealias Transfer = @Sendable (_ path: String, _ local: URL, _ progress: @escaping @Sendable (Int64, Int64?) -> Void) async throws -> Void
  typealias Comments = @Sendable (_ libraryID: UUID, _ document: String, _ text: String?, _ expected: String?) async throws -> HostComments

  private let catalogAnswer: @Sendable () async throws -> HostCatalog
  private let homeAnswer: @Sendable (_ sourceID: String) async throws -> String
  private let listAnswer: List
  private let statsAnswer: @Sendable (_ root: String, _ paths: [String]) async throws -> [HostEntry]
  private let fetchAnswer: Fetch
  private let previewAnswer: Preview
  private let changeAnswer: Change
  private let archivedAnswer: @Sendable (_ root: String) async throws -> HostArchive
  private let deleteAnswer: Delete
  private let uploadAnswer: Transfer
  private let downloadAnswer: Transfer
  private let hostsAnswer: @Sendable (_ call: String) async throws -> Void
  private let namesAnswer: @Sendable (_ libraryID: UUID) async throws -> HostNames
  private let searchAnswer: @Sendable (_ libraryID: UUID, _ query: String) async throws -> HostSearchResult
  private let commentsAnswer: Comments
  private let onClose: @MainActor @Sendable () -> Void
  private(set) var closed = 0

  nonisolated init(catalog: @escaping @Sendable () async throws -> HostCatalog = { HostCatalog(sources: [], removableSources: [], locations: []) },
                   home: @escaping @Sendable (String) async throws -> String = { _ in throw HostError("No home folder expected.") },
                   list: @escaping List = { _, _, _, _ in throw HostError("No listing expected.") },
                   stats: @escaping @Sendable (String, [String]) async throws -> [HostEntry] = { _, _ in throw HostError("No stat expected.") },
                   fetch: @escaping Fetch = { _, _, _, _, _ in throw HostError("No fetch expected.") },
                   preview: @escaping Preview = { _, _, _, _ in throw HostError("No preview expected.") },
                   change: @escaping Change = { _, _, _, _ in throw HostError("No change expected.") },
                   archived: @escaping @Sendable (String) async throws -> HostArchive = { _ in throw HostError("No archive expected.") },
                   delete: @escaping Delete = { _, _ in throw HostError("No delete expected.") },
                   upload: @escaping Transfer = { _, _, _ in throw HostError("No upload expected.") },
                   download: @escaping Transfer = { _, _, _ in throw HostError("No download expected.") },
                   hosts: @escaping @Sendable (String) async throws -> Void = { _ in },
                   names: @escaping @Sendable (UUID) async throws -> HostNames = { _ in throw HostError("No index expected.") },
                   search: @escaping @Sendable (UUID, String) async throws -> HostSearchResult = { _, _ in throw HostError("No search expected.") },
                   comments: @escaping Comments = { _, _, _, _ in throw HostError("No comments expected.") },
                   onClose: @escaping @MainActor @Sendable () -> Void = {}) {
    catalogAnswer = catalog; homeAnswer = home; listAnswer = list; statsAnswer = stats; fetchAnswer = fetch; previewAnswer = preview
    changeAnswer = change; archivedAnswer = archived; deleteAnswer = delete; uploadAnswer = upload; downloadAnswer = download
    hostsAnswer = hosts; namesAnswer = names; searchAnswer = search; commentsAnswer = comments; self.onClose = onClose
  }

  /// A host that lists `entries` for any folder, each under that folder, and refuses everything else.
  nonisolated static func listing(_ entries: [HostEntry]) -> HostFixture {
    HostFixture(list: { _, _, _, _ in HostListing(id: UUID(), entries: entries) })
  }

  func catalog() async throws -> HostCatalog { try await catalogAnswer() }
  func home(sourceID: String) async throws -> String { try await homeAnswer(sourceID) }
  func list(sourceID: String, path: String, openLibrary: Bool, recheck: Bool) async throws -> HostListing {
    try await listAnswer(sourceID, path, openLibrary, recheck)
  }
  func documentStats(sourceID: String, root: String, paths: [String]) async throws -> [HostEntry] { try await statsAnswer(root, paths) }
  func fetch(listingID: UUID, name: String, path: String, into directory: URL,
             progress: @escaping @Sendable (Int64) -> Void) async throws -> URL {
    try await fetchAnswer(listingID, name, path, directory, progress)
  }
  func preview(listingID: UUID, name: String, path: String, pixels: Int, fingerprint: String?) async throws -> HostAssetResult {
    try await previewAnswer(listingID, path, pixels, fingerprint)
  }
  func change(_ change: HostChange, sourceID: String, root: String, listingID: UUID, name: String, path: String,
              recordID: UUID?) async throws -> UUID? {
    try await changeAnswer(change, listingID, path, recordID)
  }
  func archived(sourceID: String, root: String) async throws -> HostArchive { try await archivedAnswer(root) }
  func delete(sourceID: String, root: String, targets: [HostDeleteTarget]) async throws -> [HostDeleteOutcome] {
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
  func addHost(name: String, sshHost: String) async throws -> HostSource {
    try await hostsAnswer("addHost")
    return HostSource(id: String(repeating: "d", count: 64), name: name.isEmpty ? sshHost : name)
  }
  func removeHost(sourceID: String) async throws { try await hostsAnswer("removeHost") }
  func recordOpen(sourceID: String, path: String) async throws { try await hostsAnswer("recordOpen") }
  func removeRecent(id: UUID) async throws { try await hostsAnswer("removeRecent") }
  func clearRecents() async throws { try await hostsAnswer("clearRecents") }
  func names(libraryID: UUID) async throws -> HostNames { try await namesAnswer(libraryID) }
  func search(libraryID: UUID, query: String) async throws -> HostSearchResult { try await searchAnswer(libraryID, query) }
  func comments(libraryID: UUID, document: String, text: String?, expected: String?) async throws -> HostComments {
    try await commentsAnswer(libraryID, document, text, expected)
  }
  func close() { closed += 1; onClose() }
}

extension ReaderRemoteLink {
  /// A link whose every session is `host`.
  convenience init(host: HostFixture, progress: @escaping @Sendable (String, String?) -> Void = { _, _ in }) {
    self.init(connector: { _ in host }, progress: progress)
  }
}

extension HostCatalog {
  static func fixture(_ sources: [HostSource] = [], locations: [HostLocation] = [], removable: [String] = []) -> HostCatalog {
    HostCatalog(sources: sources, removableSources: removable, locations: locations)
  }
}
