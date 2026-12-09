import Combine
import CryptoKit
import RemoteHostContracts
import Composition
import Foundation
import ObjectiveC
import ReaderCore
@testable import ReaderKit

private var pluginChoicesKey: UInt8 = 0
private var testHostKey: UInt8 = 0

/// Owns a runtime for a reader built on its own, as RelayBar owns the one the reader runs in. The reader sets its own
/// subtree at the root; RelayBar's side of a remote session is a plugin of the list it is given (`HostOffer.plugin`),
/// placed by the reader's tree beside the session, as in the app.
@MainActor
final class ReaderTestHost {
  let runtime = FeatureRuntime()
  weak var reader: ReaderComposition?

  /// The reader's plugins RelayBar mounts, in the order of its list: the reader part of `RelayBarComposition.plugins`,
  /// which this test target cannot see, kept the same by hand.
  nonisolated static let plugins: [Plugin] = [
    .images, .video, .pages, .pdf, .moreImageFormats, .notebookPreview, .tablePreview, .promptSearch, .comments,
  ]
}

extension ReaderComposition {
  /// A reader in a runtime of its own, with plugin choices of its own that `setPlugin` changes. The host lives as long
  /// as the reader does. `host` or `offer` is RelayBar's side; `remoteSession` stands in for the reader's own session
  /// instead. The reader's subtree sits at the root here, so tests name features by the ids the reader gives them.
  convenience init(plugins: [Plugin] = ReaderTestHost.plugins, host remote: RemoteHost? = nil, offer: HostOffer? = nil,
                   preferences: ReaderPreferences? = nil, preferencesURL: URL? = nil,
                   fileFeatures: ReaderFileFeatures? = nil, mediaFeatures: ReaderMediaFeatures? = nil,
                   libraryFeatures: ReaderLibraryFeatures? = nil, remoteSession: SessionDoubles? = nil,
                   additionalFeatures: [FeatureNode] = []) {
    let host = ReaderTestHost()
    let choices = CurrentValueSubject<PluginChoices, Never>(PluginChoices())
    let offer = offer ?? remote.map(HostOffer.init)
    self.init(runtime: host.runtime, at: nil, plugins: plugins + (offer.map { [$0.plugin] } ?? []),
              preferences: preferences, preferencesURL: preferencesURL, pluginChoices: choices.eraseToAnyPublisher(),
              fileFeatures: fileFeatures, mediaFeatures: mediaFeatures, libraryFeatures: libraryFeatures,
              additionalFeatures: additionalFeatures)
    sessionFixture = remoteSession?.node
    offer?.reader = self
    host.reader = self
    objc_setAssociatedObject(self, &pluginChoicesKey, choices, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
    objc_setAssociatedObject(self, &testHostKey, host, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
  }

  /// The app's plugin choices as this test reader reads them.
  var testPluginChoices: CurrentValueSubject<PluginChoices, Never>? {
    objc_getAssociatedObject(self, &pluginChoicesKey) as? CurrentValueSubject<PluginChoices, Never>
  }
}

extension LibraryStore {
  /// A store over a reader in a runtime of its own.
  convenience init(defaults: UserDefaults = .standard, scanner: Scanner? = nil) {
    self.init(defaults: defaults, scanner: scanner, previews: ReaderComposition())
  }
}

extension ReaderComposition {
  /// The session as the tests call it: through the link, each call owned by the session's feature.
  var client: ReaderRemoteLink { link }
}

extension ReaderRemoteLink {
  /// The session's other capabilities, for tests: each call is owned by the access feature, as a document's reads are.
  private func session<Key: ServiceKey, Result>(_ key: Key.Type,
                                                 _ body: @escaping @MainActor (Key.Value) async throws -> Result) async throws -> Result {
    try await use { _ in
      guard let value = self.runtime?.service(key) else { throw HostError(self.message, reason: .ended) }
      return try await body(value)
    }
  }
  func catalog() async throws -> HostCatalog {
    if runtime?.service(ReaderServices.RemoteAccess.self) == nil { try await connect() }
    return try await use { try await $0.library.catalog() }
  }
  func list(source: HostSource, path: String) async throws -> ScanResult { try await use { try await $0.library.list(source: source, path: path) } }
  func home(_ source: HostSource) async throws -> String { try await use { try await $0.library.home(source) } }
  func recheckHelper(_ source: HostSource) async { try? await use { await $0.library.recheckHelper(source) } }
  func resolve(_ photo: PhotoItem, includeCompanions: Bool, allowVideo: Bool, priority: Int) async throws -> PhotoItem {
    if photo.remote == nil { return photo }
    return try await use {
      try await $0.files.resolve(photo, includeCompanions: includeCompanions, allowVideo: allowVideo, priority: priority)
    }
  }
  func preview(_ photo: PhotoItem, pixels: Int, priority: Int = 0) async throws -> HostPreview {
    try await session(ReaderServices.SessionPreviews.self) { try await $0.preview(photo, pixels: pixels, priority: priority) }
  }
  func mutate(_ photo: PhotoItem, _ change: HostChange, root: String) async throws -> UUID? {
    try await session(ReaderServices.SessionActions.self) { try await $0.mutate(photo, change, root: root) }
  }
  func delete(_ photos: [PhotoItem], root: String) async -> [FileActionFailure] {
    do { return try await session(ReaderServices.SessionActions.self) { await $0.delete(photos, root: root) } }
    catch { return photos.map { FileActionFailure(photo: $0, reason: error.localizedDescription) } }
  }
}

extension HostLocation {
  /// A remembered folder named by a word in a test: the same word always gives the same id.
  init(id name: String, source: HostSource, path: String) {
    self.init(id: UUID.named(name), source: source, path: path)
  }
}

extension UUID {
  /// The id a test names by a word, the same on every call.
  static func named(_ name: String) -> UUID {
    let bytes = Array(SHA256.hash(data: Data(name.utf8)))
    return UUID(uuid: (bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
                       bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]))
  }
}
