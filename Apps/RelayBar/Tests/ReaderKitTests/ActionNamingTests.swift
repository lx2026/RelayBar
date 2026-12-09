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
    await composition.runtime.settled()
    let registered = [false, true].flatMap { composition.fileActions(remote: $0).entries.map(\.id) }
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
  ]

  /// Literals equal to an action's id that mean something else where they are.
  static let allowances: [ActionNamingScan.Allowance] = [
    .init("Apps/RelayBar/Sources/RelayBar/InterfaceCheck.swift", "export", because: "a row of the interface check"),
    .init("Apps/RelayBar/Sources/RelayBar/InterfaceCheckDriver.swift", "export", because: "a row of the interface check"),
    .init("Apps/RelayBar/Sources/RelayBar/RemoteFileBroker.swift", "delete", because: "the broker's operation"),
    .init("Apps/RelayBar/Sources/RelayBar/RemoteFilesCheck.swift", "upload", because: "a step of the remote files check"),
    .init("Apps/RelayBar/Sources/RelayBar/RemoteFilesCheck.swift", "find", because: "a step of the remote files check"),
    .init("Apps/RelayBar/Sources/RelayBar/RemoteFilesCheck.swift", "delete", because: "a step of the remote files check"),
    .init("Apps/RelayBar/Sources/ReaderKit/Comments/DocumentComments.swift", "open", because: "a comment's status"),
    .init("Apps/RelayBar/Sources/ReaderKit/Services/ReaderComposition.swift", "delete", because: "a feature of the remote realm"),
    .init("Apps/RelayBar/Sources/ReaderKit/Services/ReaderComposition.swift", "archive", because: "a feature of the remote realm"),
    .init("Apps/RelayBar/Sources/ReaderKit/Store/LibraryStore.swift", "delete", because: "the broker's operation"),
    .init("Apps/RelayBar/Sources/ReaderKit/Store/LibraryStore.swift", "archive", because: "the broker's operation"),
    .init("Apps/RelayBar/Sources/ReaderKit/Store/LibraryStore+RowActions.swift", "delete", because: "the broker's operation"),
    .init("Apps/RelayBar/Sources/ReaderKit/Store/LibraryStore+RowActions.swift", "archive", because: "the broker's operation"),
  ] + sharedAllowances

  /// The shared package's, the same in both apps' scans.
  static let sharedAllowances: [ActionNamingScan.Allowance] = [
    .init("Packages/AppComposition/Sources/CompositionFixtures/DocumentReviewFixture.swift", "open", because: "a comment's status"),
    .init("Packages/AppComposition/Sources/Composition/PreferenceStore.swift", "previous", because: "a backup's extension"),
    .init("Packages/AppComposition/Sources/MarkdownRendering/ObsidianMarkdownCompatibility.swift", "open",
          because: "a kind of Markdown token"),
  ]
}
