import AppKit
import Foundation
import PreviewSupport
import SwiftData
import XCTest
@testable import ReaderKit

/// No test can put a panel, an alert or Finder on the screen through the store: a store built as every test builds it
/// has the live panels, which go through RelayBar's screen effects (`ScreenEffects`), and each of them, Reveal in Finder, the folder panel and opening a file in another app is
/// refused in a test process before anything is shown, answering as a person who cancelled.
@MainActor
final class StorePanelsRefusalTests: XCTestCase {
  private func refusals(_ body: () -> Void) -> [String] {
    let seen = Seen()
    ScreenEffectRefusals.$witness.withValue({ seen.add($0) }) { body() }
    return seen.values
  }

  func testEveryPanelOfAStoreBuiltAsTestsBuildItIsRefused() throws {
    XCTAssertTrue(TestProcess.isRunning)
    let store = LibraryStore(defaults: UserDefaults(suiteName: "StorePanelsRefusal.\(UUID())")!)
    let panels = store.transfers.panels
    let photo = PhotoItem(id: "a.md", rootID: UUID(), url: URL(fileURLWithPath: "/fixture/a.md"), relativePath: "a.md",
                          folderRelativePath: "", name: "a.md", kind: BuiltInKinds.catalog.facts(forName: "a.md"),
                          fileSize: 1, createdAt: nil, modifiedAt: nil, fileIdentifier: nil)
    var answers: [Bool] = []
    let refused = refusals {
      answers.append(panels.chooseUploadFile() == nil)
      answers.append(panels.confirmUploadReplacement("a.md") == false)
      answers.append(panels.chooseFolderDownload("notes") == nil)
      answers.append(panels.chooseExportFile(photo) == nil)
      answers.append(panels.chooseExportFolder(photo) == nil)
      answers.append(panels.confirmExportReplacement(["a.md"]) == false)
      store.transfers.revealInFinder(URL(fileURLWithPath: "/tmp/a.md"))
      answers.append(store.runFolderPanel(ScreenEffects.Panel(.open, title: "Choose a folder", prompt: "Choose Folder")) == nil)
    }
    XCTAssertEqual(answers, Array(repeating: true, count: 7), "each answers as a person who cancelled")
    XCTAssertEqual(refused.count, 8, "each was refused, none shown: \(refused)")
    XCTAssertTrue(refused[6].hasPrefix("Finder showing"), refused[6])
  }

  /// Export Exact Copy… of a file on this Mac asks through the same panels as for a host's file, so it is refused too.
  func testExportingAFileOnThisMacAsksThroughThePanels() async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("StorePanelsRefusal-\(UUID())")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    try Data("# a".utf8).write(to: folder.appendingPathComponent("a.md"))
    let model = try ModelContainer(for: LibraryRootRecord.self, FavoriteRecord.self,
                                   configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    let store = LibraryStore(defaults: UserDefaults(suiteName: "StorePanelsRefusal.\(UUID())")!,
                             previews: ReaderComposition().startingWith(subfolders: false))
    await store.start(modelContext: model.mainContext)
    await store.openRoot(folder)
    try await waitUntil(seconds: 60, failing: "the folder was not listed") { store.visiblePhotos.count == 1 }
    store.select(store.visiblePhotos[0])
    try await waitUntil(seconds: 60, failing: "export was not offered") { store.transfers.canExport }
    let refused = refusals { store.transfers.exportSelected() }
    XCTAssertEqual(refused, ["the panel “Export”"])
    XCTAssertFalse(store.fileWork.isExporting)
    await store.shutdown()
    withExtendedLifetime(model) {}
  }
}

private final class Seen: @unchecked Sendable {
  private let lock = NSLock()
  private var list: [String] = []
  func add(_ value: String) { lock.withLock { list.append(value) } }
  var values: [String] { lock.withLock { list } }
}
