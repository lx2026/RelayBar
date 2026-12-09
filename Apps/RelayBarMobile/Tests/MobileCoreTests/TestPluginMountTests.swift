import Foundation
import ReaderCore
import Testing

@testable import MobileCore

/// The test-only plugin mounted through the mobile app's own reader plugins input, as the app mounts its list
/// (`MobileComposition.readerPlugins`): a host's file of its kind is listed with the plugin's icon, the way a folder
/// row asks the reader. Opening it in the plugin's own viewer needs the stage to take viewers that plugins contribute
/// (Task 120, design §3, stage step 2); until then that check is a known issue.
@Test(.timeLimit(.minutes(1))) @MainActor func aTestOnlyPluginMountedThroughThePluginsInputListsItsKind() async throws {
  let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: directory) }
  let path = DemoHost.folder + "/notes." + SampleKindPlugin.ext
  let demo = try DemoHost(extra: [path: Data("sample".utf8)])
  let core = try MobileComposition(
    directory: directory, cache: directory.appending(path: "cache"),
    readerPlugins: MobileComposition.readerPlugins + [SampleKindPlugin.plugin], keys: DemoKeys()
  ) { _, _, _ in demo }
  let profile = try await demo.install(in: core)
  let demand = core.demand
  let readers = core.runtime.port(Readers.self, realm: profile.realm)
  demand.show(profile.id, in: UUID())
  for await ready in readers.$value.map({ @Sendable in $0 != nil }).values where ready { break }
  let reader = try #require(readers.value)

  let listed = try #require(try demo.list(DemoHost.folder).first { $0.name == "notes." + SampleKindPlugin.ext })
  let kind = reader.kind(of: listed.name)
  #expect(kind.id == SampleKindPlugin.kind.id)
  #expect(kind.listGlyph == "testtube.2")
  #expect(KindCatalog.chip(forName: listed.name, definition: kind.definition) == "SMPL")
  #expect(kind.definition.words("SMPL") == "SMPL sample")
  #expect(reader.kind(of: "plain.md").id == "markdown", "the plugin takes nothing else")

  await withKnownIssue("Task 120 stage step 2 (design §3): the stage opens a file in a viewer a plugin contributes") {
    let document = try await reader.open(path)
    #expect(document.kind.id == SampleKindPlugin.kind.id)
    #expect(document.kind.viewer == SampleKindPlugin.viewer)
  }
  await core.runtime.shutdown()

  #expect(try SampleKindPlugin.productionFilesNamingIt(sources: sources) == [])
}

/// A document opened as one of the app's formats reads its kind, its descriptor, its offline limit and whether Log
/// Follow offers to follow it from the catalog of the reader plugins the app mounts, not from the built-in catalog: a
/// test-only plugin's text extension opens as text, with the mounted catalog's facts.
@Test(.timeLimit(.minutes(1))) @MainActor func aFormatReadsTheCatalogOfTheMountedPlugins() async throws {
  let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: directory) }
  let path = DemoHost.folder + "/notes." + SampleKindPlugin.textExt
  let demo = try DemoHost(extra: [path: Data("sample text".utf8)])
  let core = try MobileComposition(
    directory: directory, cache: directory.appending(path: "cache"),
    readerPlugins: MobileComposition.readerPlugins + [SampleKindPlugin.textPlugin], keys: DemoKeys()
  ) { _, _, _ in demo }
  let profile = try await demo.install(in: core)
  let readers = core.runtime.port(Readers.self, realm: profile.realm)
  core.demand.show(profile.id, in: UUID())
  for await ready in readers.$value.map({ @Sendable in $0 != nil }).values where ready { break }
  let reader = try #require(readers.value)

  let document = try await reader.open(path)
  #expect(document.format == .text)
  #expect(document.kind === core.kinds.facts("text"), "the mounted catalog's facts, not the built-in catalog's")
  #expect(document.kind !== BuiltInKinds.catalog.facts("text"))
  #expect(canFollow(path, kinds: core.kinds), "Log Follow follows a text file of a mounted plugin's extension")
  #expect(!canFollow(path), "the built-in catalog alone does not know the extension")
  #expect(Format.text.descriptor(.all(core.kinds)).extensions.contains(SampleKindPlugin.textExt))
  #expect(Format.text.offlineLimit(in: core.kinds) == Format.text.offlineLimit)
  #expect(Format.text.viewer(in: core.kinds) == .page)
  await core.runtime.shutdown()

  // No production code builds or reads a catalog of the built-in extensions alone.
  let files = (FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil)?.compactMap { $0 as? URL } ?? [])
    .filter { $0.pathExtension == "swift" }
  #expect(files.count > 30)
  let reads = try files.filter { url in
    let text = try String(contentsOf: url, encoding: .utf8)
    return text.range(of: #"BuiltInKinds\.catalog|KindCatalog\(extensions:\s*BuiltInKinds"#, options: .regularExpression) != nil
  }.map(\.lastPathComponent)
  #expect(reads == [], "production code reads the built-in catalog alone")
}

private let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
  .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Sources")
