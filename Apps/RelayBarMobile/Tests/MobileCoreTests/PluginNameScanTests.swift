import ReaderCore
import PreviewSupport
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

/// Where the mobile app's sources name a plugin on purpose, outside a plugin's own file, each declaration with its
/// reason. A key is the file and the exact declaration, `Type.member`, whose extent the scan finds by its braces; a
/// literal adds its text. A plugin's own file, under a `Plugins` folder, names it freely: its descriptor, id, title,
/// declarations, settings key and nodes. The tree that places plugins names none, and no entry may allow it.
private let allowed: [String: String] = [
  "MobileCore/BuiltInKinds.swift:BuiltInKinds.moreImages": "More Image Formats' kind addition, listed with the reader extensions",
  // The document that saves the choices: setting one checks the plugin is one the app mounts.
  "MobileCore/Stores.swift:Preferences.set": "setting a choice reads the plugins the app mounts",
  // The place the app lists the plugins it mounts: the plugins, the reader extensions, and the tree that places them.
  "MobileCore/CompositionTree.swift:MobileComposition.plugins": "the one list of the plugins the app mounts",
  "MobileCore/BuiltInKinds.swift:BuiltInKinds.extensions": "the reader extensions, More Image Formats' included",
  "MobileUI/MobileScreen.swift:MobileApplication.core": "the app mounts its plugins",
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
  "MobileCore/FileSearch.swift:IndexedBody.source:\"text\"": "the name of the search index's body text source",
  "MobileCore/FileSearch.swift:NameIndex.prepare:\"text\"": "the extension of the search index's body text file",
  "MobileCore/FileSearch.swift:NameIndex.indexBodies:\"text\"": "the extension of the search index's body text file",
  "MobileCore/Workspace/study.ipynb:\"markdown\"": "a sample notebook's cell type",
  "MobileCore/Workspace/study.ipynb:\"text\"": "a sample notebook's output field",
  "MobileUI/MarkdownView.swift:MarkdownView.Coordinator.webView:\"text\"": "a field of the page's heading message",
  "MobileUI/MobileGallery.swift:MobileGallery.render:\"table\"": "an HTML element the gallery's picture waits for",
  "MobileUI/VideoReader.swift:URL.replacingSchemeForPlayback:\"video\"": "the host name of the player's own address",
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
  // Kind ids, read with every plugin of the list: saved data, the fallback kind, and words of the same spelling.
  "ReaderCore/FileKinds.swift:FileKindID.legacy:\"image\"": "a kind's name in a file build 44 wrote",
  "ReaderCore/FileKinds.swift:FileKindID.legacy:\"video\"": "a kind's name in a file build 44 wrote",
  "ReaderCore/FileKinds.swift:FileKindID.legacy:\"markdown\"": "a kind's name in a file build 44 wrote",
  "ReaderCore/FileKinds.swift:FileKindID.legacy:\"html\"": "a kind's name in a file build 44 wrote",
  "ReaderCore/FileKinds.swift:FileKindID.legacy:\"text\"": "a kind's name in a file build 44 wrote",
  "ReaderCore/FileKinds.swift:FileKindID.legacy:\"pdf\"": "a kind's name in a file build 44 wrote",
  "ReaderCore/FileKinds.swift:KindCatalog.defaultFile:\"page\"": "the fallback kind's viewer when no plugin gives one",
  "AssetGrouping/AssetCompanionNames.swift:AssetCompanionNames.groups:\"json\"": "a file extension",
  "CompositionFixtures/PluginNameScan.swift:PluginNameScan.textExtensions:\"html\"": "a file extension the scan reads",
  "CompositionFixtures/PluginNameScan.swift:PluginNameScan.textExtensions:\"json\"": "a file extension the scan reads",
  "DocumentReview/StructuredPreview.swift:StructuredPreview.notebook:\"markdown\"": "a notebook cell's type",
  "DocumentReview/StructuredPreview.swift:StructuredPreview.notebook:\"text\"": "a notebook output's field",
  "DocumentReview/StructuredPreview.swift:NotebookPlaces.init:\"text\"": "a notebook output's field",
  "DocumentReview/StructuredSourceChoice.swift:StructuredPreview.notebookText:\"text\"": "a notebook output's field",
  "DocumentReview/ViewerFind.swift:WebPageFind.find:\"text\"": "a field of the page's find message",
  "MarkdownRendering/CodeHighlighter.swift:CodeHighlighter.aliases:\"html\"": "a code block's language",
  "MarkdownRendering/CodeHighlighter.swift:CodeHighlighter.aliases:\"markdown\"": "a code block's language",
  "MarkdownRendering/CodeHighlighter.swift:CodeHighlighter.probe:\"json\"": "a code block's language",
  "MarkdownRendering/MarkdownRenderer.swift:MarkdownRenderer.page:\"table\"": "the Markdown table extension's name",
  "MarkdownRendering/MarkdownRenderer.swift:MarkdownRenderer.rewrite:\"table\"": "the Markdown table node's name",
  "PreviewSupport/PreviewPolicy.swift:PreviewFileTypes.markdown:\"markdown\"": "a file extension",
  "PreviewSupport/PreviewPolicy.swift:PreviewFileTypes.html:\"html\"": "a file extension",
  "PreviewSupport/PreviewPolicy.swift:PreviewFileTypes.json:\"json\"": "a file extension",
  "PreviewSupport/PreviewPolicy.swift:PreviewFileTypes.text:\"text\"": "a file extension",
  "PreviewSupport/PreviewPolicy.swift:PreviewFileTypes.pdf:\"pdf\"": "a file extension",
  "PreviewSupport/WebsiteName.swift:WebsiteName.recognizing:\"html\"": "a content type",
]

/// Where the mobile app's sources still name a particular plugin or kind outside its own files, each with the stage of
/// Task 120 that removes it. A hit not listed here or in `allowed` fails, and an entry that no longer matches a hit
/// fails, so the list can only shrink. No entry may be the tree. Task 120 ends with this list empty: the builder of its
/// last stage deletes it, and `PluginNameScan.sharedLater` with it.
private let later: [String: String] = [
  "MobileCore/BuiltInKinds.swift:BuiltInKinds.imageLimit:\"image\"":
    "viewer stage (item 6): a page's asset reads the image viewer's limit by its kind",
  "MobileCore/FilePlugins.swift:canFollow:\"text\"":
    "viewer stage (item 6): `canFollow`'s fixed list of extensions",
  "MobileCore/FilePlugins.swift:canFollow:\"json\"":
    "viewer stage (item 6): `canFollow`'s fixed list of extensions",
  "MobileCore/PluginPresence.swift:MobileComposition.missingPlugin:\"image\"":
    "viewer stage (item 6): the closed list of route kinds",
  "MobileCore/Reader.swift:Reader.preview:\"markdown\"":
    "viewer stage (item 6): which formats show an excerpt, by name",
  "MobileCore/Reader.swift:Reader.preview:\"text\"":
    "viewer stage (item 6): which formats show an excerpt, by name",
  "MobileCore/Reader.swift:Reader.load:\"text\"":
    "viewer stage (item 6): a table read as text, by the text format's name",
  "MobileCore/Registries.swift:BuiltInEntries.run:\"image\"":
    "viewer stage (item 6): the closed list of route kinds",
  "MobileUI/FolderScreen.swift:FolderScreen.item:\"image\"":
    "viewer stage (item 6): the closed list of route kinds (`FileKind`, `FolderTile`)",
  "MobileUI/HostWorkspace.swift:HostWorkspace.reportsReady:\"image\"":
    "viewer stage (item 6): the closed list of route kinds",
  "MobileUI/HostWorkspace.swift:HostWorkspace.relativeFolder:\"image\"":
    "viewer stage (item 6): the closed list of route kinds",
  "MobileUI/PadWorkspace.swift:PadSelection.markedFolder:\"image\"":
    "viewer stage (item 6): the closed list of route kinds",
  "MobileUI/PadWorkspace.swift:PadWorkspace.readerOwnsBar:\"image\"":
    "viewer stage (item 6): the closed list of route kinds",
]

/// Every site the mobile app's plugins use, at the app's root and in a host's realm, each with the environment the tree
/// builds its nodes from. A plugin's nodes there are named by their ids.
@MainActor private func sites() -> [PluginSiteEnvironment] {
  let host = Profile(host: "example.invalid", account: "reader")
  let preferences = PreferenceStore<Preferences>(url: nil, initial: Preferences())
  let pins = PreferenceStore<[String: Identity]>(url: nil, initial: [:])
  let policy = TransferPolicy()
  let place = { (host: Profile?) in
    MobilePluginPlace(
      host: host, choices: Preferences(), preferences: preferences, pins: pins, policy: policy,
      searchDirectory: FileManager.default.temporaryDirectory, kinds: MobileComposition.plugins.catalog)
  }
  return [
    .site(PluginSites.AppRoot.self), .site(PluginSites.EachHost.self, host.id),
    .site(MobileSites.AppFormats.self, place(nil)), .site(MobileSites.HostFormats.self, place(host)),
    .site(MobileSites.HostLocations.self, place(host)), .site(MobileSites.HostFiles.self, place(host)),
    .site(MobileSites.Host.self, place(host)), .site(ReaderSite.self, .host(host.id)),
  ]
}

@Test @MainActor func outsideItsOwnDeclarationsTheListAndThePluginsScreensNoMobileCodeNamesAPlugin() throws {
  let names = try PluginNameScan.names(of: MobileComposition.plugins, sites: sites(), in: [sources, shared])
  #expect(names.ids.count > 15 && names.constants.count + names.members.count > 20)
  for word in ["pdf", "image", "video", "page", "markdown", "json", "notebook", "preview.notebook"] {
    #expect(names.ids.contains(word), "\(word)")
  }
  let hits = try PluginNameScan.hits(in: sources, names: names) + PluginNameScan.hits(in: app, names: names)
  let all = allowed.merging(later) { a, _ in a }
  let unexplained = PluginNameScan.unexplained(hits, allowed: all)
  #expect(unexplained.isEmpty, "A plugin named outside its own declarations:\n\(unexplained.joined(separator: "\n"))")
  #expect(PluginNameScan.unused(all, hits: hits).isEmpty, "Allowed but no longer named: \(PluginNameScan.unused(all, hits: hits))")

  // The shared sources, read with the mobile app's own plugins' names.
  let sharedHits = try PluginNameScan.hits(in: shared, names: names)
  let sharedUnexplained = PluginNameScan.unexplained(
    sharedHits,
    allowed: PluginNameScan.sharedAllowed.merging(inShared) { a, _ in a }.merging(PluginNameScan.sharedLater) { a, _ in a })
  #expect(sharedUnexplained.isEmpty, "A mobile plugin named in shared code:\n\(sharedUnexplained.joined(separator: "\n"))")
  #expect(PluginNameScan.unused(inShared, hits: sharedHits).isEmpty)
  #expect(PluginNameScan.unused(PluginNameScan.sharedLater, hits: sharedHits).isEmpty, "listed for later but no longer named")
  #expect(!later.keys.contains { $0.contains(":MobileComposition.tree") }, "the tree names no plugin")
}

/// The tree names no plugin, and a plugin is constructed only in its own file, under a `Plugins` folder.
@Test func noMobileCodeOutsideAPluginsFileConstructsAPluginAndTheTreeNamesNone() throws {
  let found = try PluginNameScan.constructionsOutsidePluginFiles(in: sources)
  #expect(found.isEmpty, "A plugin constructed outside its own file:\n\(found.map(\.description).joined(separator: "\n"))")
  #expect(!allowed.keys.contains { $0.contains(":MobileComposition.tree") }, "the tree names no plugin")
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
