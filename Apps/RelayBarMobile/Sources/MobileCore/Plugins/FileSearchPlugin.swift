import Composition

package let fileSearchPlugin = PluginDescriptor(
  id: "file-search", title: "File Search", summary: "Find files and folders by name and search document text in Places.",
  symbol: "doc.text.magnifyingglass", isOnByDefault: true, group: .pages, position: 40)

extension Plugin {
  /// File Search: the host's files indexed by name and by the text every source in the realm gives
  /// (`ReaderKeys.SearchTextSources`), by its `search.files` node; its own source, document text, by its
  /// `search.documents` node. While it is off, plain browsing.
  package static let fileSearch = Plugin(
    describedBy: fileSearchPlugin, declares: [.declare(MobileDeclarations.IndexesFiles.self, true, needs: "search.files")],
    nodes: [
      .at(MobileSites.HostFiles.self) { place in
        guard let host = place.host else { return [] }
        let choices = place.choices
        return [
          FeatureNode("search.documents") { DocumentTextFeature() },
          FeatureNode("search.files") {
            SearchFilesFeature(
              profile: host, directory: place.searchDirectory, home: choices.homeFolders?[host.id],
              places: choices.places(for: host.id).filter { $0.directory == true }.map(\.path), pins: place.pins,
              kinds: place.kinds)
          }
        ]
      } fallback: { _ in
        [FeatureNode("browse.files") { PlainFilesFeature() }]
      }
    ])
}
