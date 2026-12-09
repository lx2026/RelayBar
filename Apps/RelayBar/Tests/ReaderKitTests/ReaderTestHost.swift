import Composition
import Foundation
import ReaderCore
@testable import ReaderKit

/// Owns a runtime for a reader built on its own, as RelayBar owns the one the reader runs in. The reader's subtree sits
/// at the root here, so tests name features by the ids the reader gives them.
@MainActor
final class ReaderTestHost {
  let runtime = FeatureRuntime()
  weak var reader: ReaderComposition?

  func apply() throws { try runtime.set(reader?.features() ?? []) }
}

extension ReaderComposition {
  /// A reader in a runtime of its own. The host lives as long as the reader does.
  convenience init(plugins: [ReaderPlugin] = BuiltInKinds.plugins, link: ReaderRemoteLink? = nil, settings: ReaderSettings? = nil, preferencesURL: URL? = nil,
                   fileFeatures: ReaderFileFeatures? = nil, mediaFeatures: ReaderMediaFeatures? = nil,
                   libraryFeatures: ReaderLibraryFeatures? = nil, remoteSession: FixedRemoteSession? = nil,
                   additionalFeatures: [FeatureNode] = []) {
    let host = ReaderTestHost()
    self.init(mount: ReaderFeatureMount(runtime: host.runtime, path: nil, apply: { try host.apply() }), plugins: plugins, link: link,
              settings: settings, preferencesURL: preferencesURL, fileFeatures: fileFeatures,
              mediaFeatures: mediaFeatures, libraryFeatures: libraryFeatures, remoteSession: remoteSession,
              additionalFeatures: additionalFeatures)
    host.reader = self
  }
}

extension LibraryStore {
  /// A store over a reader in a runtime of its own.
  convenience init(defaults: UserDefaults = .standard, scanner: Scanner? = nil) {
    self.init(defaults: defaults, scanner: scanner, previews: ReaderComposition())
  }
}
