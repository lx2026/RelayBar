import Composition
import Foundation
import HouseStyle
import MarkdownRendering
import PreviewSupport
import Testing
import WebKit

@testable import MobileCore

private func jsonFile(_ text: String) -> CachedFile {
  let data = Data(text.utf8)
  return CachedFile(stamp: .init(size: UInt64(data.count), modified: 1, directory: false), data: data, date: Date())
}

/// JSON shows as the Mac reader shows it: the shared page, keys sorted, coloured for light and dark.
@Test @MainActor func jsonShowsSortedAndColouredThroughTheSharedPage() async throws {
  let text = #"{"zeta":[2,-1.5e3],"alpha":{"path":"a/b <i>","on":true},"mid":null}"#
  let doc = try await Format.json.render(path: "/run/config.json", file: jsonFile(text), form: .paper)
  let html = try #require(doc.html)
  let pretty = try #require(MarkdownRenderer.prettyJSON(Data(text.utf8)))
  #expect(
    html == "<style>" + MarkdownRenderer.stylesheet + DocumentPaper(form: .paper).palette + "</style>"
      + MarkdownRenderer.jsonDocument(pretty))
  #expect(html.contains(#"<pre class="light"><code><span style="color:"#))
  #expect(html.contains(#"<pre class="dark"><code>"#))
  let light = try #require(html.components(separatedBy: #"<pre class="light">"#).last)
  let keys = ["alpha", "on", "path", "mid", "zeta"].map { light.range(of: "&quot;" + $0 + "&quot;")?.lowerBound }
  #expect(keys.allSatisfy { $0 != nil } && keys.map { $0! } == keys.map { $0! }.sorted(), "keys sorted at each level")
  #expect(!html.contains("<i>"))
  #expect(!doc.isHTML && doc.source == text, "Source shows the file's own text")
}

/// Up to 2 MiB is formatted; one byte more opens as the file's own text, and the reader still accepts it.
@Test @MainActor func jsonFormatsUpToTwoMiBAndShowsLargerFilesAsText() async throws {
  #expect(Format.json.descriptor.maximumBytes == Int64(PreviewLimits.document))
  let padding = MarkdownRenderer.jsonByteLimit - 2
  let edge = "\"" + String(repeating: "x", count: padding) + "\""
  #expect(edge.utf8.count == 2 << 20)
  let formatted = try await Format.json.render(path: "/edge.json", file: jsonFile(edge))
  #expect(formatted.html?.contains(#"<figure class="code">"#) == true)
  let over = "\"" + String(repeating: "x", count: padding + 1) + "\""
  let plain = try await Format.json.render(path: "/over.json", file: jsonFile(over))
  #expect(plain.html == nil && plain.source == over)
}

/// JSON that does not parse is its own text, not an error.
@Test @MainActor func invalidJSONShowsAsText() async throws {
  let text = "\u{feff}{\"run\": 2,\n  \"broken\": "
  let doc = try await Format.json.render(path: "/broken.json", file: jsonFile(text))
  #expect(doc.html == nil && doc.source == String(text.dropFirst()))
}

/// Removing a saved host leaves nothing of it in the preferences, trust pins, Keychain, cache, search index or
/// website data, and keeps every other host's.
@Test(.timeLimit(.minutes(1))) @MainActor func removingASavedHostLeavesNothingBehind() async throws {
  let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: directory) }
  let demo = try DemoHost()
  let cache = directory.appending(path: "cache")
  let core = try MobileComposition(directory: directory, cache: cache, readerPlugins: MobileComposition.readerPlugins, keys: DemoKeys()) { _, _, _ in demo }
  var forgotten: [String] = []
  core.forgetPassword = { forgotten.append($0) }
  let profile = try await demo.install(in: core)
  let other = Profile(host: "archive", account: "reader")
  let prefs = try #require(core.runtime.service(Profiles.self))
  let pins = try #require(core.runtime.service(Trust.self))
  try pins.update { $0[other.id.uuidString] = DemoHost.identity }
  try prefs.update {
    $0.hosts.append(other)
    $0.togglePin(Place(path: "/srv/keep", directory: true), host: other.id)
    $0.set(tablePlugin, for: profile.id, enabled: false)
    $0.set(tablePlugin, for: other.id, enabled: false)
    $0.open(ServiceAddress(port: 6006), host: profile.id)
  }
  let demand = try #require(core.runtime.service(Demand.self))
  demand.show(profile.id, in: UUID())
  let readers = core.runtime.port(Readers.self, realm: profile.realm)
  for await ready in readers.$value.map({ @Sendable in $0 != nil }).values where ready { break }
  let reader = try #require(readers.value)
  _ = try await reader.open(DemoHost.folder + "/metrics.json")
  _ = try await reader.open(DemoHost.report)
  let search = try #require(core.runtime.service(FileSearch.self, realm: profile.realm))
  _ = await search.results("comparison", visits: prefs.value.history, since: nil, waitForIndex: true)
  let index = cache.appending(path: "file-search").appending(path: profile.id.uuidString)
  #expect(FileManager.default.fileExists(atPath: index.path))
  #expect(await core.cache.size(profile.id) > 0)
  // The host's website data, as a page signed in to one of its services leaves it; the store is let go here.
  func signIn() async throws {
    let cookie = try #require(
      HTTPCookie(properties: [
        .name: "session", .value: "kept", .domain: "localhost", .path: "/",
        .expires: Date().addingTimeInterval(3600),
      ]))
    await WKWebsiteDataStore(forIdentifier: profile.id).httpCookieStore.setCookie(cookie)
  }
  try await signIn()
  #expect(await WKWebsiteDataStore.allDataStoreIdentifiers.contains(profile.id))

  try await core.removeHost(profile.id)

  #expect(forgotten == [profile.id.uuidString])
  #expect(core.runtime.status(profile.realm) == nil)
  #expect(core.runtime.port(Readers.self, realm: profile.realm) !== readers, "the removed host's ports are let go")
  #expect(prefs.value.hosts == [other] && prefs.value.lastHost == nil)
  #expect(pins.value.keys.sorted() == [other.id.uuidString])
  for name in ["preferences.json", "trust.json"] {
    let saved = try String(contentsOf: directory.appending(path: name), encoding: .utf8)
    #expect(!saved.contains(profile.id.uuidString), "\(name) still names the removed host")
    #expect(saved.contains(other.id.uuidString))
  }
  #expect(prefs.value.places(for: other.id).map(\.path) == ["/srv/keep"])
  #expect(prefs.value.hostPlugins?[other.id] != nil)
  #expect(await core.cache.size(profile.id) == 0)
  #expect(!FileManager.default.fileExists(atPath: index.path))
  #expect(!(await WKWebsiteDataStore.allDataStoreIdentifiers.contains(profile.id)))
  try await core.removeHost(profile.id)
  #expect(forgotten.count == 1, "removing a host that is gone does nothing")
  await core.runtime.shutdown()
}
