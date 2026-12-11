import Combine
import Composition
import Foundation
import ReaderCore
import SwiftUI
import Testing

@testable import MobileCore
@testable import MobileUI

/// Mobile's comments and a file action written against ReaderCore's contracts, compiled and checked (Task 120, review
/// of B1, contracts). Nothing here is mounted: the features stay where they are.

@MainActor private final class MobileActions: FileActionHost {
  var targets: [ViewerFile] = []
  var shownFile: ViewerFile?
  var session: (any ViewerSession)?
  var isBusy = false
  func holds(_ condition: ActionCondition, at placement: FileActionPlacement) -> Bool { true }
  var answer = false
  var asked: [ActionConfirmation] = []
  func confirm(_ question: ActionConfirmation) async -> Bool { asked.append(question); return answer }
  func report(_ error: Error) {}
  func service<Service>(_ type: Service.Type) -> Service? { nil }
}

/// Comments is a tool on a page the app's plugins declare, with the reader's views for it, and it says Comment for a
/// passage chosen on the page.
@Test @MainActor func mobileCommentsIsAPageToolWithItsOwnViews() {
  let tools = PageTools(MobileComposition.plugins.pageTools)
  #expect(tools.made.map(\.definition.id) == [CommentsTool.id])
  #expect(tools.views(ReaderPageTools.views).map(\.views.id) == [CommentsTool.id])
  #expect(tools.contextMenu.isEmpty, "no passage is chosen")
}

@Test @MainActor func mobileRemoveHostAsksFirst() async throws {
  var removed = 0
  let removal = FileActionContribution(
    id: "remove-host", placements: [.rowMenu(order: 1, separatorBefore: false)], role: .destructive, title: { _ in "Remove" },
    confirmation: { _ in ActionConfirmation(title: "Remove this saved host?", confirm: "Remove", isDestructive: true) },
    perform: { _ in removed += 1 })
  let host = MobileActions()
  let context = FileActionContext(scope: .library, placement: .rowMenu(order: 1, separatorBefore: false), host: host)
  try await removal.run(context)
  #expect(removed == 0)
  host.answer = true
  try await removal.run(context)
  #expect(removed == 1)
  #expect(host.asked.count == 2)
}
