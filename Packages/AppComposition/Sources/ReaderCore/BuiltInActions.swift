import Foundation

// The file actions both apps offer, each written once: its places in RelayBar and on mobile, its keys, its words and
// when it shows and is enabled. What it does is asked of the app through a service the app's `FileActionHost` gives
// (`FileOpening`, `FilePinning` and the others below); an app without the service does not show the action.

/// Opens a file in its viewer or a folder's listing, as a tap on it would.
@MainActor public protocol FileOpening {
    func canOpen(_ context: FileActionContext) -> Bool
    func open(_ context: FileActionContext)
}

/// Pins what an action is for: the Mac's pinned files, mobile's pinned places.
@MainActor public protocol FilePinning {
    /// Whether Pin is offered for it at all, such as never for a host's home folder.
    func offersPin(_ context: FileActionContext) -> Bool
    func canPin(_ context: FileActionContext) -> Bool
    func isPinned(_ context: FileActionContext) -> Bool
    func togglePin(_ context: FileActionContext) throws
}

/// Removes what an action is for: the Mac's Move to Trash or Delete, mobile's Delete with Undo.
@MainActor public protocol FileRemoval {
    /// "Move to Trash" or "Delete".
    func verb(_ context: FileActionContext) -> String
    func offersRemoval(_ context: FileActionContext) -> Bool
    func canRemove(_ context: FileActionContext) -> Bool
    /// True while files are being chosen, when the button says how many it acts on.
    func isChoosing(_ context: FileActionContext) -> Bool
    func removalHelp(_ context: FileActionContext) -> String?
    /// What to ask before removing; nil to remove at once, with the app's own Undo.
    func confirmation(_ context: FileActionContext) -> ActionConfirmation?
    func remove(_ context: FileActionContext) throws
}

/// Saves an exact copy of a file elsewhere: the Mac's Export Exact Copy…, mobile's Save to Files.
@MainActor public protocol FileExporting {
    func offersExport(_ context: FileActionContext) -> Bool
    func canExport(_ context: FileActionContext) -> Bool
    func isExporting(_ context: FileActionContext) -> Bool
    func exportHelp(_ context: FileActionContext) -> String?
    func export(_ context: FileActionContext)
}

/// Finds text in the document on show.
@MainActor public protocol TextFinding {
    func offersFind(_ context: FileActionContext) -> Bool
    func canFind(_ context: FileActionContext) -> Bool
    func find(_ context: FileActionContext)
    func canStepMatch(_ context: FileActionContext) -> Bool
    func stepMatch(_ context: FileActionContext, by offset: Int)
}

/// Shows the file before or after the one on show.
@MainActor public protocol FileStepping {
    func canStep(_ context: FileActionContext, by offset: Int) -> Bool
    func step(_ context: FileActionContext, by offset: Int)
}

/// Adds a comment on the text chosen in the document on show.
@MainActor public protocol Commenting {
    func offersComment(_ context: FileActionContext) -> Bool
    func canComment(_ context: FileActionContext) -> Bool
    func comment(_ context: FileActionContext)
}

/// The file actions both apps offer, one value each, contributed by each app's feature for it.
public enum BuiltInActions {
    /// Open: a sidebar row's first item and ⌘↓ on the Mac; a row's tap and the last item of its menu on mobile.
    public static let open = FileActionContribution(
        id: "open",
        placements: [.rowMenu(order: 0, separatorBefore: false), .rowKey, .mobileRow, .mobileFileMenu(order: 4)],
        viewerKeys: [KeyShortcut(key: "\u{F701}", modifiers: .command, keyCodes: [125])],
        title: { context in
            switch context.placement {
            case .mobileRow, .mobileFileMenu: context.target?.isFolder == true ? "Open Folder" : "Open"
            default: "Open"
            }
        },
        isVisible: { $0.target != nil && $0.service(FileOpening.self) != nil },
        isEnabled: { context in context.service(FileOpening.self)?.canOpen(context) ?? false },
        act: { context in context.service(FileOpening.self)?.open(context) })

    /// Pin and Next on the Mac, by the menu bar, the top row and F in the viewer; Pin or Unpin on mobile, in a row's
    /// menu and on the reader's bar.
    public static let pin = FileActionContribution(
        id: "pin",
        placements: [.menu(.media, group: 1, order: 0), .toolbar(order: 0), .viewerKey,
                     .mobileFileMenu(order: 2), .mobileReaderBar(order: 0)],
        viewerKeys: [KeyShortcut(key: "f", keyCodes: [3])],
        title: { context in
            let pinned = isPinned(context)
            switch context.placement {
            case .menu: return pinned ? "Unpin and Next (F)" : "Pin and Next (F)"
            default: return pinned ? "Unpin" : "Pin"
            }
        },
        symbol: { isPinned($0) ? "pin.fill" : "pin" },
        tint: { isPinned($0) ? .highlighted : .muted },
        help: { isPinned($0) ? "Unpin and next (F)" : "Pin and next (F)" },
        accessibilityLabel: { context in
            if case .toolbar = context.placement { return isPinned(context) ? "Unpin this item" : "Pin this item" }
            return isPinned(context) ? "Unpin" : "Pin"
        },
        isVisible: { context in context.service(FilePinning.self)?.offersPin(context) ?? false },
        isEnabled: { context in context.service(FilePinning.self)?.canPin(context) ?? false },
        act: { context in try context.service(FilePinning.self)?.togglePin(context) })

    /// Move to Trash or Delete on the Mac, by the menu bar, the top row, a file row's menu and ⌫; Delete… with five
    /// seconds to undo on mobile, while Delete with Undo is on.
    public static let delete = FileActionContribution(
        id: "delete",
        placements: [.menu(.media, group: 2, order: 1), .toolbar(order: 2), .rowMenu(order: 2, separatorBefore: true),
                     .viewerKey, .rowKey, .mobileFileMenu(order: 3)],
        viewerKeys: [KeyShortcut(key: "", keyCodes: [51, 117]), KeyShortcut(key: "", modifiers: .command, keyCodes: [51, 117])],
        role: .destructive,
        title: { context in
            let verb = context.service(FileRemoval.self)?.verb(context) ?? "Delete"
            switch context.placement {
            case .menu: return "\(verb) \(context.host.targets.count) Assets"
            case .mobileFileMenu: return "Delete…"
            default: return verb
            }
        },
        symbol: { _ in "trash" },
        tint: { _ in .destructive },
        help: { context in context.service(FileRemoval.self)?.removalHelp(context) },
        accessibilityLabel: { context in
            let removal = context.service(FileRemoval.self)
            let count = context.host.targets.count
            return (removal?.verb(context) ?? "Delete") + (removal?.isChoosing(context) == true || count > 1 ? " \(count)" : "")
        },
        isVisible: { context in context.service(FileRemoval.self)?.offersRemoval(context) ?? false },
        isEnabled: { context in context.service(FileRemoval.self)?.canRemove(context) ?? false },
        confirmation: { context in context.service(FileRemoval.self)?.confirmation(context) },
        act: { context in try context.service(FileRemoval.self)?.remove(context) })

    /// Export Exact Copy… on the Mac, by the menu bar, More, a file row's menu and a double click on a file with
    /// nothing to show; Save to Files in mobile's reader menu.
    public static let export = FileActionContribution(
        id: "export",
        placements: [.menu(.media, group: 2, order: 2), .more(order: 0, separatorBefore: false),
                     .rowMenu(order: 1, separatorBefore: false), .rowDoubleClick, .mobileReaderMenu(order: 4, keyed: false)],
        shortcut: KeyShortcut(key: "e", modifiers: [.command, .shift]),
        title: { context in
            switch context.placement {
            case .more: context.service(FileExporting.self)?.isExporting(context) == true ? "Exporting…" : "Export Exact Copy…"
            case .mobileReaderMenu: "Save to Files"
            default: "Export Exact Copy…"
            }
        },
        help: { context in context.service(FileExporting.self)?.exportHelp(context) },
        isVisible: { context in context.service(FileExporting.self)?.offersExport(context) ?? false },
        isEnabled: { context in context.service(FileExporting.self)?.canExport(context) ?? false },
        act: { context in context.service(FileExporting.self)?.export(context) })

    /// Find… in the Mac's Edit menu and ⇧F in the viewer; Find in Document in mobile's reader menu. Both take ⌘F.
    public static let find = FileActionContribution(
        id: "find",
        placements: [.menu(.edit, group: 3, order: 0), .viewerKey, .mobileReaderMenu(order: 0, keyed: true)],
        shortcut: KeyShortcut(key: "f", modifiers: .command),
        viewerKeys: [KeyShortcut(key: "f", modifiers: .shift)],
        title: { context in
            if case .mobileReaderMenu = context.placement { return "Find in Document" }
            return "Find…"
        },
        isVisible: { context in context.service(TextFinding.self)?.offersFind(context) ?? false },
        isEnabled: { context in context.service(TextFinding.self)?.canFind(context) ?? false },
        act: { context in context.service(TextFinding.self)?.find(context) })

    /// Find Next in the Mac's Edit menu, and the find bar's next match in both apps.
    public static let findNext = findStep(id: "find-next", offset: 1, menuOrder: 1, barOrder: 1, menuTitle: "Find Next",
                                          barTitle: "Next match", symbol: "chevron.down",
                                          shortcut: KeyShortcut(key: "g", modifiers: .command), help: "Next match (⌘G)")
    /// Find Previous in the Mac's Edit menu, and the find bar's previous match in both apps.
    public static let findPrevious = findStep(id: "find-previous", offset: -1, menuOrder: 2, barOrder: 0,
                                              menuTitle: "Find Previous", barTitle: "Previous match", symbol: "chevron.up",
                                              shortcut: KeyShortcut(key: "g", modifiers: [.command, .shift]),
                                              help: "Previous match (⇧⌘G)")

    private static func findStep(id: String, offset: Int, menuOrder: Int, barOrder: Int, menuTitle: String, barTitle: String,
                                 symbol: String, shortcut: KeyShortcut, help: String) -> FileActionContribution {
        FileActionContribution(
            id: id, placements: [.menu(.edit, group: 3, order: menuOrder), .findBar(order: barOrder)], shortcut: shortcut,
            title: { context in context.placement.isMenuBar ? menuTitle : barTitle },
            symbol: { _ in symbol },
            help: { _ in help },
            accessibilityLabel: { _ in barTitle },
            isVisible: { $0.service(TextFinding.self) != nil },
            isEnabled: { context in context.service(TextFinding.self)?.canStepMatch(context) ?? false },
            act: { context in context.service(TextFinding.self)?.stepMatch(context, by: offset) })
    }

    /// The file before the one on show: the Mac's Media menu, top row and ← in the viewer; mobile's reader navigation.
    public static let previous = step(id: "previous", offset: -1, menuOrder: 0, menuTitle: "Previous File (← in viewer)",
                                      title: "Previous file", macSymbol: "chevron.left", mobileSymbol: "chevron.up",
                                      help: "Previous file (← in viewer)", keyCode: 123)
    /// The file after the one on show: the Mac's Media menu, top row and → in the viewer; mobile's reader navigation.
    public static let next = step(id: "next", offset: 1, menuOrder: 1, menuTitle: "Next File (→ in viewer)",
                                  title: "Next file", macSymbol: "chevron.right", mobileSymbol: "chevron.down",
                                  help: "Next file (→ in viewer)", keyCode: 124)

    private static func step(id: String, offset: Int, menuOrder: Int, menuTitle: String, title: String, macSymbol: String,
                             mobileSymbol: String, help: String, keyCode: UInt16) -> FileActionContribution {
        FileActionContribution(
            id: id,
            placements: [.menu(.media, group: 0, order: menuOrder), .navigation(order: menuOrder), .viewerKey,
                         .mobileNavigation(order: menuOrder)],
            viewerKeys: [KeyShortcut(key: "", keyCodes: [keyCode], conditions: .viewing)],
            title: { context in context.placement.isMenuBar ? menuTitle : title },
            symbol: { context in
                if case .mobileNavigation = context.placement { return mobileSymbol }
                return macSymbol
            },
            help: { _ in help },
            accessibilityLabel: { _ in title },
            isVisible: { $0.service(FileStepping.self) != nil },
            isEnabled: { context in context.service(FileStepping.self)?.canStep(context, by: offset) ?? false },
            act: { context in context.service(FileStepping.self)?.step(context, by: offset) })
    }

    /// Add Comment in the Mac's Edit menu, ⌥⌘M; Comment on selection in mobile's reader menu.
    public static let addComment = FileActionContribution(
        id: "add-comment",
        placements: [.menu(.edit, group: 2, order: 0), .mobileReaderMenu(order: 2, keyed: false)],
        shortcut: KeyShortcut(key: "m", modifiers: [.command, .option]),
        separatorFollowsVisibility: true,
        title: { context in
            if case .mobileReaderMenu = context.placement { return "Comment on selection" }
            return "Add Comment"
        },
        isVisible: { context in context.service(Commenting.self)?.offersComment(context) ?? false },
        isEnabled: { context in
            guard let commenting = context.service(Commenting.self) else { return false }
            return commenting.offersComment(context) && commenting.canComment(context)
        },
        act: { context in context.service(Commenting.self)?.comment(context) })

    /// Every action above, in the order the apps contribute them.
    public static let all: [FileActionContribution] = [open, pin, delete, export, find, findNext, findPrevious, previous, next,
                                                       addComment]

    @MainActor private static func isPinned(_ context: FileActionContext) -> Bool {
        context.service(FilePinning.self)?.isPinned(context) ?? false
    }
}
