import Composition
import Foundation
import ReaderCore
@testable import ReaderKit

extension ReaderComposition {
  /// A reader in a runtime of its own.
  convenience init(plugins: [ReaderPlugin] = BuiltInKinds.plugins, link: ReaderRemoteLink? = nil, settings: ReaderSettings? = nil, preferencesURL: URL? = nil,
                   fileFeatures: ReaderFileFeatures? = nil, mediaFeatures: ReaderMediaFeatures? = nil,
                   libraryFeatures: ReaderLibraryFeatures? = nil, remoteSession: FixedRemoteSession? = nil,
                   additionalFeatures: [FeatureNode] = []) {
    // The reader's subtree sits at the root here, so tests name features by the ids the reader gives them.
    self.init(runtime: FeatureRuntime(), at: nil, plugins: plugins, link: link,
              settings: settings, preferencesURL: preferencesURL, fileFeatures: fileFeatures,
              mediaFeatures: mediaFeatures, libraryFeatures: libraryFeatures, remoteSession: remoteSession,
              additionalFeatures: additionalFeatures)
  }
}

extension LibraryStore {
  /// A store over a reader in a runtime of its own.
  convenience init(defaults: UserDefaults = .standard, scanner: Scanner? = nil) {
    self.init(defaults: defaults, scanner: scanner, previews: ReaderComposition())
  }
}
