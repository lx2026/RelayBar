import AppKit
import Composition
import CompositionFixtures
import CompositionUI
import DocumentReview
import Foundation
import PreviewSupport
import ReaderCore
import Testing
import WebKit

@testable import MobileCore
@testable import MobileUI

/// The mobile app's keys, against the contract's documentation (`FileActionContribution.shortcut`, `KeyPlace`,
/// `AppSurfaces`).

/// A composition with the test-only plugins given, a host installed and shown, every built-in plugin on.
@MainActor private func composition(_ directory: URL, plugins: [Plugin] = []) async throws
  -> (core: MobileComposition, profile: Profile) {
  let demo = try DemoHost()
  let core = try MobileComposition(
    directory: directory, cache: directory.appending(path: "cache"),
    plugins: MobileComposition.plugins + plugins, keys: DemoKeys()
  ) { _, _, _ in demo }
  let profile = try await demo.install(in: core)
  core.demand.show(profile.id, in: UUID())
  try core.profiles.update { value in
    for plugin in [logPlugin, deletePlugin, networkPlugin, pinsPlugin, PreviewPlugins.promptSearch, favoritesPlugin] {
      value.plugins.set(plugin, enabled: true)
    }
  }
  await core.runtime.settled()
  return (core, profile)
}

/// A test-only plugin's keys and shortcut on iPad, as the contract says: its viewer key and its document key are taken
/// in the reader for the file on show, where the reader shows that viewer; its window key is not, as mobile has no
/// window place; its shortcut, drawn on no item, is the reader screen's; a key runs the action only
/// while it is enabled. The app's own Save to Files and Comment on selection reach only a menu bar, so the reader
/// neither takes nor draws theirs.
@Test(.timeLimit(.minutes(1))) @MainActor func aPluginsKeysAndShortcutActInTheReaderOnIPad() async throws {
  let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: directory) }
  let (core, profile) = try await composition(directory, plugins: [KeyedActionPlugin.plugin])
  let registry = FileActionRegistry(core.runtime.contributions(ReaderKeys.FileActions.self, realm: profile.realm).entries)
  #expect(registry.actions.contains { $0.id == KeyedActionPlugin.action.id }, "accepted")
  let reader = readerHost(core, profile, DemoHost.report)
  for place in [KeyPlace.viewer, .document] {
    let taken = ReaderKeyPresses.taken(registry, at: place, host: reader).filter { $0.action.id == KeyedActionPlugin.action.id }
    #expect(taken.map { $0.key.place } == [place], "\(place)")
    let before = KeyedActionPlugin.runs
    for enabled in [false, true] {
      KeyedActionPlugin.enabled = enabled
      if let item = taken.first { item.action.press(item.context) }
      #expect(KeyedActionPlugin.runs == before + (enabled ? 1 : 0), "\(place): a disabled action does not run")
    }
  }
  #expect(!AppSurfaces.mobile.keyPlaces.contains(.window))
  KeyedActionPlugin.enabled = true
  #expect(ReaderShortcuts.taken(registry, host: reader).map(\.action.id).contains(KeyedActionPlugin.action.id))
  let menuBarOnly = registry.actions.filter { $0.shortcut?.reach == .appMenu }.map(\.id)
  #expect(Set(menuBarOnly) == ["export", "add-comment"])
  for id in menuBarOnly {
    #expect(!ReaderShortcuts.taken(registry, host: reader).contains { $0.action.id == id })
    let action = try #require(registry.actions.first { $0.id == id })
    #expect(AppSurfaces.mobile.drawnShortcut(action, at: .viewerMenu(order: 0, separatorBefore: false)) == nil)
  }
  await core.runtime.shutdown()
}

/// A made-up action costs one file and one mount line: mounted beside the app's plugins, it is in the reader's More menu
/// for the file on show, which takes and draws its shortcut on iPad, and the item runs it.
@Test(.timeLimit(.minutes(1))) @MainActor func aMadeUpActionIsInTheMoreMenuAndTakesItsKey() async throws {
  let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: directory) }
  let (core, profile) = try await composition(directory, plugins: [MadeUpAction.plugin])
  let registry = FileActionRegistry(core.runtime.contributions(ReaderKeys.FileActions.self, realm: profile.realm).entries)
  let reader = readerHost(core, profile, DemoHost.report)
  let more = MobileActionHost.shown(registry, at: .viewerMenu(order: 0, separatorBefore: false), .shown, host: reader)
  let item = try #require(more.first { $0.action.id == MadeUpAction.action.id })
  #expect(item.action.title(item.context) == "Made-Up Action")
  #expect(ReaderScreen.shortcut(item.action, item.context) == MadeUpAction.action.shortcut)
  let before = MadeUpAction.runs
  item.action.start(item.context)
  #expect(MadeUpAction.runs == before + 1)
  await core.runtime.shutdown()
}

/// No key of the reader is taken on iPad while text is typed, by the rule both apps follow (`ReaderKeyRoute`): with the
/// comment editor up, with the find field focused, with another field of the app focused (as the text system says),
/// or with a text field focused inside a page (a real page, made with the reader's own scripts); nor are a document's
/// keys in a web page drawn from the file's own HTML. With a document on show and nothing focused they are.
@Test(.timeLimit(.minutes(1))) @MainActor func theReaderTakesNoKeyWhileTextIsTyped() async throws {
  let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: directory) }
  let (core, profile) = try await composition(directory, plugins: [KeyedActionPlugin.plugin])
  let registry = FileActionRegistry(core.runtime.contributions(ReaderKeys.FileActions.self, realm: profile.realm).entries)
  let reader = readerHost(core, profile, DemoHost.report)
  KeyedActionPlugin.enabled = true
  let file = CachedFile(stamp: FileStamp(size: 1, directory: false), data: Data("x".utf8), date: Date(timeIntervalSince1970: 0))
  let page = ReadDocument(path: "a.md", format: .markdown, file: file, title: "a")
  let html = ReadDocument(path: "a.html", format: .html, file: file, title: "a")
  let id = KeyedActionPlugin.action.id
  func keys(_ doc: ReadDocument, source: Bool = false, typing: Bool, pageTyping: PageTyping? = nil) -> [KeyPlace] {
    let route = ReaderScreen.keyRoute(doc, source: source, typing: typing, page: pageTyping)
    return ReaderKeyPresses.taken(registry, route: route, host: reader).filter { $0.action.id == id }.map(\.key.place)
  }
  func shortcut(_ doc: ReadDocument, typing: Bool) -> Bool {
    let route = ReaderScreen.keyRoute(doc, source: false, typing: typing)
    return ReaderShortcuts.taken(registry, route: route, host: reader).contains { $0.action.id == id }
  }
  #expect(keys(page, typing: false) == [.document], "a document on show, nothing focused")
  #expect(shortcut(page, typing: false))
  #expect(keys(html, typing: false) == [], "an HTML page takes its own keys")
  #expect(keys(html, source: true, typing: false) == [.document], "its source is a document")

  // A field of the app, as the text system announces it.
  let watch = TextEntryWatch()
  let field = NSTextField()
  NotificationCenter.default.post(name: NSControl.textDidBeginEditingNotification, object: field)
  #expect(watch.isEditing)
  // A field inside a page: a real web view with the reader's scripts, its field focused.
  let pageTyping = PageTyping()
  let configuration = WKWebViewConfiguration()
  ReaderFind.install(in: configuration, typing: pageTyping)
  let window = QuietWindow(size: NSSize(width: 400, height: 300))
  let web = WKWebView(frame: NSRect(x: 0, y: 0, width: 400, height: 300), configuration: configuration)
  window.contentView = web
  defer { window.contentView = nil }
  let loaded = PageLoaded()
  web.navigationDelegate = loaded
  await withCheckedContinuation { done in
    loaded.done = done
    web.loadHTMLString("<p>A page.</p><input id=field>", baseURL: nil)
  }
  _ = try await web.evaluateJavaScript("document.getElementById('field').focus(); true")
  for await typed in pageTyping.$isTyping.values where typed { break }

  let typing: [(String, Bool)] = [
    ("the comment editor is up", ReaderScreen.typing(findFocused: false, toolTyping: true, editingText: false)),
    ("the find field has the focus", ReaderScreen.typing(findFocused: true, toolTyping: false, editingText: false)),
    ("a field of the app has the focus", ReaderScreen.typing(findFocused: false, toolTyping: false, editingText: watch.isEditing)),
  ]
  for (name, typed) in typing {
    #expect(typed, "\(name)")
    #expect(keys(page, typing: typed) == [], "\(name): no document key")
    #expect(!shortcut(page, typing: typed), "\(name): no shortcut")
  }
  // The page's field keeps the page's focus; it is typing only while the web view has the keyboard. The test's window
  // never takes the keyboard, so the web view's focus is given to the rule as it is told.
  #expect(pageTyping.isTyping)
  let inPage = ReaderKeyRoute(showing: .document, typing: false, pageTyping: pageTyping.isTyping, pageFocused: true)
  #expect(!inPage.reaches(.document) && !inPage.shortcutsReach, "a field inside the page has the keyboard")
  let inList = ReaderKeyRoute(showing: .document, typing: false, pageTyping: pageTyping.isTyping, pageFocused: false)
  #expect(inList.reaches(.document) && inList.shortcutsReach, "the focus moved to the list: the keys work again")
  #expect(keys(page, typing: false, pageTyping: pageTyping) == [.document], "the page's web view without the keyboard")
  NotificationCenter.default.post(name: NSControl.textDidEndEditingNotification, object: field)
  #expect(!watch.isEditing)
  await core.runtime.shutdown()
}

/// Says once a page has loaded.
private final class PageLoaded: NSObject, WKNavigationDelegate {
  var done: CheckedContinuation<Void, Never>?
  func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { done?.resume(); done = nil }
}

/// A test-only plugin with a key at the viewer, at the document and at the window, and a shortcut, on a row's menu only.
enum KeyedActionPlugin {
  @MainActor static var runs = 0
  @MainActor static var enabled = true
  static let descriptor = PluginDescriptor(
    id: "test-keyed-action", title: "Keyed Action", summary: "Takes keys in the reader.", symbol: "testtube.2",
    isOnByDefault: true, group: PluginHeading(title: "Tests", position: 100), position: 10)
  static let action = FileActionContribution(
    id: "test-keyed-action", placements: [.rowMenu(order: 31, separatorBefore: false)],
    shortcut: KeyShortcut("u", modifiers: [.control, .option, .command]),
    keys: [ActionKey("x", at: .viewer), ActionKey("j", modifiers: [.control, .option, .command], at: .document), ActionKey("y", at: .window)],
    title: { _ in "Keyed Action" }, isEnabled: { _ in enabled }, act: { _ in runs += 1 })
  static let plugin = Plugin(describedBy: descriptor, nodes: [.at(PluginSites.AppRoot.self) { _ in [FeatureNode("test-keyed.action") { KeyedActionFeature() }] }])
}

private struct KeyedActionFeature: Feature {
  @Contribute(ReaderKeys.FileActions.self) var actions
  func run(_ context: FeatureContext) async throws { try actions.add(KeyedActionPlugin.action.offered(by: context)) }
}
