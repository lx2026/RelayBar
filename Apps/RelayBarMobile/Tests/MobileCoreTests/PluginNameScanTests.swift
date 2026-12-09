import CompositionFixtures
import Foundation
import Testing

/// The repository's folders this scan reads, from this file's place.
private let repository = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
  .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
private let sources = repository.appending(path: "Apps/RelayBarMobile/Sources")
private let shared = repository.appending(path: "Packages/AppComposition/Sources")

/// Where the mobile app's sources name a plugin on purpose, each declaration with its reason.
private let allowed: [String: String] = [
  // Each plugin's own declarations: its descriptor, its id, and the data it owns.
  "MobileCore/CompositionTree.swift:notebookPlugin": "Notebook Preview's descriptor, from the shared one",
  "MobileCore/CompositionTree.swift:tablePlugin": "Table Preview's descriptor, from the shared one",
  "MobileCore/CompositionTree.swift:moreImagesPlugin": "More Image Formats' descriptor, from the shared one",
  "MobileCore/CompositionTree.swift:scriptsPlugin": "HTML Scripts' descriptor",
  "MobileCore/CompositionTree.swift:scriptsPlugin:\"html-scripts\"": "HTML Scripts' id",
  "MobileCore/CompositionTree.swift:favoritesPlugin": "Pinned Places' descriptor",
  "MobileCore/CompositionTree.swift:favoritesPlugin:\"favorites\"": "Pinned Places' id",
  "MobileCore/CompositionTree.swift:dataSaverPlugin": "Data Saver's descriptor",
  "MobileCore/CompositionTree.swift:dataSaverPlugin:\"data-saver\"": "Data Saver's id",
  "MobileCore/FilePlugins.swift:logPlugin": "Log Follow's descriptor",
  "MobileCore/FilePlugins.swift:logPlugin:\"log-follow\"": "Log Follow's id",
  "MobileCore/FilePlugins.swift:deletePlugin": "Delete with Undo's descriptor",
  "MobileCore/FilePlugins.swift:deletePlugin:\"delete-undo\"": "Delete with Undo's id",
  "MobileCore/FileSearch.swift:fileSearchPlugin": "File Search's descriptor",
  "MobileCore/FileSearch.swift:fileSearchPlugin:\"file-search\"": "File Search's id",
  "MobileCore/ServiceAddress.swift:localhostPlugin": "Localhost Compatibility's descriptor",
  "MobileCore/ServiceAddress.swift:localhostPlugin:\"localhost\"": "Localhost Compatibility's id",
  "MobileCore/ServiceAddress.swift:pinsPlugin": "Pinned Websites' descriptor",
  "MobileCore/ServiceAddress.swift:pinsPlugin:\"pinned-services\"": "Pinned Websites' id",
  "MobileCore/ServiceAddress.swift:labelsPlugin": "Website Labels' descriptor, from the shared one",
  "MobileCore/ServiceApproval.swift:networkPlugin": "The Host's Network's descriptor",
  "MobileCore/ServiceApproval.swift:networkPlugin:\"host-network\"": "The Host's Network's id",
  "MobileCore/Stores.swift:owner":
    "the plugin each kind of saved data belongs to (pinned places, pinned websites, labels, localhost, prompts, destinations), so the Plugins screen can forget it",
  "MobileCore/BuiltInKinds.swift:moreImages": "More Image Formats' kind addition, listed with the reader extensions",
  // The place the app lists the plugins it mounts: the plugins, the reader extensions, and the tree that places them.
  "MobileCore/CompositionTree.swift:plugins": "the plugins the app mounts",
  "MobileCore/CompositionTree.swift:tree": "the tree places each plugin's nodes from its choice and says what each declares",
  "MobileCore/CompositionTree.swift:tree:\"prompt-search\"": "the node id of Prompt Search's feature, in the tree",
  "MobileCore/CompositionTree.swift:tree:\"service-labels\"": "the node id of Website Labels' feature, in the tree",
  "MobileCore/BuiltInKinds.swift:extensions": "the reader extensions the app mounts, each with its plugin",
  "MobileCore/BuiltInKinds.swift:extensions:\"more-images\"": "More Image Formats' reader extension id",
  // Words that are also an id, used for something else.
  "MobileCore/CompositionTree.swift:init:\"file-search\"": "the name of the search index's cache folder",
  "MobileCore/Registries.swift:init:\"services\"": "the Websites start section's id",
  "MobileCore/ServiceAddress.swift:init:\"localhost\"": "the host name localhost",
  "MobileCore/ServiceAddress.swift:parse:\"localhost\"": "the host name localhost",
  "MobileCore/ServiceApproval.swift:eligible:\"localhost\"": "the host name localhost",
  "MobileCore/WebRoutePool.swift:offer:\"localhost\"": "the host name localhost",
  "MobileCore/WebRoutePool.swift:rule:\"localhost\"": "the host name localhost",
  "MobileCore/WebRoutePool.swift:token:\"localhost\"": "the host name localhost",
  "MobileUI/ServiceBrowser.swift:load:\"localhost\"": "the host name localhost",
  // Tools that are not the app: the screen gallery draws each picture with chosen plugins, and the web view check
  // turns on what it checks. Each sets a saved choice and reads none back.
  "MobileUI/MobileGallery.swift:render": "the screen gallery sets Data Saver and The Host's Network for its pictures",
  "MobileUI/MobileGallery.swift:screens": "the screen gallery draws The Host's Network's Plugins page",
  "WebViewCheck/main.swift:checkDestination": "the web view check turns on The Host's Network",
  "WebViewCheck/main.swift:url:\"localhost\"": "the host name localhost",
]

/// Reads that name a plugin and can only go at a later step, with the reason and the step. Must stay short.
private let later: [String: String] = [:]

@Test func outsideItsOwnDeclarationsTheListAndThePluginsScreensNoMobileCodeNamesAPlugin() throws {
  let names = try PluginNameScan.names(in: [sources, shared])
  #expect(names.ids.count > 15 && names.constants.count > 10)
  let hits = try PluginNameScan.hits(in: sources, names: names)
  let all = allowed.merging(later) { a, _ in a }
  let unexplained = PluginNameScan.unexplained(hits, allowed: all)
  #expect(unexplained.isEmpty, "A plugin named outside its own declarations:\n\(unexplained.joined(separator: "\n"))")
  #expect(PluginNameScan.unused(all, hits: hits).isEmpty, "Allowed but no longer named: \(PluginNameScan.unused(all, hits: hits))")
}

/// The scan finds a plugin named each way it looks for, so an empty result means none, not a pattern that matches
/// nothing.
@Test func theNameScanFindsEachWayAPluginIsNamed() throws {
  let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
  try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
  defer { try? FileManager.default.removeItem(at: folder) }
  try """
  struct Screen {
    func body() {
      if declarations.isActive(dataSaverPlugin) {}
      let more = KindAddition.moreImages.extensions
      let id = "table-preview"
      let form = PaperAppearance.plugin
    }
  }
  """.write(to: folder.appending(path: "Screen.swift"), atomically: true, encoding: .utf8)
  let names = try PluginNameScan.names(in: [sources, shared])
  let hits = try PluginNameScan.hits(in: folder, names: names)
  #expect(hits.map(\.line) == [3, 4, 5, 6], "\(hits)")
  #expect(Set(hits.map(\.place)) == ["Screen.swift:body", "Screen.swift:body:\"table-preview\""])
}
