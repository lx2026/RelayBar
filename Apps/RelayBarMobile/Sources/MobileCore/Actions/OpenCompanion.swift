import Composition
import Foundation
import ReaderCore

/// Opens a file's companion, such as report.html beside report.md.
@MainActor public protocol CompanionOpening {
  /// The companions' names, in the order the row lists them.
  func companions(_ context: FileActionContext) -> [String]
  func openCompanion(_ name: String, _ context: FileActionContext)
}

extension MobileActions {
  /// Open <companion>, one for each companion, first in a document row's menu.
  package static let openCompanion = FileActionContribution(
    id: "open-companion", placements: [.rowMenu(order: 0, separatorBefore: false)],
    needs: [.service(CompanionOpening.self)],
    title: { context in "Open " + (context.variant ?? "") },
    variants: { context in context.service(CompanionOpening.self)?.companions(context) ?? [] },
    act: { context in
      if let name = context.variant { context.service(CompanionOpening.self)?.openCompanion(name, context) }
    })
}

extension Plugin {
  package static let openCompanion = Plugin.actions("open-companion", MobileActions.openCompanion)
}
