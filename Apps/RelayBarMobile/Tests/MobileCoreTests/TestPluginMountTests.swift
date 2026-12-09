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
  let demand = try #require(core.runtime.service(Demand.self))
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

private let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
  .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Sources")
