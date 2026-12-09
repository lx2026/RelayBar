import Composition
import PreviewSupport
import ReaderCore

/// The prompt text kept for a host's opened images, by path.
package enum PromptSearchSettings: PluginSettingsKey {
  package static let owner = PreviewPlugins.promptSearch.id
  package static let defaultValue: [String: String] = [:]
}

extension Plugin {
  /// Prompt Search on mobile: the shared definition, with the node that gives File Search each image's companions' text
  /// on the host (ReaderCore's `PromptText.hostSource`, as RelayBar's library search reads on a host) and keeps an
  /// opened image's prompt text, which `prompt:` in Go to finds.
  package static let promptSearch = SharedPlugins.promptSearch.adding(settings: [PromptSearchSettings.self], nodes: [
    .at(MobileSites.HostLocations.self) { place in
      guard let host = place.host else { return [] }
      return [FeatureNode("prompt-search") { PromptSearchFeature(host: host.id, preferences: place.preferences, kinds: place.kinds) }]
    }
  ])
}
