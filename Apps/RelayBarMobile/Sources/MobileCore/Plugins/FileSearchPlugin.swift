import Composition
import Foundation
import PreviewSupport
import ReaderCore

package let fileSearchPlugin = PluginDescriptor(
  id: "file-search", title: "File Search", summary: "Find files and folders by name and search document text in Places.",
  symbol: "doc.text.magnifyingglass", isOnByDefault: true, group: .pages, position: 40)

extension Plugin {
  /// File Search: the host's files indexed by name and by the text every source in the realm gives
  /// (`ReaderKeys.SearchTextSources`), by its `search.files` node, which gives its own source, document text, before
  /// the index starts. While it is off, plain browsing.
  package static let fileSearch = Plugin(
    describedBy: fileSearchPlugin, declares: [
      .declare(MobileDeclarations.IndexesFiles.self, true, needs: "search.files"),
      .declare(ReaderDeclarations.SearchReads.self, MobileDocumentText.budget, needs: "search.files"),
    ],
    nodes: [
      .at(MobileSites.HostFiles.self) { place in
        guard let host = place.host else { return [] }
        let choices = place.choices
        return [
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

/// The text of documents on a host, for File Search: Markdown and plain text up to 2 MiB, read whole as UTF-8, or no
/// text when the file holds a zero byte or is not UTF-8. File Search's own source: its node gives it before the index starts, so a first search reads documents.
enum MobileDocumentText {
  /// The id its text is cached and saved under: the one document text had before File Search read sources, so text a
  /// build saved before is found without reading the document again.
  static let id = IndexedBody.source
  static let maximumBytes = Int64(PreviewLimits.companionBytes)
  /// What File Search reads of documents' text per host, as it read at build 44: the 2,000 newest documents, 32 MiB in
  /// all. It has first claim, so under Data Saver's one ceiling documents are read before any other source's files.
  static let budget = SearchReadBudget(
    source: id, title: fileSearchPlugin.title, noun: "documents", files: 2_000, bytes: 32 << 20, firstClaim: true)

  static func reads(_ file: SearchFile) -> Bool {
    file.file.isOnHost && !file.isArchived && file.file.size <= maximumBytes
      && SearchTextMatch.extensions.contains(file.fileExtension)
  }

  /// `own` runs each read as owned work of the feature that gave the source.
  static func source(
    own: @escaping @Sendable (@escaping @Sendable () async throws -> SearchTextResult?) async throws -> SearchTextResult?
  ) -> SearchTextSourceContribution {
    SearchTextSourceContribution(
      id: id, order: 0, reads: { reads($0) }, asks: .extensions(SearchTextMatch.extensions),
      read: { file, access in try await own { try await access.text(of: file.file).map { SearchTextResult(text: $0) } } })
  }
}
