import Composition
import Foundation
@testable import FrameKit

/// Owns a runtime for a reader built on its own, as RelayBar owns the one the reader runs in. The reader's subtree sits
/// at the root here, so tests name features by the ids the reader gives them.
@MainActor
final class ReaderTestHost {
  let runtime = FeatureRuntime()
  weak var reader: FrameComposition?

  func apply() throws { try runtime.set(reader?.features() ?? []) }
}

extension FrameComposition {
  /// A reader in a runtime of its own. The host lives as long as the reader does.
  convenience init(link: FrameRemoteLink? = nil, preferencesURL: URL? = nil, connectAutomatically: Bool = false,
                   fileFeatures: FrameFileFeatures? = nil, mediaFeatures: FrameMediaFeatures? = nil,
                   libraryFeatures: FrameLibraryFeatures? = nil, remoteSession: FixedRemoteSession? = nil,
                   additionalFeatures: [FeatureNode] = []) {
    let host = ReaderTestHost()
    self.init(mount: FrameFeatureMount(runtime: host.runtime, path: nil, apply: { try host.apply() }), link: link,
              preferencesURL: preferencesURL, connectAutomatically: connectAutomatically, fileFeatures: fileFeatures,
              mediaFeatures: mediaFeatures, libraryFeatures: libraryFeatures, remoteSession: remoteSession,
              additionalFeatures: additionalFeatures)
    host.reader = self
  }
}

extension LibraryStore {
  /// A store over a reader in a runtime of its own.
  convenience init(defaults: UserDefaults = .standard, scanner: Scanner? = nil) {
    self.init(defaults: defaults, scanner: scanner, previews: FrameComposition())
  }
}
