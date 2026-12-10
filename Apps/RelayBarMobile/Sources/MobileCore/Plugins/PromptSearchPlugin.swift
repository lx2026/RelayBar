import Composition
import Foundation
import PreviewSupport
import ReaderCore

/// The prompt text kept for a host's opened images, by path.
package enum PromptSearchSettings: PluginSettingsKey {
  package static let owner = PreviewPlugins.promptSearch.id
  package static let defaultValue: [String: String] = [:]
}

extension Plugin {
  /// Prompt Search on mobile: the shared plugin, whose `prompt-search` node gives File Search each image's companions'
  /// text on the host as RelayBar's library search reads it, with mobile's own node beside it that keeps an opened
  /// image's prompt text, which `prompt:` in Go to finds.
  package static let promptSearch = SharedPlugins.promptSearch.adding(
    declares: [.declare(PluginEffect.self, "Finds opened images with prompt: in Go to", needs: "prompt-search.places")],
    settings: [PromptSearchSettings.self], nodes: [
      .at(MobileSites.HostLocations.self) { place in
        guard let host = place.host else { return [] }
        return [FeatureNode("prompt-search.places") { PromptSearchFeature(host: host.id, preferences: place.preferences) }]
      }
    ])
}

/// Prompt Search's `prompt:` places on mobile: an opened image's prompt text is kept per host, and Go to finds it.
struct PromptSearchFeature: Feature {
  /// An image's prompt text is kept for search when it is read; no other file has one. The text is `PromptText`'s,
  /// the same RelayBar's library search reads: the image's companions' text, then a PNG's text chunks.
  static func recordsPrompt(_ doc: ReadDocument) -> Bool {
    switch doc.viewer { case .image: true; case .page, .video, .pdf: false }
  }
  /// How much of each part is kept per image.
  static let keptCharacters = 4096
  /// The text `prompt:` matches for an opened image: the parsed prompt first, kept as build 44 kept it (its first 4,096
  /// characters), so every image build 44 found is still found however long the companions or a ComfyUI graph are;
  /// then the wider text RelayBar's search reads, within the same bound. Nil when the image has neither.
  static func kept(_ doc: ReadDocument) -> String? {
    let parsed = doc.imagePrompt.map { String($0.prefix(keptCharacters)) }
    let wider = doc.promptText.flatMap { $0.isEmpty ? nil : String($0.prefix(keptCharacters)) }
    let parts = [parsed, wider].compactMap { $0 }
    return parts.isEmpty ? nil : parts.joined(separator: "\n")
  }
  let host: UUID
  @Constant var preferences: PreferenceStore<Preferences>
  @Contribute(Locations.self) var locations
  @Contribute(DocumentObservers.self) var observers
  func run(_ context: FeatureContext) async throws {
    try observers.add(
      .init(id: "image-prompt") { doc, preferences in
        guard Self.recordsPrompt(doc) else { return }
        var prompts = preferences.prompts ?? [:]
        prompts[host, default: [:]][doc.path] = Self.kept(doc)
        preferences.prompts = prompts
      })
    let preferences = preferences
    try locations.add(
      .init(
        id: "prompt",
        all: { input in
          guard input.hasPrefix("prompt:"), let entries = preferences.value.prompts?[host] else {
            return []
          }
          let query = input.dropFirst(7).trimmingCharacters(in: .whitespaces)
          guard !query.isEmpty else { return [] }
          return entries.keys.sorted().filter {
            entries[$0]?.localizedCaseInsensitiveContains(query) == true
          }.map(Location.path)
        }), order: LocationOrder.prompt)
  }
}
