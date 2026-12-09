import Combine
import Composition
import Foundation
import ObjectiveC
import ReaderCore
@testable import ReaderKit

private var pluginChoicesKey: UInt8 = 0

extension ReaderComposition {
  /// A reader in a runtime of its own, with plugin choices of its own that `setPlugin` changes.
  convenience init(plugins: [ReaderPlugin] = BuiltInKinds.plugins, link: ReaderRemoteLink? = nil, preferences: ReaderPreferences? = nil, preferencesURL: URL? = nil,
                   fileFeatures: ReaderFileFeatures? = nil, mediaFeatures: ReaderMediaFeatures? = nil,
                   libraryFeatures: ReaderLibraryFeatures? = nil, remoteSession: FixedRemoteSession? = nil,
                   additionalFeatures: [FeatureNode] = []) {
    // The reader's subtree sits at the root here, so tests name features by the ids the reader gives them.
    let choices = CurrentValueSubject<PluginChoices, Never>(PluginChoices())
    self.init(runtime: FeatureRuntime(), at: nil, plugins: plugins, link: link,
              preferences: preferences, preferencesURL: preferencesURL, pluginChoices: choices.eraseToAnyPublisher(),
              fileFeatures: fileFeatures, mediaFeatures: mediaFeatures, libraryFeatures: libraryFeatures,
              remoteSession: remoteSession, additionalFeatures: additionalFeatures)
    objc_setAssociatedObject(self, &pluginChoicesKey, choices, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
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
