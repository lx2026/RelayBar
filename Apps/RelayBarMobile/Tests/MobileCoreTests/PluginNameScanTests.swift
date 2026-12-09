import Composition
import CompositionFixtures
import Foundation
import Testing

@testable import MobileCore

/// The repository's folders this scan reads, from this file's place.
private let repository = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
  .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
private let sources = repository.appending(path: "Apps/RelayBarMobile/Sources")
private let shared = repository.appending(path: "Packages/AppComposition/Sources")
/// The app's own files beside its sources: its property list.
private let app = repository.appending(path: "Apps/RelayBarMobile/App")

/// Where the mobile app's sources name a plugin on purpose, each declaration with its reason. A key is the file and the
/// exact declaration, `Type.member`, whose extent the scan finds by its braces; a literal adds its text.
private let allowed: [String: String] = [
  // Each plugin's own declarations, in its own file: its descriptor, its id and title, and the plugin value that
  // gives its nodes and what it declares.
  "MobileCore/CompositionTree.swift:notebookPlugin": "Notebook Preview's descriptor, from the shared one",
  "MobileCore/CompositionTree.swift:tablePlugin": "Table Preview's descriptor, from the shared one",
  "MobileCore/CompositionTree.swift:moreImagesPlugin": "More Image Formats' descriptor, from the shared one",
  "MobileCore/CompositionTree.swift:MobilePlugin.moreImages": "More Image Formats' plugin value",
  "MobileCore/CompositionTree.swift:MobilePlugin.preview": "the preview plugins' values, from their shared descriptors",
  "MobileCore/HTMLPreview.swift:scriptsPlugin": "HTML Scripts' descriptor",
  "MobileCore/HTMLPreview.swift:scriptsPlugin:\"html-scripts\"": "HTML Scripts' id",
  "MobileCore/HTMLPreview.swift:scriptsPlugin:\"HTML Scripts\"": "HTML Scripts' title",
  "MobileCore/HTMLPreview.swift:MobilePlugin.htmlScripts": "HTML Scripts' plugin value",
  "MobileCore/Registries.swift:favoritesPlugin": "Pinned Places' descriptor",
  "MobileCore/Registries.swift:favoritesPlugin:\"favorites\"": "Pinned Places' id",
  "MobileCore/Registries.swift:favoritesPlugin:\"Pinned Places\"": "Pinned Places' title",
  "MobileCore/Registries.swift:MobilePlugin.pinnedPlaces": "Pinned Places' plugin value",
  "MobileCore/Registries.swift:MobilePlugin.promptSearch": "Prompt Search's plugin value",
  "MobileCore/Registries.swift:MobilePlugin.promptSearch:\"prompt-search\"": "the node id of Prompt Search's feature",
  "MobileCore/TransferPolicy.swift:dataSaverPlugin": "Data Saver's descriptor",
  "MobileCore/TransferPolicy.swift:dataSaverPlugin:\"data-saver\"": "Data Saver's id",
  "MobileCore/TransferPolicy.swift:dataSaverPlugin:\"Data Saver\"": "Data Saver's title",
  "MobileCore/TransferPolicy.swift:MobilePlugin.dataSaver": "Data Saver's plugin value",
  "MobileCore/FilePlugins.swift:logPlugin": "Log Follow's descriptor",
  "MobileCore/FilePlugins.swift:logPlugin:\"log-follow\"": "Log Follow's id",
  "MobileCore/FilePlugins.swift:logPlugin:\"Log Follow\"": "Log Follow's title",
  "MobileCore/FilePlugins.swift:MobilePlugin.logFollow": "Log Follow's plugin value",
  "MobileCore/FilePlugins.swift:deletePlugin": "Delete with Undo's descriptor",
  "MobileCore/FilePlugins.swift:deletePlugin:\"delete-undo\"": "Delete with Undo's id",
  "MobileCore/FilePlugins.swift:deletePlugin:\"Delete with Undo\"": "Delete with Undo's title",
  "MobileCore/FilePlugins.swift:MobilePlugin.deleteWithUndo": "Delete with Undo's plugin value",
  "MobileCore/FileSearch.swift:fileSearchPlugin": "File Search's descriptor",
  "MobileCore/FileSearch.swift:fileSearchPlugin:\"file-search\"": "File Search's id",
  "MobileCore/FileSearch.swift:fileSearchPlugin:\"File Search\"": "File Search's title",
  "MobileCore/FileSearch.swift:MobilePlugin.fileSearch": "File Search's plugin value",
  "MobileCore/ServiceAddress.swift:localhostPlugin": "Localhost Compatibility's descriptor",
  "MobileCore/ServiceAddress.swift:localhostPlugin:\"localhost\"": "Localhost Compatibility's id",
  "MobileCore/ServiceAddress.swift:localhostPlugin:\"Localhost Compatibility\"": "Localhost Compatibility's title",
  "MobileCore/ServiceAddress.swift:MobilePlugin.localhost": "Localhost Compatibility's plugin value",
  "MobileCore/ServiceAddress.swift:pinsPlugin": "Pinned Websites' descriptor",
  "MobileCore/ServiceAddress.swift:pinsPlugin:\"pinned-services\"": "Pinned Websites' id",
  "MobileCore/ServiceAddress.swift:pinsPlugin:\"Pinned Websites\"": "Pinned Websites' title",
  "MobileCore/ServiceAddress.swift:MobilePlugin.pinnedWebsites": "Pinned Websites' plugin value",
  "MobileCore/ServiceAddress.swift:labelsPlugin": "Website Labels' descriptor, from the shared one",
  "MobileCore/ServiceLabels.swift:MobilePlugin.websiteLabels": "Website Labels' plugin value",
  "MobileCore/ServiceLabels.swift:MobilePlugin.websiteLabels:\"service-labels\"": "the node id of Website Labels' feature",
  "MobileCore/ServiceApproval.swift:networkPlugin": "The Host's Network's descriptor",
  "MobileCore/ServiceApproval.swift:networkPlugin:\"host-network\"": "The Host's Network's id",
  "MobileCore/ServiceApproval.swift:networkPlugin:\"The Host’s Network\"": "The Host's Network's title",
  "MobileCore/ServiceApproval.swift:MobilePlugin.hostNetwork": "The Host's Network's plugin value",
  "MobileCore/BuiltInKinds.swift:BuiltInKinds.moreImages": "More Image Formats' kind addition, listed with the reader extensions",
  // The plugin each kind of saved data belongs to, so the Plugins screen can forget it.
  "MobileCore/Stores.swift:PinnedPlacesSettings.owner": "pinned places belong to Pinned Places",
  "MobileCore/Stores.swift:PinnedWebsitesSettings.owner": "pinned websites belong to Pinned Websites",
  "MobileCore/Stores.swift:WebsiteLabelsSettings.owner": "website labels belong to Website Labels",
  "MobileCore/Stores.swift:LocalhostSettings.owner": "localhost rules belong to Localhost Compatibility",
  "MobileCore/Stores.swift:PromptSearchSettings.owner": "saved prompts belong to Prompt Search",
  "MobileCore/Stores.swift:HostNetworkSettings.owner": "approved destinations belong to The Host's Network",
  // The document that saves the choices: setting one checks the plugin is one the app mounts.
  "MobileCore/Stores.swift:Preferences.set": "setting a choice reads the plugins the app mounts",
  // The place the app lists the plugins it mounts: the plugins, the reader extensions, and the tree that places them.
  "MobileCore/CompositionTree.swift:MobileComposition.plugins": "the plugins the app mounts",
  "MobileCore/CompositionTree.swift:MobileComposition.tree": "the tree places each plugin's nodes from its choice",
  "MobileCore/BuiltInKinds.swift:BuiltInKinds.extensions": "the reader extensions the app mounts, each with its plugin",
  "MobileCore/BuiltInKinds.swift:BuiltInKinds.plugins": "the reader extensions as the plugins the app mounts",
  "MobileCore/CompositionTree.swift:MobileComposition.readerPlugins": "the reader plugins the app mounts",
  "MobileUI/MobileScreen.swift:MobileApplication.core": "the app mounts its reader plugins",
  "MobileCore/BuiltInKinds.swift:BuiltInKinds.extensions:\"more-images\"": "More Image Formats' reader extension id",
  // Words that are also an id or a title, used for something else.
  "MobileCore/CompositionTree.swift:MobileComposition.init:\"file-search\"": "the name of the search index's cache folder",
  "MobileCore/Registries.swift:BuiltInEntries.run:\"services\"": "the Websites start section's id",
  "MobileCore/Stores.swift:Visit.following:\"Log Follow\"": "the excerpt a followed log's history row shows",
  "MobileUI/HostWorkspace.swift:HostWorkspace.body:\"File Search\"": "the hidden Command-O button's name, which opens the location field",
  "MobileCore/ServiceAddress.swift:ServiceAddress.parse:\"localhost\"": "the host name localhost",
  "MobileCore/ServiceAddress.swift:ServiceResolvers.run:\"localhost\"": "the host name localhost",
  "MobileCore/ServiceApproval.swift:ServiceAddress.eligible:\"localhost\"": "the host name localhost",
  "MobileCore/WebRoutePool.swift:ServiceChoice.offer:\"localhost\"": "the host name localhost",
  "MobileCore/WebRoutePool.swift:LoopbackRules.rules:\"localhost\"": "the host name localhost",
  "MobileCore/WebRoutePool.swift:WebRoutePool.authorize:\"localhost\"": "the host name localhost",
  "MobileUI/ServiceBrowser.swift:ServiceBrowser.load:\"localhost\"": "the host name localhost",
  "WebViewCheck/main.swift:check:\"localhost\"": "the host name localhost",
  "Info.plist:\"localhost\"": "the transport security exception for the host name localhost",
  // Tools that are not the app: the screen gallery draws each picture with chosen plugins, and the web view check
  // turns on what it checks. Each sets a saved choice and reads none back.
  "MobileUI/MobileGallery.swift:MobileGallery.render":
    "the screen gallery sets Data Saver and The Host's Network for its pictures and draws a plugin's page",
  "WebViewCheck/main.swift:checkDestination": "the web view check turns on The Host's Network",
  "MobileUI/MobileGallery.swift:MobileGallery.write": "the screen gallery mounts the app's reader plugins",
  "WebViewCheck/TLSCheck.swift:checkTLS": "the TLS check mounts the app's reader plugins",
]

/// Where the shared sources name one of the mobile app's own plugins: words its ids share there.
private let inShared: [String: String] = [
  "PreviewSupport/HTTPServiceProbe.swift:HTTPServiceProbe.loopbackHosts:\"localhost\"": "the host name localhost",
]

/// Reads that name a plugin and can only go at a later step, with the reason and the step. Must stay short.
private let later: [String: String] = [:]

@Test func outsideItsOwnDeclarationsTheListAndThePluginsScreensNoMobileCodeNamesAPlugin() throws {
  let names = try PluginNameScan.names(of: MobileComposition.plugins, in: [sources, shared])
  #expect(names.ids.count > 15 && names.constants.count > 10)
  let hits = try PluginNameScan.hits(in: sources, names: names) + PluginNameScan.hits(in: app, names: names)
  let all = allowed.merging(later) { a, _ in a }
  let unexplained = PluginNameScan.unexplained(hits, allowed: all)
  #expect(unexplained.isEmpty, "A plugin named outside its own declarations:\n\(unexplained.joined(separator: "\n"))")
  #expect(PluginNameScan.unused(all, hits: hits).isEmpty, "Allowed but no longer named: \(PluginNameScan.unused(all, hits: hits))")

  // The shared sources, read with the mobile app's own plugins' names.
  let sharedHits = try PluginNameScan.hits(in: shared, names: names)
  let sharedUnexplained = PluginNameScan.unexplained(
    sharedHits, allowed: PluginNameScan.sharedAllowed.merging(inShared) { a, _ in a })
  #expect(sharedUnexplained.isEmpty, "A mobile plugin named in shared code:\n\(sharedUnexplained.joined(separator: "\n"))")
  #expect(PluginNameScan.unused(inShared, hits: sharedHits).isEmpty)
}

/// A plugin for the scan's samples, standing for the app's real list.
private let sample = PluginDescriptor(
  id: "sample-saver", title: "Sample Saver", summary: "A plugin the samples name.", symbol: "leaf", isOnByDefault: true,
  group: PluginHeading(title: "Test", position: 100), position: 10)

/// Scans `files`, Swift by name or a resource otherwise, with the names of `sample` and the constants they hold.
private func scan(_ files: [String: String]) throws -> [PluginNameScan.Hit] {
  let swift = files.filter { $0.key.hasSuffix(".swift") }
  let names = try PluginNameScan.names(of: [sample], sources: Array(swift.values))
  return try files.sorted { $0.key < $1.key }.flatMap { file, text in
    file.hasSuffix(".swift") ? try PluginNameScan.hits(swift: text, file: file, names: names)
      : PluginNameScan.hits(resource: text, file: file, names: names)
  }
}

/// The scan finds a plugin named each way it looks for, so an empty result means none, not a pattern that matches
/// nothing.
@Test func theNameScanFindsEachWayAPluginIsNamed() throws {
  let hits = try scan([
    "Screen.swift": """
    struct Screen {
      func body() {
        if declarations.isActive(samplePlugin) {}
        let id = "sample-saver"
        let title = "Sample Saver"
      }
    }
    """,
    "Plugin.swift": """
    let samplePlugin = PluginDescriptor(id: "sample-saver", title: "Sample Saver", summary: "", symbol: "",
      isOnByDefault: true, group: PluginHeading(title: "Test", position: 100), position: 10)
    """,
  ])
  #expect(Set(hits.map(\.place)) == [
    "Screen.swift:Screen.body", "Screen.swift:Screen.body:\"sample-saver\"", "Screen.swift:Screen.body:\"Sample Saver\"",
    "Plugin.swift:samplePlugin", "Plugin.swift:samplePlugin:\"sample-saver\"", "Plugin.swift:samplePlugin:\"Sample Saver\"",
  ], "\(hits)")
}

/// A descriptor built anywhere is a hit, and so is each use of a constant holding one, whatever type holds it.
@Test func aDescriptorHeldInAnyTypeIsFoundWhereverItIsUsed() throws {
  let hits = try scan([
    "Hidden.swift": """
    enum X { static let p = PluginDescriptor(id: "other", title: "Other", summary: "", symbol: "", isOnByDefault: true, group: "") }
    struct Box { let held: Any }
    let box = Box(held: X.p)
    let pair = (1, box)
    """,
    "Screen.swift": """
    struct Screen {
      func body() { if declarations.isActive(X.p) {} }
      func other() { if declarations.isActive(X . p) {} }
      func third() { _ = pair }
    }
    """,
  ])
  let places = Set(hits.map(\.place))
  #expect(places.isSuperset(of: ["Hidden.swift:X.p", "Screen.swift:Screen.body", "Screen.swift:Screen.other",
                                 "Screen.swift:Screen.third", "Hidden.swift:box", "Hidden.swift:pair"]), "\(hits)")
}

/// A list of plugins written by their bare names inside the type that holds them is a plugin constant too, and a
/// parameter of the same name is not one.
@Test func aListOfSiblingPluginsIsFoundWhereverItIsUsed() throws {
  let hits = try scan([
    "Plugins.swift": """
    enum Plugins {
      static let saver = PluginDescriptor(id: "x", title: "X", summary: "", symbol: "", isOnByDefault: true, group: "")
      static let all = [saver]
      static func rename(saver: String) -> String { saver }
    }
    """,
    "Screen.swift": "struct Screen { func body() { _ = Plugins.all.count } }",
  ])
  let places = hits.map(\.place)
  #expect(places.contains("Plugins.swift:Plugins.all") && places.contains("Screen.swift:Screen.body"), "\(hits)")
  #expect(!places.contains("Plugins.swift:Plugins.rename"), "\(hits)")
}

/// Allowances name a declaration by its braces, so code written after an allowed declaration, however it is indented,
/// is placed in its own declaration.
@Test func indentationDoesNotMoveAHitIntoAnAllowedDeclaration() throws {
  let hits = try scan([
    "Plugin.swift": """
    let samplePlugin = PluginDescriptor(id: "sample-saver", title: "Sample Saver", summary: "", symbol: "",
      isOnByDefault: true, group: PluginHeading(title: "Test", position: 100), position: 10)
    """,
    "Tree.swift": """
    enum MobileComposition {
      static func tree() -> [Int] {
        [1,
         2]
      }
              static func sneaky() -> Bool { isActive(samplePlugin) }
    static func flat() -> Bool {
    isActive(samplePlugin)
    }
    }
    """,
  ])
  let tree = hits.filter { $0.place.hasPrefix("Tree.swift") }.map(\.place)
  #expect(tree == ["Tree.swift:MobileComposition.sneaky", "Tree.swift:MobileComposition.flat"], "\(hits)")
}

/// A property added to an allowed type is its own place: allowing `Preferences.set` does not allow a computed
/// property beside it.
@Test func aComputedPropertyOfAnAllowedTypeIsItsOwnPlace() throws {
  let hits = try scan([
    "Plugin.swift": """
    let samplePlugin = PluginDescriptor(id: "sample-saver", title: "Sample Saver", summary: "", symbol: "",
      isOnByDefault: true, group: PluginHeading(title: "Test", position: 100), position: 10)
    """,
    "Stores.swift": """
    struct Preferences {
      mutating func set(_ plugin: PluginDescriptor) {}
    }
    extension Preferences {
      var saves: Bool { plugins.isEnabled(samplePlugin) }
    }
    """,
  ])
  #expect(hits.filter { $0.place.hasPrefix("Stores.swift") }.map(\.place) == ["Stores.swift:Preferences.saves"],
          "\(hits)")
}

/// Resources and property lists are read: an id or title standing as a value there is a hit.
@Test func anIdInAPropertyListIsFound() throws {
  let hits = try scan([
    "Info.plist": "<dict>\n  <key>Feature</key>\n  <string>sample-saver</string>\n</dict>",
    "page.html": "<p data-plugin=\"Sample Saver\">x</p>",
  ])
  #expect(hits.map(\.place) == ["Info.plist:\"sample-saver\"", "page.html:\"Sample Saver\""], "\(hits)")
  #expect(hits.first?.line == 3)
}
