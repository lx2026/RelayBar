import RemoteHostContracts
import Foundation
@testable import ReaderKit

// One small double for each part of RelayBar's contract, put together as one host by `HostDoubleSet`. A test supplies the answers it needs, one closure per call;
// a call it gave no answer for is refused, as RelayBar refuses a call it cannot serve.

@MainActor final class CatalogDouble {
  private let catalogAnswer: @Sendable () async throws -> HostCatalog
  private let hostsAnswer: @Sendable (_ call: String) async throws -> Void
  nonisolated init(catalog: @escaping @Sendable () async throws -> HostCatalog = { HostCatalog(sources: [], removableSources: [], locations: []) },
                   hosts: @escaping @Sendable (String) async throws -> Void = { _ in }) {
    catalogAnswer = catalog; hostsAnswer = hosts
  }
  func catalog() async throws(HostError) -> HostCatalog { try await HostError.across { try await catalogAnswer() } }
  func addHost(name: String, sshHost: String) async throws(HostError) -> HostSource {
    try await HostError.across {
      try await hostsAnswer("addHost")
      return HostSource(id: String(repeating: "d", count: 64), name: name.isEmpty ? sshHost : name)
    }
  }
  func removeHost(sourceID: String) async throws(HostError) { try await HostError.across { try await hostsAnswer("removeHost") } }
  func recordOpen(sourceID: String, path: String) async throws(HostError) { try await HostError.across { try await hostsAnswer("recordOpen") } }
  func removeRecent(id: UUID) async throws(HostError) { try await HostError.across { try await hostsAnswer("removeRecent") } }
  func clearRecents() async throws(HostError) { try await HostError.across { try await hostsAnswer("clearRecents") } }
}

@MainActor final class BrowsingDouble {
  typealias List = @Sendable (_ sourceID: String, _ path: String, _ openLibrary: Bool, _ recheck: Bool) async throws -> HostListing
  private let homeAnswer: @Sendable (_ sourceID: String) async throws -> String
  private let listAnswer: List
  private let statsAnswer: @Sendable (_ root: String, _ paths: [String]) async throws -> [HostEntry]
  nonisolated init(home: @escaping @Sendable (String) async throws -> String = { _ in throw HostError("No home folder expected.") },
                   list: @escaping List = { _, _, _, _ in throw HostError("No listing expected.") },
                   stats: @escaping @Sendable (String, [String]) async throws -> [HostEntry] = { _, _ in throw HostError("No stat expected.") }) {
    homeAnswer = home; listAnswer = list; statsAnswer = stats
  }
  /// Lists `entries` for any folder, each under that folder.
  nonisolated static func listing(_ entries: [HostEntry]) -> BrowsingDouble {
    BrowsingDouble(list: { _, _, _, _ in HostListing(id: UUID(), entries: entries) })
  }
  func home(sourceID: String) async throws(HostError) -> String { try await HostError.across { try await homeAnswer(sourceID) } }
  func list(sourceID: String, path: String, openLibrary: Bool, recheck: Bool) async throws(HostError) -> HostListing {
    try await HostError.across {
      try await listAnswer(sourceID, path, openLibrary, recheck)
    }
  }
  func documentStats(sourceID: String, root: String, paths: [String]) async throws(HostError) -> [HostEntry] { try await HostError.across { try await statsAnswer(root, paths) } }
}

@MainActor final class PreviewDouble {
  typealias Preview = @Sendable (_ listingID: UUID, _ path: String, _ pixels: Int, _ fingerprint: String?) async throws -> HostPreview
  private let previewAnswer: Preview
  nonisolated init(preview: @escaping Preview = { _, _, _, _ in throw HostError("No preview expected.") }) { previewAnswer = preview }
  func preview(listingID: UUID, name: String, path: String, pixels: Int, fingerprint: String?) async throws(HostError) -> HostPreview {
    try await HostError.across {
      try await previewAnswer(listingID, path, pixels, fingerprint)
    }
  }
}

@MainActor final class MutationDouble {
  typealias Change = @Sendable (_ change: HostChange, _ listingID: UUID, _ path: String, _ recordID: UUID?) async throws -> UUID?
  typealias Delete = @Sendable (_ root: String, _ targets: [HostDeleteTarget]) async throws -> [HostDeleteOutcome]
  private let changeAnswer: Change
  private let archivedAnswer: @Sendable (_ root: String) async throws -> HostArchive
  private let deleteAnswer: Delete
  nonisolated init(change: @escaping Change = { _, _, _, _ in throw HostError("No change expected.") },
                   archived: @escaping @Sendable (String) async throws -> HostArchive = { _ in throw HostError("No archive expected.") },
                   delete: @escaping Delete = { _, _ in throw HostError("No delete expected.") }) {
    changeAnswer = change; archivedAnswer = archived; deleteAnswer = delete
  }
  func change(_ change: HostChange, sourceID: String, root: String, listingID: UUID, name: String, path: String,
              recordID: UUID?) async throws(HostError) -> UUID? {
    try await HostError.across {
      try await changeAnswer(change, listingID, path, recordID)
    }
  }
  func archived(sourceID: String, root: String) async throws(HostError) -> HostArchive { try await HostError.across { try await archivedAnswer(root) } }
  func delete(sourceID: String, root: String, targets: [HostDeleteTarget]) async throws(HostError) -> [HostDeleteOutcome] {
    try await HostError.across {
      try await deleteAnswer(root, targets)
    }
  }
}

@MainActor final class TransferDouble {
  typealias Fetch = @Sendable (_ listingID: UUID, _ entry: String, _ path: String, _ directory: URL,
                               _ progress: @escaping @Sendable (Int64) -> Void) async throws -> URL
  typealias Transfer = @Sendable (_ path: String, _ local: URL, _ progress: @escaping @Sendable (Int64, Int64?) -> Void) async throws -> Void
  private let fetchAnswer: Fetch
  private let uploadAnswer: Transfer
  private let downloadAnswer: Transfer
  nonisolated init(fetch: @escaping Fetch = { _, _, _, _, _ in throw HostError("No fetch expected.") },
                   upload: @escaping Transfer = { _, _, _ in throw HostError("No upload expected.") },
                   download: @escaping Transfer = { _, _, _ in throw HostError("No download expected.") }) {
    fetchAnswer = fetch; uploadAnswer = upload; downloadAnswer = download
  }
  func fetch(listingID: UUID, name: String, path: String, into directory: URL,
             progress: @escaping @Sendable (Int64) -> Void) async throws(HostError) -> URL {
    try await HostError.across {
      try await fetchAnswer(listingID, name, path, directory, progress)
    }
  }
  func upload(_ file: URL, sourceID: String, folder: String, replacing: Bool,
              progress: @escaping @Sendable (Int64, Int64?) -> Void) async throws(HostError) {
    try await HostError.across {
      try await uploadAnswer(folder, file, progress)
    }
  }
  func download(sourceID: String, path: String, directory: Bool, to destination: URL,
                progress: @escaping @Sendable (Int64, Int64?) -> Void) async throws(HostError) {
    try await HostError.across {
      try await downloadAnswer(path, destination, progress)
    }
  }
}

@MainActor final class ReviewDouble {
  typealias Comments = @Sendable (_ libraryID: UUID, _ document: String, _ text: String?, _ expected: String?) async throws -> HostComments
  private let namesAnswer: @Sendable (_ libraryID: UUID) async throws -> HostNames
  private let searchAnswer: @Sendable (_ libraryID: UUID, _ query: String) async throws -> HostSearchResult
  private let commentsAnswer: Comments
  private let filesAnswer: @Sendable (_ libraryID: UUID) async throws -> HostSearchFiles
  private let readAnswer: @Sendable (_ libraryID: UUID, _ reads: [HostSearchRead]) async throws -> [HostSearchReadReply]
  /// A host whose search walk gives no files beyond its hits, unless `files` says otherwise.
  nonisolated init(names: @escaping @Sendable (UUID) async throws -> HostNames = { _ in throw HostError("No index expected.") },
                   search: @escaping @Sendable (UUID, String) async throws -> HostSearchResult = { _, _ in throw HostError("No search expected.") },
                   comments: @escaping Comments = { _, _, _, _ in throw HostError("No comments expected.") },
                   files: @escaping @Sendable (UUID) async throws -> HostSearchFiles = { _ in HostSearchFiles(folders: []) },
                   read: @escaping @Sendable (UUID, [HostSearchRead]) async throws -> [HostSearchReadReply] = { _, _ in
                     throw HostError("No search read expected.") }) {
    namesAnswer = names; searchAnswer = search; commentsAnswer = comments; filesAnswer = files; readAnswer = read
  }
  func searchFiles(libraryID: UUID) async throws(HostError) -> HostSearchFiles {
    try await HostError.across { try await filesAnswer(libraryID) }
  }
  func searchRead(libraryID: UUID, reads: [HostSearchRead]) async throws(HostError) -> [HostSearchReadReply] {
    try await HostError.across { try await readAnswer(libraryID, reads) }
  }
  func names(libraryID: UUID) async throws(HostError) -> HostNames { try await HostError.across { try await namesAnswer(libraryID) } }
  func search(libraryID: UUID, query: String) async throws(HostError) -> HostSearchResult { try await HostError.across { try await searchAnswer(libraryID, query) } }
  func comments(libraryID: UUID, document: String, text: String?, expected: String?) async throws(HostError) -> HostComments {
    try await HostError.across {
      try await commentsAnswer(libraryID, document, text, expected)
    }
  }
}

/// A host made of the given doubles; any part not given refuses every call.
@MainActor final class HostDoubleSet: RemoteFilesServing {
  let catalogs: CatalogDouble, browsing: BrowsingDouble, previews: PreviewDouble
  let mutations: MutationDouble, transfers: TransferDouble, review: ReviewDouble
  nonisolated init(catalog: CatalogDouble = CatalogDouble(), browsing: BrowsingDouble = BrowsingDouble(),
                   previews: PreviewDouble = PreviewDouble(), mutations: MutationDouble = MutationDouble(),
                   transfers: TransferDouble = TransferDouble(), review: ReviewDouble = ReviewDouble()) {
    catalogs = catalog; self.browsing = browsing; self.previews = previews
    self.mutations = mutations; self.transfers = transfers; self.review = review
  }
  func catalog() async throws(HostError) -> HostCatalog { try await catalogs.catalog() }
  func connectHost(_ target: HostTarget, folder: String?) async throws(HostError) -> (HostLocation, HostListing) {
    throw HostError("Connection unavailable")
  }
  func addHost(name: String, sshHost: String) async throws(HostError) -> HostSource { try await catalogs.addHost(name: name, sshHost: sshHost) }
  func removeHost(sourceID: String) async throws(HostError) { try await catalogs.removeHost(sourceID: sourceID) }
  func recordOpen(sourceID: String, path: String) async throws(HostError) { try await catalogs.recordOpen(sourceID: sourceID, path: path) }
  func removeRecent(id: UUID) async throws(HostError) { try await catalogs.removeRecent(id: id) }
  func clearRecents() async throws(HostError) { try await catalogs.clearRecents() }
  func home(sourceID: String) async throws(HostError) -> String { try await browsing.home(sourceID: sourceID) }
  func list(sourceID: String, path: String, openLibrary: Bool, recheck: Bool) async throws(HostError) -> HostListing {
    try await browsing.list(sourceID: sourceID, path: path, openLibrary: openLibrary, recheck: recheck)
  }
  func documentStats(sourceID: String, root: String, paths: [String]) async throws(HostError) -> [HostEntry] {
    try await browsing.documentStats(sourceID: sourceID, root: root, paths: paths)
  }
  func preview(listingID: UUID, name: String, path: String, pixels: Int, fingerprint: String?) async throws(HostError) -> HostPreview {
    try await previews.preview(listingID: listingID, name: name, path: path, pixels: pixels, fingerprint: fingerprint)
  }
  func change(_ change: HostChange, sourceID: String, root: String, listingID: UUID, name: String, path: String,
              recordID: UUID?) async throws(HostError) -> UUID? {
    try await mutations.change(change, sourceID: sourceID, root: root, listingID: listingID, name: name, path: path, recordID: recordID)
  }
  func archived(sourceID: String, root: String) async throws(HostError) -> HostArchive { try await mutations.archived(sourceID: sourceID, root: root) }
  func delete(sourceID: String, root: String, targets: [HostDeleteTarget]) async throws(HostError) -> [HostDeleteOutcome] {
    try await mutations.delete(sourceID: sourceID, root: root, targets: targets)
  }
  func fetch(listingID: UUID, name: String, path: String, into directory: URL,
             progress: @escaping @Sendable (Int64) -> Void) async throws(HostError) -> URL {
    try await transfers.fetch(listingID: listingID, name: name, path: path, into: directory, progress: progress)
  }
  func upload(_ file: URL, sourceID: String, folder: String, replacing: Bool,
              progress: @escaping @Sendable (Int64, Int64?) -> Void) async throws(HostError) {
    try await transfers.upload(file, sourceID: sourceID, folder: folder, replacing: replacing, progress: progress)
  }
  func download(sourceID: String, path: String, directory: Bool, to destination: URL,
                progress: @escaping @Sendable (Int64, Int64?) -> Void) async throws(HostError) {
    try await transfers.download(sourceID: sourceID, path: path, directory: directory, to: destination, progress: progress)
  }
  func names(libraryID: UUID) async throws(HostError) -> HostNames { try await review.names(libraryID: libraryID) }
  func search(libraryID: UUID, query: String) async throws(HostError) -> HostSearchResult { try await review.search(libraryID: libraryID, query: query) }
  func searchFiles(libraryID: UUID) async throws(HostError) -> HostSearchFiles { try await review.searchFiles(libraryID: libraryID) }
  func searchRead(libraryID: UUID, reads: [HostSearchRead]) async throws(HostError) -> [HostSearchReadReply] {
    try await review.searchRead(libraryID: libraryID, reads: reads)
  }
  func comments(libraryID: UUID, document: String, text: String?, expected: String?) async throws(HostError) -> HostComments {
    try await review.comments(libraryID: libraryID, document: document, text: text, expected: expected)
  }
}

extension HostCatalog {
  static func fixture(_ sources: [HostSource] = [], locations: [HostLocation] = [], removable: [String] = []) -> HostCatalog {
    HostCatalog(sources: sources, removableSources: removable, locations: locations)
  }
}
