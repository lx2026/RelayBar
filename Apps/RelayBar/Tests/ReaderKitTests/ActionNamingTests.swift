import CompositionFixtures
import Foundation
import ReaderCore
import XCTest
@testable import ReaderKit

/// No host, screen or menu names an action: outside the files that define actions, by their paths, production code names
/// one only where a feature gives it, and holds no literal equal to an action's id, unless the literal means something
/// else in that file. The ids are the real registries' while the reader runs. A place runs what the actions declare.
@MainActor
final class ActionNamingTests: XCTestCase {
  func testNoProductionCodeOutsideTheActionsNamesAnAction() async throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("action-naming-\(UUID()).json")
    addTeardownBlock { try? FileManager.default.removeItem(at: url) }
    let composition = ReaderComposition(preferencesURL: url)
    try await composition.start()
    // Every plugin on, so the actions of a plugin that is off by default are scanned too.
    for plugin in ReaderTestHost.plugins.descriptors { try await composition.setPlugin(plugin, enabled: true) }
    await composition.runtime.settled()
    let registered = [false, true].flatMap { composition.fileActions(remote: $0).entries.filter { !$0.isReservation }.map(\.id) }
    await composition.stop()
    let ids = Set(registered).union(LibraryActions.reader.map(\.id))
    XCTAssertTrue(Set(registered).isSuperset(of: ["open", "delete", "export", "find", "pin-and-next", "escape", "select-mode"]))
    let found = try ActionNamingScan.namings(
      ids: ids, types: ["BuiltInActions", "LibraryActions", "MobileActions"], definitions: Self.definitions,
      folders: ["Apps/RelayBar/Sources", "Packages/AppComposition/Sources"], allowing: Self.allowances)
    XCTAssertEqual(found, [], "production code names an action outside the files that define actions")
  }

  /// The scan catches each way of naming an action without spelling its type, and flags nothing else.
  func testTheScanCatchesEachDodge() throws {
    XCTAssertEqual(try ActionNamingScan.missedDodges(), [])
  }

  /// The files that define actions, by path.
  static let definitions: Set<String> = [
    "Packages/AppComposition/Sources/ReaderCore/BuiltInActions.swift", "Apps/RelayBar/Sources/ReaderKit/Actions/LibraryActions.swift",
    // Each app's File Actions' keys, declared with the actions they belong to, where both apps read them.
    "Packages/AppComposition/Sources/ReaderCore/Plugins/FileActionsKeys.swift",
  ]

  /// Literals equal to an action's id that mean something else where they are, each in the declaration or call that
  /// holds it.
  static let allowances: [ActionNamingScan.Allowance] = [
    .init("Apps/RelayBar/Sources/RelayBar/InterfaceCheck.swift", "export", in: "\"export\"]",
          because: "the last of the interface check's stages"),
    .init("Apps/RelayBar/Sources/RelayBar/InterfaceCheckDriver.swift", "export", in: "report(\"export\"",
          because: "a row of the interface check"),
    .init("Apps/RelayBar/Sources/RelayBar/InterfaceCheckDriver.swift", "export", in: "returned(\"export\")",
          because: "a stage of the interface check"),
    .init("Apps/RelayBar/Sources/RelayBar/RemoteFileBroker.swift", "delete", in: "HostAssetInput(action: \"delete\"",
          because: "the broker's operation"),
    .init("Apps/RelayBar/Sources/RelayBar/RemoteFilesCheck.swift", "upload", in: "line(\"upload\"",
          because: "a step of the remote files check"),
    .init("Apps/RelayBar/Sources/RelayBar/RemoteFilesCheck.swift", "upload", in: "appendingPathComponent(\"upload\", isDirectory: true)",
          because: "the remote files check's own folder"),
    .init("Apps/RelayBar/Sources/RelayBar/RemoteFilesCheck.swift", "find", in: "line(\"find\"",
          because: "a step of the remote files check"),
    .init("Apps/RelayBar/Sources/RelayBar/RemoteFilesCheck.swift", "delete", in: "line(\"delete\"",
          because: "a step of the remote files check"),
  ] + ["upload", "find", "delete"].map {
    .init("Apps/RelayBar/Sources/RelayBar/RemoteFilesCheck.swift", $0, in: "[\"home\", \"list\", \"upload\"",
          because: "the remote files check's steps, in order")
  } + [
    .init("Apps/RelayBar/Sources/ReaderKit/Comments/DocumentComments.swift", "open", in: "case \"open\":",
          because: "a comment's status"),
    .init("Apps/RelayBar/Sources/ReaderKit/Services/ReaderComposition.swift", "delete", in: "FeatureNode(\"delete\")",
          because: "a feature of the remote realm"),
    .init("Apps/RelayBar/Sources/ReaderKit/Services/ReaderComposition.swift", "archive", in: "FeatureNode(\"archive\")",
          because: "a feature of the remote realm"),
    .init("Apps/RelayBar/Sources/ReaderKit/Store/LibraryStore.swift", "delete", in: "action == \"delete\"",
          because: "the broker's operation that `remoteAction` was asked for"),
    .init("Apps/RelayBar/Sources/ReaderKit/Store/LibraryStore.swift", "archive", in: "action == \"archive\"",
          because: "the broker's operation that `remoteAction` was asked for"),
    .init("Apps/RelayBar/Sources/ReaderKit/Store/LibraryStore+RowActions.swift", "delete", in: "remoteAction(\"delete\"",
          because: "the broker's operation"),
    .init("Apps/RelayBar/Sources/ReaderKit/Store/LibraryStore+RowActions.swift", "archive", in: "remoteAction(filter == .archive",
          because: "the broker's operation"),
  ] + sharedAllowances

  /// The shared package's, the same in both apps' scans.
  static let sharedAllowances: [ActionNamingScan.Allowance] = [
    .init("Packages/AppComposition/Sources/Composition/PreferenceStore.swift", "previous", in: "appendingPathExtension(\"previous\")",
          because: "a backup's extension"),
    .init("Packages/AppComposition/Sources/MarkdownRendering/ObsidianMarkdownCompatibility.swift", "open", in: "kind: \"open\"",
          because: "a kind of Markdown token"),
  ]
}
