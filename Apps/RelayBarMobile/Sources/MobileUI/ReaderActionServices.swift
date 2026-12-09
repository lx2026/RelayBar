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

/// The shortcuts no item of the reader takes, such as that of a plugin's action in a row's menu or on the reader's bar:
/// the reader screen takes each for the file on show, where the device has a keyboard, and lists it with the device's
/// shortcuts. An item in More or the find bar takes its action's shortcut and draws it (`AppSurfaces.mobile`). A
/// shortcut that reaches only a menu bar (`ShortcutReach.appMenu`), as Save to Files' and Comment on selection's, is
/// neither taken nor drawn here, as mobile has no menu bar. The screen sits behind the reader's bar, which Focus never
/// hides, so its shortcuts work whether or not the reader is in Focus.
struct ReaderShortcuts: View {
  let registry: Contributions<FileActionContribution>
  let host: MobileActionHost
  static func taken(_ registry: FileActionRegistry, host: MobileActionHost) -> [PlacedAction] {
    registry.screenShortcuts(in: .mobile) { FileActionContext(scope: .shown, placement: $0, host: host) }
  }
  var body: some View {
    Entries(registry: registry) { entries in
      ForEach(Self.taken(FileActionRegistry(entries), host: host)) { item in
        Button(item.action.title(item.context)) { item.action.start(item.context) }
          .actionShortcut(item.action.shortcut).opacity(0).accessibilityHidden(true).frame(width: 0, height: 0)
      }
    }
  }
}

/// The actions' keys at the reader's place, on iPad with a keyboard (`KeyPlace`): the viewer's unmodified keys while
/// the reader shows an image or a video, and the document's modified keys while it shows a page or a PDF, unless text
/// is being typed. Each press goes to the first action that owns it and shows for the file on show; a key an action
/// owns is its own even when it cannot act now, and runs only as `press` allows.
struct ReaderKeyPresses: View {
  let registry: Contributions<FileActionContribution>
  let host: MobileActionHost
  /// The reader's place now; nil while text is typed or nothing is on show.
  let place: KeyPlace?
  /// What holds in the reader: a file is on show, and mobile chooses no files.
  static let held: KeyConditions = [.viewing, .notSelecting, .onFile]
  static func taken(_ registry: FileActionRegistry, at place: KeyPlace, host: MobileActionHost)
    -> [(id: String, action: FileActionContribution, key: ActionKey, context: FileActionContext)] {
    let context = FileActionContext(scope: .shown, placement: .key(place), host: host)
    var pressed = Set<String>()
    return registry.owners(at: place) { held.isSuperset(of: $0.conditions) }.compactMap { action, key in
      let press = FileActionContribution.describe(key.key, key.modifiers)
      guard action.isVisible(context), pressed.insert(press).inserted else { return nil }
      return (id: press, action: action, key: key, context: context)
    }
  }
  var body: some View {
    if let place {
      Entries(registry: registry) { entries in
        ForEach(Self.taken(FileActionRegistry(entries), at: place, host: host), id: \.id) { item in
          Button(item.action.title(item.context)) { item.action.press(item.context) }
            .actionShortcut(KeyShortcut(item.key.key, modifiers: item.key.modifiers))
            .opacity(0).accessibilityHidden(true).frame(width: 0, height: 0)
        }
      }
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
