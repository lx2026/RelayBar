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

/// Comments as a page tool on mobile: it asks for a sheet, the editor for the passage chosen or the list, and its
/// contribution draws each sheet for the tool it made.
@MainActor private final class MobileCommentsTool: PageTool {
  let comments: ReaderComments
  init(_ comments: ReaderComments) { self.comments = comments }
  func attach(_ host: any PageToolHost) {}
  func detach() {}
  func receive(_ message: String, body: [String: Any]) {}
  var contextMenu: [ToolMenuItem] { [] }
  var toolbar: [ToolbarItemModel] { [] }
  var leaveGuard: LeaveGuard? { nil }
  var editing: EditingFocus? { nil }
  var changes: AnyPublisher<Void, Never> { comments.objectWillChange.map { _ in }.eraseToAnyPublisher() }
  var sheet: ToolSheet? {
    if comments.draft != nil { return ToolSheet(id: "editor") }
    return comments.listed ? ToolSheet(id: "list") : nil
  }
  func dismiss(_ sheet: ToolSheet) {
    if sheet.id == "editor" { comments.draft = nil } else { comments.listed = false }
  }
}

@MainActor private final class MobileActions: FileActionHost {
  var targets: [ViewerFile] = []
  var shownFile: ViewerFile?
  var session: (any ViewerSession)?
  var isBusy = false
  var coversLibrary = false
  var answer = false
  var asked: [ActionConfirmation] = []
  func confirm(_ question: ActionConfirmation) async -> Bool { asked.append(question); return answer }
  func report(_ error: Error) {}
  func open(_ target: FileActionContext.Target) {}
  func show(_ file: ViewerFile, page: String) {}
  func canRemove(_ target: FileActionContext.Target) -> Bool { false }
  func remove(_ target: FileActionContext.Target, commit: @escaping @MainActor @Sendable () throws -> Void) {}
}

@Test @MainActor func mobileCommentsIsAPageToolThatPresentsItsOwnSheets() {
  let comments = ReaderComments()
  let contribution = PageToolContribution(
    id: "comments", viewers: [.page],
    make: { _ in MobileCommentsTool(comments) },
    views: PageToolViews(sheet: { tool, sheet in
      sheet.id == "editor"
        ? AnyView(ReaderCommentEditor(quote: "", bodyText: "", comments: tool.comments, save: { _ in true }))
        : AnyView(ReaderCommentList(comments: tool.comments))
    }))
  let made = contribution.make(PageToolContext(actions: MobileActions(), report: { _ in }))
  #expect(made.tool.sheet == nil)
  comments.listed = true
  #expect(made.tool.sheet == ToolSheet(id: "list"))
  #expect(made.sheet?(ToolSheet(id: "list")) != nil)
  made.tool.dismiss(ToolSheet(id: "list"))
  #expect(comments.listed == false)
  #expect(made.overlay == nil && made.toolbar == nil)
}

@Test @MainActor func mobileRemoveHostAsksFirst() async throws {
  var removed = 0
  let removal = FileActionContribution(
    id: "remove-host", placements: [.mobileFileMenu(order: 1)], role: .destructive, title: { _ in "Remove" },
    confirmation: { _ in ActionConfirmation(title: "Remove this saved host?", confirm: "Remove", isDestructive: true) },
    perform: { _ in removed += 1 })
  let host = MobileActions()
  let context = FileActionContext(scope: .library, placement: .mobileFileMenu(order: 1), host: host)
  try await removal.run(context)
  #expect(removed == 0)
  host.answer = true
  try await removal.run(context)
  #expect(removed == 1)
  #expect(host.asked.count == 2)
}
