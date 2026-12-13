import PreviewSupport
import Composition
import CryptoKit
import Foundation
import ReaderCore
import OpenSSHTestServer
import HouseStyle
import MarkdownRendering
import RelayTransport
import Testing

@testable import MobileCore
@testable import MobileUI

private actor InitiallyLockedKeys: KeyProvider {
  let privateKey: P256.Signing.PrivateKey
  var locked = true
  init(_ key: P256.Signing.PrivateKey) { privateKey = key }
  func unlock() { locked = false }
  func existingKey() throws -> DeviceKey? { try key() }
  func key() throws -> DeviceKey {
    guard !locked else { throw KeychainReadError.locked }
    return .memory(privateKey)
  }
}

private actor FakeFiles: RemoteFiles {
  var content = Data("# Original".utf8)
  var modified: UInt32 = 1
  var reads = 0
  func change() {
    content = Data("# Modified".utf8)
    modified += 1
  }
  func home() -> String { "/" }
  func resolve(_ path: String) -> String {
    path == "/notes/link.png" ? "/elsewhere/picture.png" : path
  }
  func list(_ path: String) -> [FileRow] { [] }
  func stat(_ path: String) -> FileStamp {
    .init(size: UInt64(content.count), modified: modified, directory: false)
  }
  func read(_ path: String, limit: Int) throws -> Data {
    guard ["/notes/report.md", "/notes/art.png"].contains(path) else {
      throw CocoaError(.fileNoSuchFile)
    }
    reads += 1
    return content
  }
}

private struct FakeConnection: HostConnection {
  let remote: FakeFiles
  func files() async throws -> any RemoteFiles { remote }
  let stream: AsyncStream<ConnectionEvent>
  func run(_ publish: @escaping @MainActor @Sendable (ConnectionEvent) -> Void) async {
    for await event in stream { await publish(event) }
  }
  func suspend() async {}
}

/// Waits until `value` answers, looking again between other main-actor work. It sets no deadline of its own: the
/// main actor is shared by every test of the run, so a clock started here measures the run's load, not this test; the
/// test's own time limit ends a wait that never answers.
@MainActor private func waitFor<T>(_ value: () -> T?) async throws -> T {
  while true {
    if let value = value() { return value }
    try await Task.sleep(for: .milliseconds(10))
  }
}

@Test(.timeLimit(.minutes(1))) @MainActor func compositionAndHistory() async throws {
  let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: folder) }
  let remote = FakeFiles()
  let (stream, events) = AsyncStream<ConnectionEvent>.makeStream()
  let core = try MobileComposition(directory: folder, cache: folder.appending(path: "cache"), plugins: MobileComposition.plugins) {
    _, _, _ in
    FakeConnection(remote: remote, stream: stream)
  }
  do {
    await core.runtime.settled()
    let prefs = core.profiles
    let profile = Profile(host: "example.invalid", account: "reader")
    let pins = core.trust
    try pins.update {
      $0[profile.id.uuidString] = .init(algorithm: "test", fingerprint: "test-pin")
    }
    try prefs.update {
      $0.hosts.append(profile)
      $0.lastHost = profile.id
    }
    let demand = core.demand
    let first = UUID()
    let second = UUID()
    #expect(core.runtime.status(profile.realm) == nil)
    demand.show(profile.id, in: first)
    demand.show(profile.id, in: second)
    await core.runtime.settled()
    events.yield(.ready)
    let port = core.runtime.port(Readers.self, realm: profile.realm)
    let reader = try await waitFor { port.value }
    let featureIDs = core.runtime.statuses.map(\.id)
    let doc = try await reader.open("/notes/report.md")
    #expect(doc.title == "Original")
    let position = ReadingPosition(heading: "Original", offset: 18, absoluteOffset: 50)
    try reader.save(position: position, path: doc.path)
    events.yield(.lost)
    _ = try await waitFor { port.value == nil ? true : nil }
    #expect(core.runtime.service(Files.self, realm: profile.realm) == nil)
    events.yield(.ready)
    let recovered = try await waitFor { port.value }
    let reopened = try await recovered.open(doc.path)
    #expect(reopened.position == position)
    #expect(await remote.reads == 1)
    await remote.change()
    let changed = try await recovered.open(doc.path)
    #expect(changed.changed && changed.title == "Modified")
    demand.show(nil, in: first)
    #expect(port.value != nil)
    demand.show(nil, in: second)
    await core.runtime.settled()
    #expect(core.runtime.status(profile.realm) == nil)
    let restart = try MobileComposition(directory: folder, cache: folder.appending(path: "cache"), plugins: MobileComposition.plugins)
    do {
      await restart.runtime.settled()
      let history = restart.profiles.value.history
      #expect(history.count == 1 && history[0].position == position)
      #expect(try await restart.savedDocument(doc.path, profile: profile)?.title == "Modified")
      try await restart.cache.clear(profile.id)
      #expect(try await restart.savedDocument(doc.path, profile: profile) == nil)
      for file in try FileManager.default.contentsOfDirectory(
        at: folder, includingPropertiesForKeys: nil)
      where file.lastPathComponent.contains(".json") {
        let json = try String(contentsOf: file, encoding: .utf8)
        for id in featureIDs {
          #expect(!json.contains("\"" + id + "\""))
        }
      }
    } catch {
      await restart.runtime.shutdown()
      throw error
    }
    await restart.runtime.shutdown()
  } catch {
    await core.runtime.shutdown()
    throw error
  }
  await core.runtime.shutdown()
}

@Test func identityAndAssets() async throws {
  let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: folder) }
  let cache = DocumentCache(directory: folder)
  let files = FakeFiles()
  let profile = UUID()
  let key = CacheIdentity(
    profile: profile, account: "reader", fingerprint: "one", path: "/notes/report.md")
  _ = try await cache.load(key, files: files, limit: 200)
  for other in [
    CacheIdentity(
      profile: UUID(), account: key.account, fingerprint: key.fingerprint, path: key.path),
    .init(profile: profile, account: "another", fingerprint: key.fingerprint, path: key.path),
    .init(profile: profile, account: key.account, fingerprint: "two", path: key.path),
    .init(
      profile: profile, account: key.account, fingerprint: key.fingerprint, path: "/another.md"),
  ] {
    #expect(await cache.cached(other) == nil)
  }
  let assets = AssetFolder(document: key.path, files: files)
  #expect(try await assets.read(relative: "art.png") == files.content)
  for invalid in ["../art.png", "/art.png", "link.png", "art.html"] {
    await #expect(throws: (any Error).self) { try await assets.read(relative: invalid) }
  }
}

#if os(macOS)
  @Test @MainActor func macReaderFixtures() async throws {
    let apps = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .deletingLastPathComponent()
      .deletingLastPathComponent().deletingLastPathComponent()
    for name in ["ordinary", "extended"] {
      let data = try Data(
        contentsOf: apps.appending(
          path: "RelayBar/Tests/ReaderKitTests/Fixtures/markdown/" + name + ".md"))
      let doc = try await Format.markdown.render(
        path: name + ".md",
        file: .init(
          stamp: .init(size: UInt64(data.count), modified: 1, directory: false),
          data: data, date: Date()), token: "snapshot", form: .paper, sourcePositions: false)
      let references = apps.deletingLastPathComponent().appending(
        path: "Packages/AppComposition/Tests/MarkdownRenderingTests/ReferencePages")
      let reference = try String(
        contentsOf: references.appending(path: name + ".html"), encoding: .utf8)
      // The Mac reader preserves the relative image where the standalone preview uses a placeholder.
      let expected = reference.replacingOccurrences(
        of: "<strong>Image not loaded:</strong> Colour bands from the run",
        with: #"<img src="diagram.png" alt="Colour bands from the run" />"#)
      func markup(_ value: String) -> String {
        value.replacingOccurrences(
          of: #"data:image/png;base64,[A-Za-z0-9+/=]+"#, with: "math-png",
          options: .regularExpression
        )
        .trimmingCharacters(in: .whitespacesAndNewlines)
      }
      let html = try #require(doc.html)
      let style = "<style>" + MarkdownRenderer.stylesheet + DocumentPaper(form: .paper).palette + "</style>"
      #expect(html.hasPrefix(style))
      let actual = String(html.dropFirst(style.count))
      #expect(markup(actual) == markup(expected))
    }
  }

  @Test(.timeLimit(.minutes(2))) @MainActor func openSSHContinueReading() async throws {
    let server = try OpenSSHFixture(forwarding: false)
    defer { server.cleanup() }
    try await server.start()
    let url = server.folder.appending(path: "report.md")
    try Data("# Fixture report\n\nParagraph.".utf8).write(to: url)
    let linked = server.folder.appending(path: "linked-directory")
    try FileManager.default.createSymbolicLink(at: linked, withDestinationURL: server.folder)
    let store = server.folder.appending(path: "mobile")
    let cache = server.folder.appending(path: "cache")
    let keys = InitiallyLockedKeys(server.signingKey)
    let core = try MobileComposition(directory: store, cache: cache, plugins: MobileComposition.plugins, keys: keys)
    let profile = Profile(host: "127.0.0.1", account: NSUserName(), port: server.port)
    let scene = UUID()
    do {
      await core.runtime.settled()
      let prefs = core.profiles
      core.demand.show(profile.id, in: scene, draft: profile)
      let auth = try await waitFor {
        core.runtime.service(AuthenticationPort.self, realm: profile.realm)
      }
      _ = try await waitFor { auth.prompt }
      try auth.trust()
      let failure = try await waitFor {
        if case .failed(let reason) = core.states.values[profile.id] { return reason }
        return nil
      }
      #expect(failure == KeychainReadError.locked.localizedDescription)
      #expect(prefs.value.hosts.isEmpty && prefs.value.lastHost == nil)
      #expect(core.trust.value.isEmpty)
      await keys.unlock()
      try core.retry(profile.id)
      let reader = try await waitFor { core.runtime.service(Readers.self, realm: profile.realm) }
      #expect(prefs.value.hosts == [profile] && prefs.value.lastHost == profile.id)
      #expect(core.trust.value[profile.id.uuidString] != nil)
      let files = try #require(core.runtime.service(Files.self, realm: profile.realm))
      try await verifyReviewFiles(files, url: url)
      #expect(
        try await files.home()
          == files.resolve(FileManager.default.homeDirectoryForCurrentUser.path))
      #expect(try await files.list(server.folder.path).contains { $0.name == "report.md" })
      #expect(
        try await files.list(server.folder.path).first { $0.name == "linked-directory" }?.stamp
          .directory == true)
      let session = try #require(core.runtime.service(Session.self, realm: profile.realm))
      let upstream = core.runtime.port(WebUpstream.self, realm: profile.realm)
      let generation = upstream.generation
      await session.networkPathChanged()
      #expect(upstream.generation == generation)
      let large = server.folder.appending(path: "listing")
      try FileManager.default.createDirectory(at: large, withIntermediateDirectories: false)
      for i in 0...10_000 { try Data().write(to: large.appending(path: String(i))) }
      let listing = try await files.listing(large.path)
      #expect(listing.rows.count == 10_000)
      #expect(listing.notice == "Showing the first 10,000 items")
      let small = try await files.listing(server.folder.path)
      #expect(small.notice.isEmpty)
      let logURL = server.folder.appending(path: "progress.log")
      try Data("First\n".utf8).write(to: logURL)
      let initial = try await files.list(server.folder.path)
      let remove = try #require(initial.first { $0.name == "progress.log" }?.remove)
      #expect(initial.first { $0.name == "linked-directory" }?.remove == nil)
      var cursor = LogCursor()
      try await cursor.poll(logURL.path, files: files)
      #expect(cursor.text == "First\n")
      let handle = try FileHandle(forWritingTo: logURL)
      try handle.seekToEnd()
      try handle.write(contentsOf: Data("Next\n".utf8))
      try handle.close()
      try await cursor.poll(logURL.path, files: files)
      #expect(cursor.text == "First\nNext\n")
      await #expect(throws: (any Error).self) { try await remove() }
      try Data("New".utf8).write(to: logURL, options: .atomic)
      try await cursor.poll(logURL.path, files: files)
      try await cursor.poll(logURL.path, files: files)
      #expect(cursor.text == "New")
      let refreshed = try await files.list(server.folder.path)
      let currentRemoval = try #require(refreshed.first { $0.name == "progress.log" }?.remove)
      try await currentRemoval()
      #expect(!FileManager.default.fileExists(atPath: logURL.path))
      let source = try MediaSource(
        path: url.path, stamp: try await files.stat(url.path), files: files)
      let bytes = try Data(contentsOf: url)
      for offset in [0, 4, 12, 1] {
        #expect(
          try await source.read(offset: Int64(offset), length: 4, interactive: true)
            == bytes[offset..<offset + 4])
      }
      #expect(try await reader.open(url.path).title == "Fixture report")
    } catch {
      await core.runtime.shutdown()
      throw error
    }
    await core.runtime.shutdown()
    let restart = try MobileComposition(directory: store, cache: cache, plugins: MobileComposition.plugins, keys: keys)
    do {
      await restart.runtime.settled()
      let restored = restart.profiles.value
      #expect(restored.lastHost == profile.id)
      let visit = try #require(restored.history.first)
      restart.demand.show(restored.lastHost, in: scene)
      let next = try await waitFor { restart.runtime.service(Readers.self, realm: profile.realm) }
      #expect(try await next.open(visit.path).title == visit.title)
    } catch {
      await restart.runtime.shutdown()
      throw error
    }
    await restart.runtime.shutdown()
  }
#endif

@Test(.timeLimit(.minutes(1))) @MainActor func trustAndPreferenceVersion() async throws {
  let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: folder) }
  let profile = Profile(host: "example.invalid", account: "reader")
  let pins = PreferenceStore<[String: Identity]>(
    url: folder.appending(path: "trust.json"), initial: [:])
  try pins.load()
  let key = Identity(algorithm: "test", fingerprint: "first")
  let auth = SignIn(profile, pins)
  let first = Task { await auth.verify(key) }
  _ = try await waitFor { auth.prompt }
  #expect(pins.value.isEmpty)
  auth.cancel()
  #expect(await first.value == false)
  let next = SignIn(profile, pins)
  let second = Task { await next.verify(key) }
  _ = try await waitFor { next.prompt }
  try next.trust()
  #expect(await second.value)
  #expect(await next.verify(key))
  #expect(await next.verify(.init(algorithm: "test", fingerprint: "changed")) == false)
  #expect(next.prompt == nil)
  let url = folder.appending(path: "preferences.json")
  let future = Data(#"{"version":99,"preferences":{}}"#.utf8)
  try future.write(to: url)
  #expect(throws: (any Error).self) {
    try MobileComposition(directory: folder, cache: folder.appending(path: "cache"), plugins: MobileComposition.plugins)
  }
  #expect(try Data(contentsOf: url) == future)
}

@Test @MainActor func schemeServesDocumentAndAssets() async throws {
  let host = try DemoHost()
  let page = DocumentSchemeHandler(path: DemoHost.folder + "/notes/comparison.md", html: "<article>Test</article>", files: host)
  let scheme = page.scheme
  let (main, data) = try #require(try await page.answer(URLRequest(url: scheme.mainURL)))
  #expect(
    main.mimeType == "text/html"
      && String(decoding: data, as: UTF8.self) == "<article>Test</article>")
  for (relative, mime) in [
    ("../samples/grid-0031.png", "image/png"), ("../metrics.json", "application/json"),
    ("../notes.txt", "text/plain"),
  ] {
    let url = try #require(URL(string: relative, relativeTo: scheme.mainURL)?.absoluteURL)
    let (response, bytes) = try #require(try await page.answer(URLRequest(url: url)))
    #expect(response.mimeType == mime && !bytes.isEmpty)
  }
  let foreign = try #require(URL(string: "https://example.invalid/report.md"))
  await #expect(throws: URLError.self) {
    try await page.answer(URLRequest(url: foreign))
  }
  await #expect(throws: (any Error).self) {
    try await AssetFolder(document: "/doc.md", files: host).read(relative: "../report.md")
  }
}

@Test func budgetEvictsLeastRecentlyUsedAndSurvivesRestart() async throws {
  let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: dir) }
  let files = FakeFiles()
  let size = await files.content.count
  let cache = DocumentCache(directory: dir, budget: 2 * size)
  let keys = (0..<3).map {
    CacheIdentity(
      profile: UUID(), account: "reader", fingerprint: String($0), path: "/notes/report.md")
  }
  for key in keys.prefix(2) { _ = try await cache.load(key, files: files, limit: size) }
  #expect(await cache.cached(keys[0]) != nil)
  _ = try await cache.load(keys[2], files: files, limit: size)
  let reopened = DocumentCache(directory: dir, budget: 2 * size)
  #expect(await reopened.cached(keys[0]) != nil)
  #expect(await reopened.cached(keys[1]) == nil)
  #expect(await reopened.cached(keys[2]) != nil)
}

@Test func failedCacheWriteStillOpensTheDocument() async throws {
  let blocker = URL.temporaryDirectory.appending(path: UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: blocker) }
  // A regular file where the cache folder should be makes every cache write fail.
  try Data().write(to: blocker)
  let files = FakeFiles()
  let size = await files.content.count
  let cache = DocumentCache(directory: blocker)
  let key = CacheIdentity(
    profile: UUID(), account: "reader", fingerprint: "test", path: "/notes/report.md")
  let file = try await cache.load(key, files: files, limit: size)
  #expect(file.data.count == size)
  #expect(await cache.cached(key) == nil)
}

@Test(.timeLimit(.minutes(1))) @MainActor func queuedTrustCannotReplacePinOrStrandWaiter() async throws {
  let pins = PreferenceStore<[String: Identity]>(url: nil, initial: [:])
  try pins.load()
  let auth = SignIn(Profile(host: "example.invalid", account: "reader"), pins)
  let key = Identity(algorithm: "test", fingerprint: "one")
  let a = Task { await auth.verify(key) }
  _ = try await waitFor { auth.prompt }
  let b = Task { await auth.verify(.init(algorithm: "test", fingerprint: "two")) }
  await Task.yield()
  try auth.trust()
  #expect(await a.value)
  #expect(await b.value == false)
  #expect(auth.prompt == nil)
}

@Test func messagesAndEndpoints() throws {
  let errors: [TransportError] = [
    .unreachable, .hostKeyRefused, .hostKeyChanged(.init(type: "test", fingerprint: "changed")),
    .signInRefused([]), .algorithmMismatch([]), .sftpUnavailable, .forwardingProhibited,
    .connectionRefused, .cancelled, .invalidEndpoint, .disconnected,
  ]
  let messages = errors.map { $0.message(for: "example.invalid") }
  #expect(Set(messages).count == errors.count)
  #expect(messages.filter { $0.contains("Tailscale") }.count == 1)
  for value in ["ssh -p 2222 reader@host", "reader@host:2222"] {
    let endpoint = try HostEndpoint(value)
    #expect(endpoint.account == "reader" && endpoint.host == "host" && endpoint.port == 2222)
  }
  #expect(try HostEndpoint("host").account == nil)
  #expect(try HostEndpoint("reader@host").port == 22)
}

@Test(.timeLimit(.minutes(1))) @MainActor func contributionsFollowTheirHostRealm() async throws {
  let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: dir) }
  let demo = try DemoHost()
  let core = try MobileComposition(directory: dir, cache: dir.appending(path: "cache"), plugins: MobileComposition.plugins) { _, _, _ in
    demo
  }
  do {
    let profile = try await demo.install(in: core)
    core.demand.show(profile.id, in: UUID())
    let reader = try await waitFor { core.runtime.service(Readers.self, realm: profile.realm) }
    let prefs = core.profiles
    let doc = try await reader.open(DemoHost.image)
    #expect(doc.details["Prompt"]?.contains("poster") == true)
    let locations = core.runtime.contributions(Locations.self, realm: profile.realm)
    let actions = core.runtime.contributions(ReaderKeys.FileActions.self, realm: profile.realm)
    let sections = core.runtime.contributions(Sections.self, realm: profile.realm)
    let fav = try #require(actions.entries.first { $0.id == "pin-place" })
    let places = prefs.value.places(for: profile.id).map(\.path)
    let shown = ViewerFile(id: doc.path, name: doc.title, kind: "image", place: .host(source: "", path: doc.path), size: 0,
                           modified: nil, stamp: "")
    try await fav.run(FileActionContext(scope: .row(shown), placement: .rowMenu(order: 2, separatorBefore: false),
                                        host: TestActionHost()))
    #expect(prefs.value.places(for: profile.id).map(\.path) == places + [doc.path])
    // The actions sit where their placements say: the menu shows Unpin, now pinned, then Open; a tap on the row opens;
    // the reader's bar has Pin alone, with its symbol.
    let registry = FileActionRegistry(actions.entries)
    let context = FileActionContext(scope: .row(shown), placement: .rowMenu(order: 0, separatorBefore: false), host: TestActionHost())
    let row = registry.rowMenu { FileActionContext(scope: .row(shown), placement: $0, host: TestActionHost()) }
    #expect((row.items + [row.primary].compactMap { $0 }).map { $0.action.title($0.context) } == ["Unpin", "Open"])
    #expect(registry.items(for: .primary).map(\.action.id) == ["open"])
    #expect(registry.items(for: .viewerBar(order: 0)).map(\.action.id) == ["pin-place"])
    #expect(fav.symbol?(context) == "pin.fill")
    #expect(
      sections.entries.sorted { $0.order < $1.order }.map(\.id) == [
        "continue", "places", "recent", "services",
      ])
    #expect(
      locations.entries.first { $0.id == "prompt" }?.resolve("prompt:poster") == .path(doc.path))
    // The text kept is Prompt Search's shared text, as RelayBar's library search reads it: here the PNG's text chunks.
    let chunks = PNGTextReader.read(data: doc.file.data)
    let expected = await PromptText.read(companions: [String](), read: { $0 }, chunks: { chunks }).text
    #expect(!expected.isEmpty)
    #expect(doc.promptText == expected)
    #expect(prefs.value.prompts?[profile.id]?[doc.path] == PromptSearchFeature.kept(doc))
    #expect(PromptSearchFeature.kept(doc)?.contains(String(expected.prefix(4096))) == true)
    #expect(
      [0, DocumentCache.thumbnailSourceLimit].contains(
        core.runtime.service(ThumbnailLimit.self, realm: profile.realm) ?? -1)
    )
    #expect(core.runtime.service(Formats.self)?.descriptor(for: "report.ipynb") != nil)
    #expect(core.runtime.service(Formats.self)?.descriptor(for: "report.tsv") != nil)
    #expect(core.runtime.contributions(Pages.self).entries.count == 6)
    #expect(PaperAppearance.form(core.runtime.placements) == .paper)
    // What the host's screens draw: the catalog both read gives paper, and Places lists the pinned document.
    let catalog = core.catalog(for: profile)
    #expect(catalog.form == .paper)
    #expect(catalog.canPin && prefs.value.places(for: profile.id).map(\.path).contains(doc.path))
    // What Places reads, the host workspace's pinned list, holds the document.
    let screen = { HostWorkspace(
      core: core, profile: profile, profiles: core.profiles, initialRoute: nil, choose: { _ in }, resume: { _, _ in },
      add: { _ in }, settings: {}, hosts: {}, questions: ActionQuestions()) }
    #expect(screen().pinned.map(\.path).contains(doc.path))
    #expect(core.runtime.service(Formats.self)?.descriptor(for: "file.json") != nil)
    try prefs.update { value in
      for option in MobileComposition.plugins.descriptors { value.plugins.set(option, enabled: false) }
    }
    await core.runtime.settled()
    #expect(PaperAppearance.form(core.runtime.placements) == .standard)
    #expect(!core.declarations(for: profile).declares(MobileDeclarations.PinsPlaces.self))
    // With every plugin off the screens draw the standard form and Places lists nothing, from the same catalog.
    #expect(catalog.form == .standard)
    #expect(!catalog.canPin)
    #expect(screen().pinned.isEmpty, "what Places reads lists nothing")
    #expect(!locations.entries.contains { $0.id == "prompt" })
    #expect(!actions.entries.contains { $0.id == "pin" })
    #expect(core.runtime.service(ThumbnailLimit.self, realm: profile.realm) == nil)
    #expect(core.runtime.service(Formats.self)?.descriptor(for: "report.ipynb") == nil)
    #expect(core.runtime.service(Formats.self)?.descriptor(for: "report.tsv")?.id == "text")
  } catch {
    await core.runtime.shutdown()
    throw error
  }
  await core.runtime.shutdown()
}

@Test func compressedPNGText() throws {
  let data = try #require(
    Data(
      base64Encoded:
        "iVBORw0KGgoAAAAUelRYdEF1dGhvcgAAeJxLTkx7CQAEaAIUZHoqJgAAAB1pVFh0UHJvbXB0AAEAZW4AAHicS8opTVV4tnU7ABAWBBtRURDvAAAAAElFTkSuQmCC"
    ))
  #expect(PNGTextReader.read(data: data) == ["Author": "café", "Prompt": "blue 海"])
}

@Test(.timeLimit(.minutes(1))) @MainActor func passwordAndTrustRequestsShareAQueue() async throws {
  let pins = PreferenceStore<[String: Identity]>(url: nil, initial: [:])
  try pins.load()
  let auth = SignIn(
    Profile(host: "example.invalid", account: "reader"), pins, savedPassword: { _ in nil })
  let password = Task { try await auth.password() }
  _ = try await waitFor { auth.prompt }
  let identity = Identity(algorithm: "test", fingerprint: "key")
  let trust = Task { await auth.verify(identity) }
  await Task.yield()
  #expect(auth.prompt == .password)
  try auth.submit("fixture", remember: false)
  #expect(try await password.value == "fixture")
  _ = try await waitFor { auth.prompt == .trust(identity) ? true : nil }
  let second = Task { try await auth.password() }
  await Task.yield()
  auth.cancel()
  #expect(await trust.value == false)
  await #expect(throws: CancellationError.self) { try await second.value }
}

@Test @MainActor func compositionRootReleasesWhileRuntimeLives() async throws {
  let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: directory) }
  var core: MobileComposition? = try MobileComposition(
    directory: directory, cache: directory.appending(path: "cache"), plugins: MobileComposition.plugins)
  let runtime = try #require(core?.runtime)
  await runtime.settled()
  let released = { [weak core] in core == nil }
  core = nil
  #expect(released())
  await runtime.shutdown()
}

@Test func cachedThumbnailNeedsNoSecondTransfer() async throws {
  let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: directory) }
  let cache = DocumentCache(directory: directory)
  let demo = try DemoHost()
  let key = CacheIdentity(
    profile: UUID(), account: "reader", fingerprint: "test", path: DemoHost.image)
  let stamp = try demo.stat(key.path)
  let thumbnail = try #require(
    try await cache.thumbnail(key, files: demo, stamp: stamp, limit: 2 << 20))
  // This service cannot serve the image. A second lookup must use the indexed thumbnail.
  let reopened = DocumentCache(directory: directory)
  #expect(
    try await reopened.thumbnail(key, files: FakeFiles(), stamp: stamp, limit: 2 << 20) == thumbnail
  )
}

@Test @MainActor func htmlAssetsStayInResolvedDocumentFolder() async throws {
  let files = FakeFiles()
  let page = DocumentSchemeHandler(path: "/notes/report.html", html: "", files: files, folderOnly: true)
  let good = try #require(URL(string: "art.png", relativeTo: page.scheme.mainURL)?.absoluteURL)
  _ = try await page.answer(URLRequest(url: good))
  _ = try await page.answer(URLRequest(url: good))
  for target in ["link.png", "../other.png"] {
    let url = try #require(URL(string: target, relativeTo: page.scheme.mainURL)?.absoluteURL)
    await #expect(throws: URLError.self) {
      try await page.answer(URLRequest(url: url))
    }
  }
  #expect(await files.reads == 1)
}

@Test(.timeLimit(.minutes(1))) @MainActor func endpointPinsAreSharedAndConflictsNameTheProfile() async throws {
  let owner = Profile(host: "server.example.", account: "first")
  let guest = Profile(host: "SERVER.example", account: "second")
  let key = Identity(algorithm: "test", fingerprint: "one")
  let changed = Identity(algorithm: "test", fingerprint: "two")
  let pins = PreferenceStore<[String: Identity]>(url: nil, initial: [:])
  try pins.load()
  let auth = SignIn(guest, pins, profiles: { [owner, guest] })
  let pending = Task { await auth.verify(changed) }
  _ = try await waitFor { auth.prompt }
  try pins.update { $0[owner.id.uuidString] = key }
  try auth.trust()
  #expect(await pending.value == false)
  #expect(auth.failureReason?.contains(owner.account + "@" + owner.host) == true)
  #expect(auth.prompt == nil && pins.value[guest.id.uuidString] == nil)
  let retry = SignIn(guest, pins, profiles: { [owner, guest] })
  #expect(await retry.verify(key))
  #expect(retry.prompt == nil && pins.value[guest.id.uuidString] == key)
}

@Test @MainActor func lockedCredentialsAndReadOnlyKeyLookup() async throws {
  let keys = EnclaveKeys(read: { _ in nil })
  #expect(try await keys.existingKey() == nil)
  let profile = Profile(host: "host.example", account: "reader")
  let pins = PreferenceStore<[String: Identity]>(url: nil, initial: [:])
  var locked = true
  let auth = SignIn(
    profile, pins,
    savedPassword: { _ in
      if locked { throw KeychainReadError.locked }
      return Data("fixture".utf8)
    })
  await #expect(throws: KeychainReadError.locked) { try await auth.password() }
  #expect(auth.failureReason == KeychainReadError.locked.localizedDescription)
  locked = false
  #expect(try await auth.password() == "fixture")
  let signer = EnclaveKeys(read: { _ in throw KeychainReadError.locked })
  await #expect(throws: KeychainReadError.locked) { try await auth.signingKey(signer) }
}

@Test @MainActor func legacyFavouritesMigrateOnLoad() async throws {
  let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: folder) }
  let host = UUID()
  let store = PreferenceStore(
    url: folder.appending(path: "preferences.json"), initial: Preferences())
  try store.load()
  try store.update { $0.favourites = [host: ["/notes/a.md", "/notes/b.md"]] }
  let core = try MobileComposition(
    directory: folder, cache: folder.appending(path: "cache"), plugins: MobileComposition.plugins, keys: DemoKeys())
  await core.runtime.settled()
  let prefs = core.profiles
  #expect(prefs.value.places(for: host).map(\.path) == ["/notes/a.md", "/notes/b.md"])
  #expect(prefs.value.favourites == nil)
  let reopened = PreferenceStore(url: store.url, initial: Preferences())
  try reopened.load()
  #expect(reopened.value == prefs.value)
  await core.runtime.shutdown()
}

@Test func unpinningTheCurrentPlaceClearsIt() throws {
  let host = UUID()
  var prefs = Preferences()
  let place = Place(path: "/notes", directory: true)
  prefs.togglePin(place, host: host)
  prefs.select(place, host: host)
  let saved = try JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(prefs))
  #expect(saved.currentPlaces?[host] == place.path)
  prefs.togglePin(place, host: host)
  #expect(prefs.currentPlaces?[host] == nil)
}

@Test func locationCompletesHomeAndDescendsIntoFolder() async throws {
  let demo = try DemoHost()
  let source = completePath
  let runs = try #require(try await source("~/ru", nil, demo).first)
  #expect(runs.input == "~/runs/")
  let study = try #require(try await source(runs.input, nil, demo).first)
  let entries = try await source(study.input, nil, demo)
  #expect(entries.first?.place.directory == true)
  #expect(entries.last?.place.directory == false)
  #expect(entries.contains { $0.place.path == DemoHost.report })
}

/// The preference document as build 44 and earlier wrote it, with each plugin's per-host values at the top level.
private struct Build44Preferences: Encodable {
  var hosts: [Profile] = []
  var history: [Visit] = []
  var pinnedPlaces: [UUID: [Place]]?
  var pinnedServices: [UUID: [ServiceAddress]]?
  var serviceTitles: [UUID: [UInt16: String]]?
  var localhostChoices: [UUID: [UInt16: Bool]]?
  var prompts: [UUID: [String: String]]?
  var destinations: [UUID: Set<Destination>]?
  var certificates: [UUID: [Destination: CertificateInfo]]?
  var plugins = PluginChoices()
  var hostPlugins: [UUID: PluginChoices]?
}

@Test func aDocumentSavedBeforePluginSettingsLoadsEveryHostsValuesAndForgetsThemWithTheHost() throws {
  let host = Profile(host: "host", account: "account"), other = UUID()
  let destination = Destination(name: "printer", port: 443)
  let certificate = CertificateInfo(subject: "printer", fingerprint: "AA:BB")
  var old = Build44Preferences(hosts: [host])
  old.pinnedPlaces = [host.id: [Place(path: "/notes", directory: true)], other: [Place(path: "/runs", directory: nil)]]
  old.pinnedServices = [host.id: [ServiceAddress(port: 8888, path: "/lab")]]
  old.serviceTitles = [host.id: [8888: "JupyterLab"]]
  old.localhostChoices = [host.id: [5173: true]]
  old.prompts = [host.id: ["/a.png": "a cat"]]
  old.destinations = [host.id: [destination]]
  old.certificates = [host.id: [destination: certificate]]
  var prefs = try JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(old))
  #expect(prefs.pinnedPlaces == old.pinnedPlaces)
  #expect(prefs.pinnedServices == old.pinnedServices)
  #expect(prefs.serviceTitles == old.serviceTitles)
  #expect(prefs.localhostChoices == old.localhostChoices)
  #expect(prefs.prompts == old.prompts)
  #expect(prefs.destinations == old.destinations)
  #expect(prefs.certificates == old.certificates)
  // Saved again, the values are the plugins' own and the former keys are gone.
  let saved = try JSONEncoder().encode(prefs)
  let keys = Set((try JSONSerialization.jsonObject(with: saved) as? [String: Any] ?? [:]).keys)
  #expect(keys.isDisjoint(with: [
    "pinnedPlaces", "pinnedServices", "serviceTitles", "localhostChoices", "prompts", "destinations", "certificates",
  ]))
  #expect(keys.contains("pluginSettings"))
  #expect(try JSONDecoder().decode(Preferences.self, from: saved) == prefs)
  prefs.forget(host: host.id)
  #expect(prefs.pinnedPlaces == [other: [Place(path: "/runs", directory: nil)]])
  #expect(prefs.pinnedServices == [:] && prefs.serviceTitles == [:] && prefs.localhostChoices == [:])
  #expect(prefs.prompts == [:] && prefs.destinations == [:] && prefs.certificates == [:])
  #expect(prefs.pluginSettings.scopes(PromptSearchSettings.self).isEmpty)
}

/// A file action host that does nothing but answer no; it opens nothing, as a row's Open would.
@MainActor final class TestActionHost: FileActionHost, FileOpening {
  var targets: [ViewerFile] = []
  var shownFile: ViewerFile?
  var session: (any ViewerSession)?
  var isBusy = false
  func holds(_ condition: ActionCondition, at placement: FileActionPlacement) -> Bool { true }
  func confirm(_ question: ActionConfirmation) async -> Bool { false }
  func report(_ error: Error) {}
  func service<Service>(_ type: Service.Type) -> Service? { self as? Service }
  func openTitle(_ context: FileActionContext) -> String { "Open" }
  func canOpen(_ context: FileActionContext) -> Bool { true }
  func open(_ context: FileActionContext) {}
}

/// The mobile reader's scheme, byte for byte: no headers, the HTML page's content security policy in the page, and
/// the budget an HTML page is held to; a Markdown page's pictures have none, as before the budget was shared.
@Test @MainActor func theMobileSchemeKeepsItsPolicyAndPlainAnswers() async throws {
  let policy = MobileScheme.policy
  #expect(policy.scheme == "relay-document" && policy.headers == nil && policy.metaPolicy == nil)
  #expect(policy.budget.requests == 128 && policy.budget.bytes == 64 << 20)
  #expect(MobileScheme.markdownPolicy.budget.requests == .max && MobileScheme.markdownPolicy.budget.bytes == .max)
  #expect(MobileScheme.htmlPolicy(internet: false).metaPolicy
    == "default-src 'none'; img-src data: relay-document:; style-src 'unsafe-inline' relay-document:; font-src data: relay-document:; script-src 'unsafe-inline' relay-document:; media-src relay-document:; connect-src relay-document:; frame-src 'none'; form-action 'none'; base-uri 'none'; worker-src 'none'; webrtc 'block'")
  #expect(MobileScheme.htmlPolicy(internet: true).metaPolicy
    == "default-src 'none'; img-src data: relay-document: https: http:; style-src 'unsafe-inline' relay-document: https: http:; font-src data: relay-document: https: http:; script-src 'unsafe-inline' relay-document: https: http:; media-src relay-document: https: http:; connect-src relay-document: https: http:; frame-src 'none'; form-action 'none'; base-uri 'none'; worker-src 'none'; webrtc 'block'")
  #expect(MobileScheme.htmlPolicy(internet: false).page("<p>x</p>")
    == "<!doctype html><meta charset=\"utf-8\"><meta http-equiv=\"Content-Security-Policy\" content=\""
      + MobileScheme.htmlPolicy(internet: false).metaPolicy! + "\"><p>x</p>")

  let page = DocumentSchemeHandler(path: "/notes/report.html", html: "<p>x</p>", files: FakeFiles(), folderOnly: true)
  #expect(page.policy.budget.requests == 128)
  let (main, data) = try #require(try await page.answer(URLRequest(url: page.scheme.mainURL)))
  #expect(!(main is HTTPURLResponse) && main.mimeType == "text/html" && main.textEncodingName == "utf-8")
  #expect(data == Data("<p>x</p>".utf8))
  let image = try #require(URL(string: "art.png", relativeTo: page.scheme.mainURL)?.absoluteURL)
  let (picture, _) = try #require(try await page.answer(URLRequest(url: image)))
  #expect(!(picture is HTTPURLResponse) && picture.mimeType == "image/png" && picture.textEncodingName == nil)
  #expect(DocumentSchemeHandler(path: "/notes/a.md", html: "", files: nil).policy.budget.requests == .max)
}

/// The plugins keep the ids build 44 saved its choices under, so the app's and each host's choices written by build 44
/// read as before: every plugin build 44 had, flipped from its default for the app, and back again for one host. A
/// plugin added since is not in such a file and is not asked about.
@Test func build44PluginChoicesLoadForTheAppAndEachHost() throws {
  let build44 = [
    "data-saver", "delete-undo", "favorites", "file-search", "host-network", "html-scripts", "localhost", "log-follow",
    "more-images", "notebook-preview", "paper", "pinned-services", "prompt-search", "service-labels", "table-preview",
  ]
  let plugins = try build44.map { id in
    try #require(MobileComposition.plugins.descriptors.first { $0.id == id || $0.formerIDs.contains(id) }, "\(id)")
  }
  let host = Profile(host: "host", account: "account")
  // Saved under the ids build 44 wrote.
  let app = Dictionary(uniqueKeysWithValues: zip(build44, plugins).map { ($0, !$1.isOnByDefault) })
  let own = Dictionary(uniqueKeysWithValues: zip(build44, plugins).map { ($0, $1.isOnByDefault) })
  // Choices as build 44 encoded them: a plain object of ids.
  func choices(_ overrides: [String: Bool]) throws -> PluginChoices {
    try JSONDecoder().decode(PluginChoices.self, from: JSONSerialization.data(withJSONObject: overrides))
  }
  var old = Build44Preferences(hosts: [host])
  old.plugins = try choices(app)
  old.hostPlugins = [host.id: try choices(own)]
  let prefs = try JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(old))
  for plugin in plugins {
    #expect(prefs.plugins.isEnabled(plugin) == !plugin.isOnByDefault, "\(plugin.id)")
    #expect(prefs.enabled(plugin, host: host.id) == plugin.isOnByDefault, "\(plugin.id)")
    #expect(prefs.enabled(plugin, host: UUID()) == !plugin.isOnByDefault, "\(plugin.id)")
  }
}
