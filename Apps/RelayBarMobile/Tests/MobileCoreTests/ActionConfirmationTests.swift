import Foundation
import ReaderCore
import Testing

@testable import MobileCore
@testable import MobileUI

/// Delete… on a folder's row asks as the app asks, through the folder screen's own row actions: a destructive question
/// naming the file, answered in the app's dialog. No answers no and removes nothing; yes starts the removal with its
/// five seconds to undo, which the test stops at. A screen that goes away with the question open answers no, so the
/// action waiting on it ends.
@Test(.timeLimit(.minutes(1))) @MainActor func deleteAsksTheAppsQuestionAndStopsAtTheDecision() async throws {
  let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: directory) }
  let demo = try DemoHost()
  let core = try MobileComposition(
    directory: directory, cache: directory.appending(path: "cache"), readerPlugins: MobileComposition.readerPlugins,
    keys: DemoKeys()
  ) { _, _, _ in demo }
  let profile = try await demo.install(in: core)
  core.demand.show(profile.id, in: UUID())
  await core.runtime.settled()
  try core.profiles.update { $0.plugins.set(deletePlugin, enabled: true) }
  await core.runtime.settled()
  let registry = FileActionRegistry(core.runtime.contributions(ReaderKeys.FileActions.self, realm: profile.realm).entries)
  var started: [String] = []
  let questions = ActionQuestions()
  var row = FileRow(name: (DemoHost.report as NSString).lastPathComponent, stamp: FileStamp(size: 7, modified: 1, directory: false))
  row.remove = {}
  let (scope, host) = FolderScreen.rowActions(
    DemoHost.report, row: row, kinds: core.kinds, host: profile.id, questions: questions,
    opening: RowOpening(open: {}, page: { _ in }), remove: { started.append($0.path) }, failure: { _ in })
  let delete = try #require(MobileActionHost.rowMenu(registry, scope, host: host).first { $0.action.role == .destructive })
  #expect(delete.action.title(delete.context) == "Delete…")

  func asking() async throws -> Task<Void, Error> {
    let task = Task { @MainActor in try await delete.action.run(delete.context) }
    for _ in 0..<1_000 where questions.question == nil { await Task.yield() }
    #expect(questions.question == RowRemoval.question(DemoHost.report))
    #expect(questions.question?.isDestructive == true)
    #expect(questions.question?.subject == DemoHost.report)
    return task
  }
  let declined = try await asking()
  questions.reply(false)
  try await declined.value
  #expect(started.isEmpty, "No removes nothing")

  let agreed = try await asking()
  questions.reply(true)
  try await agreed.value
  #expect(started == [DemoHost.report], "yes starts the removal, with its time to undo")

  let left = try await asking()
  questions.dismissed()
  try await left.value
  #expect(questions.question == nil)
  #expect(started == [DemoHost.report], "a screen that went away answered no")
  await core.runtime.shutdown()
}
