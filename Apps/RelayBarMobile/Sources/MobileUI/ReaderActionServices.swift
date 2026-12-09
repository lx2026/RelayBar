import Composition
import MobileCore
import ReaderCore
import SwiftUI

/// The reader screen's side of its file actions: what finding, commenting, saving, sharing and clearing highlights do
/// for the document on show. Each is asked through the action's service, so the screen names no action.
@MainActor struct ReaderActionServices: TextFinding, Commenting, FileExporting, FileSharing, HighlightClearing {
  /// The document takes Find: a page or a PDF.
  let findsText: Bool
  let openFind: () -> Void
  let canStepMatch: Bool
  let stepMatch: (Int) -> Void
  /// Text is chosen in the document, to comment on.
  let hasSelection: Bool
  let beginComment: () -> Void
  /// A search's highlights are on the document and were not cleared.
  let hasMarks: Bool
  let clearMarks: () -> Void
  /// Prepares the file for the share sheet (true) or Save to Files (false).
  let prepare: (Bool) -> Void

  func offersFind(_ context: FileActionContext) -> Bool { findsText }
  func canFind(_ context: FileActionContext) -> Bool { true }
  func find(_ context: FileActionContext) { openFind() }
  func canStepMatch(_ context: FileActionContext) -> Bool { canStepMatch }
  func stepMatch(_ context: FileActionContext, by offset: Int) { stepMatch(offset) }

  func offersComment(_ context: FileActionContext) -> Bool { hasSelection }
  func canComment(_ context: FileActionContext) -> Bool { true }
  func comment(_ context: FileActionContext) { beginComment() }

  func exportTitle(_ context: FileActionContext) -> String { "Save to Files" }
  func offersExport(_ context: FileActionContext) -> Bool { true }
  func canExport(_ context: FileActionContext) -> Bool { true }
  func isExporting(_ context: FileActionContext) -> Bool { false }
  func exportHelp(_ context: FileActionContext) -> String? { nil }
  func export(_ context: FileActionContext) { prepare(false) }

  func share(_ context: FileActionContext) { prepare(true) }

  func offersClear(_ context: FileActionContext) -> Bool { hasMarks }
  func clear(_ context: FileActionContext) { clearMarks() }
}

/// Previous and Next through the folder's files, from the file on show at `index` of `paths`.
@MainActor struct FolderStepping: FileStepping {
  /// The folder's files run top to bottom beside the reader.
  var stepsVertically: Bool { true }
  let paths: [String]
  let index: Int
  let open: (String) -> Void
  func canStep(_ context: FileActionContext, by offset: Int) -> Bool { paths.indices.contains(index + offset) }
  func step(_ context: FileActionContext, by offset: Int) {
    guard canStep(context, by: offset) else { return }
    open(paths[index + offset])
  }
}

/// Focus, while the reader sits beside the folder.
@MainActor struct ReaderFocus: Focusing {
  let isFocused: Bool
  let toggle: () -> Void
  func toggleFocus() { toggle() }
}

/// The file actions at one place of the reader, drawn by `content` for each that shows now, in order.
struct PlacedFileActions<Content: View>: View {
  let registry: Contributions<FileActionContribution>
  let place: FileActionPlacement
  let host: MobileActionHost
  var including: (FileActionPlacement) -> Bool = { _ in true }
  @ViewBuilder let content: (FileActionContribution, FileActionContext) -> Content
  var body: some View {
    Entries(registry: registry) { entries in
      let items = MobileActionHost.shown(FileActionRegistry(entries), at: place, .shown, host: host)
        .filter { including($0.placement) }
      ForEach(items) { item in content(item.action, item.context) }
    }
  }
}

extension View {
  /// The action's shortcut as the item's keyboard shortcut, where the item takes it.
  @ViewBuilder func actionShortcut(_ shortcut: KeyShortcut?) -> some View {
    if let shortcut {
      keyboardShortcut(shortcut.keyEquivalent, modifiers: shortcut.eventModifiers)
    } else {
      self
    }
  }
}

/// How the mobile app turns the actions' keys into SwiftUI's, in one place.
extension KeyShortcut {
  var keyEquivalent: KeyEquivalent {
    switch key {
    case .character(let character): KeyEquivalent(character)
    case .space: .space
    case .return: .return
    case .escape: .escape
    case .delete: .delete
    case .forwardDelete: .deleteForward
    case .up: .upArrow
    case .down: .downArrow
    case .left: .leftArrow
    case .right: .rightArrow
    }
  }
  var eventModifiers: EventModifiers {
    var flags: EventModifiers = []
    if modifiers.contains(.command) { flags.insert(.command) }
    if modifiers.contains(.shift) { flags.insert(.shift) }
    if modifiers.contains(.option) { flags.insert(.option) }
    if modifiers.contains(.control) { flags.insert(.control) }
    return flags
  }
}
