import Foundation

// The file actions both apps offer, each written once: its places by role, its keys, its words and when it shows and
// is enabled. What it does is asked of the app through a service the app's `FileActionHost` gives (`FileOpening` and
// the others below); an app without the service does not show the action. Where each app carries an action out its own
// way, the difference lives in that service, such as how a file is removed (`FileRemoval`); it is recorded with its
// reason in the parity ledger.

/// Opens a file in its viewer or a folder's listing, as a tap on it would.
@MainActor public protocol FileOpening {
    /// "Open", or "Open Folder" where the app names a folder's.
    func openTitle(_ context: FileActionContext) -> String
    func canOpen(_ context: FileActionContext) -> Bool
    func open(_ context: FileActionContext)
}

/// Pins what an action is for. Each app's Pin is its own action, as each means something else to a person: the Mac's
/// Pin and Next flags the files chosen and moves on; mobile's Pin adds a pinned place.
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
    /// The item's words where it is drawn, such as "Move to Trash 2 Assets" in the Mac's menu or "Delete…" on mobile.
    func removalTitle(_ context: FileActionContext) -> String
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
    /// "Export Exact Copy…" on the Mac, "Save to Files" on mobile.
    func exportTitle(_ context: FileActionContext) -> String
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
    /// True where the files run top to bottom, so Previous points up.
    var stepsVertically: Bool { get }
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
    /// Open: what choosing a row or a tile runs, so a row's menu lists it (first on the Mac, last on mobile), and ⌘↓ in
    /// the list; on mobile the row's tap.
    public static let open = FileActionContribution(
        id: "open",
        placements: [.primary],
        keys: [ActionKey(.down, modifiers: .command, at: .fileList), ActionKey(.return, at: .fileGrid),
               ActionKey("g", at: .fileGrid, when: .onFile)],
        // ⌘↓ has always expanded a folder's row while a file operation runs.
        keysActWhileDisabled: true,
        needs: [.service(FileOpening.self)],
        title: { context in context.service(FileOpening.self)?.openTitle(context) ?? "Open" },
        isVisible: { $0.target != nil },
        isEnabled: { context in context.service(FileOpening.self)?.canOpen(context) ?? false },
        act: { context in context.service(FileOpening.self)?.open(context) })

    /// Removes the files chosen or a row's file: the Mac's Move to Trash or Delete, by the menu bar, the top row, a
    /// file row's menu and ⌫; mobile's Delete… with five seconds to undo, while Delete with Undo is on. How each app
    /// removes is its `FileRemoval`.
    public static let delete = FileActionContribution(
        id: "delete",
        placements: [.appMenu(.media, group: 2, order: 1), .viewerBar(order: 2), .rowMenu(order: 3, separatorBefore: true)],
        keys: [ActionKey(.delete, at: .window), ActionKey(.forwardDelete, at: .window),
               ActionKey(.delete, modifiers: .command, at: .window), ActionKey(.forwardDelete, modifiers: .command, at: .window),
               ActionKey(.delete, at: .fileList), ActionKey(.forwardDelete, at: .fileList),
               ActionKey(.delete, modifiers: .command, at: .fileList), ActionKey(.forwardDelete, modifiers: .command, at: .fileList)],
        // ⌫ has always said why it cannot delete, such as a group's companion.
        keysActWhileDisabled: true,
        role: .destructive,
        needs: [.service(FileRemoval.self)],
        title: { context in context.service(FileRemoval.self)?.removalTitle(context) ?? "Delete" },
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

    /// Saves an exact copy of a file elsewhere: by the Mac's menu bar, a file row's menu and the viewer's message for a
    /// file it cannot show; Export Exact Copy… on the Mac and Save to Files on mobile in the viewer's menu.
    public static let export = FileActionContribution(
        id: "export",
        placements: [.appMenu(.media, group: 2, order: 2), .viewerMenu(order: 4, separatorBefore: false, keyed: false),
                     .rowMenu(order: 1, separatorBefore: false), .unavailable(order: 0)],
        shortcut: KeyShortcut("e", modifiers: [.command, .shift]),
        needs: [.service(FileExporting.self)],
        title: { context in context.service(FileExporting.self)?.exportTitle(context) ?? "Export Exact Copy…" },
        help: { context in context.service(FileExporting.self)?.exportHelp(context) },
        isVisible: { context in context.service(FileExporting.self)?.offersExport(context) ?? false },
        isEnabled: { context in context.service(FileExporting.self)?.canExport(context) ?? false },
        act: { context in context.service(FileExporting.self)?.export(context) })

    /// Find… in the Edit menu and ⇧F in a document; Find in Document in the viewer's menu where no menu bar has Find.
    /// Both take ⌘F.
    public static let find = FileActionContribution(
        id: "find",
        placements: [.appMenu(.edit, group: 3, order: 0), .viewerMenu(order: 0, separatorBefore: false, keyed: true)],
        shortcut: KeyShortcut("f", modifiers: .command),
        keys: [ActionKey("f", modifiers: .shift, at: .document)],
        requires: [.filesInView, ActionRequirement(.noAppMenu, otherwise: .hidden, at: [.viewerMenu])],
        needs: [.service(TextFinding.self)],
        title: { context in context.placement.role == .viewerMenu ? "Find in Document" : "Find…" },
        isVisible: { context in context.service(TextFinding.self)?.offersFind(context) ?? false },
        isEnabled: { context in context.service(TextFinding.self)?.canFind(context) ?? false },
        act: { context in context.service(TextFinding.self)?.find(context) })

    /// Find Next in the Edit menu, and the find bar's next match.
    public static let findNext = findStep(id: "find-next", offset: 1, menuOrder: 1, barOrder: 1, menuTitle: "Find Next",
                                          barTitle: "Next match", symbol: "chevron.down",
                                          shortcut: KeyShortcut("g", modifiers: .command), help: "Next match (⌘G)")
    /// Find Previous in the Edit menu, and the find bar's previous match.
    public static let findPrevious = findStep(id: "find-previous", offset: -1, menuOrder: 2, barOrder: 0,
                                              menuTitle: "Find Previous", barTitle: "Previous match", symbol: "chevron.up",
                                              shortcut: KeyShortcut("g", modifiers: [.command, .shift]),
                                              help: "Previous match (⇧⌘G)")

    private static func findStep(id: String, offset: Int, menuOrder: Int, barOrder: Int, menuTitle: String, barTitle: String,
                                 symbol: String, shortcut: KeyShortcut, help: String) -> FileActionContribution {
        FileActionContribution(
            id: id, placements: [.appMenu(.edit, group: 3, order: menuOrder), .findBar(order: barOrder)], shortcut: shortcut,
            needs: [.service(TextFinding.self)],
            title: { context in context.placement.isAppMenu ? menuTitle : barTitle },
            symbol: { _ in symbol },
            help: { _ in help },
            accessibilityLabel: { _ in barTitle },
            isEnabled: { context in context.service(TextFinding.self)?.canStepMatch(context) ?? false },
            act: { context in context.service(TextFinding.self)?.stepMatch(context, by: offset) })
    }

    /// The file before the one on show: the Media menu, the navigation and ← while a file is on show.
    public static let previous = step(id: "previous", offset: -1, menuOrder: 0, menuTitle: "Previous File (← in viewer)",
                                      title: "Previous file", symbols: ("chevron.left", "chevron.up"),
                                      help: "Previous file (← in viewer)", key: .left)
    /// The file after the one on show: the Media menu, the navigation and → while a file is on show.
    public static let next = step(id: "next", offset: 1, menuOrder: 1, menuTitle: "Next File (→ in viewer)",
                                  title: "Next file", symbols: ("chevron.right", "chevron.down"),
                                  help: "Next file (→ in viewer)", key: .right)

    private static func step(id: String, offset: Int, menuOrder: Int, menuTitle: String, title: String,
                             symbols: (across: String, down: String), help: String, key: Key) -> FileActionContribution {
        FileActionContribution(
            id: id,
            placements: [.appMenu(.media, group: 0, order: menuOrder), .navigation(order: menuOrder)],
            keys: [ActionKey(key, at: .window, when: .viewing)],
            // ← and → have always moved to the first or last file when none is chosen.
            keysActWhileDisabled: true,
            needs: [.service(FileStepping.self)],
            title: { context in context.placement.isAppMenu ? menuTitle : title },
            symbol: { context in context.service(FileStepping.self)?.stepsVertically == true ? symbols.down : symbols.across },
            help: { _ in help },
            accessibilityLabel: { _ in title },
            isEnabled: { context in context.service(FileStepping.self)?.canStep(context, by: offset) ?? false },
            act: { context in context.service(FileStepping.self)?.step(context, by: offset) })
    }

    /// Add Comment in the Edit menu, ⌥⌘M; Comment on selection in the viewer's menu where no menu bar has it.
    public static let addComment = FileActionContribution(
        id: "add-comment",
        placements: [.appMenu(.edit, group: 2, order: 0), .viewerMenu(order: 2, separatorBefore: false, keyed: false)],
        shortcut: KeyShortcut("m", modifiers: [.command, .option]),
        requires: [.filesInView, ActionRequirement(.noAppMenu, otherwise: .hidden, at: [.viewerMenu])],
        needs: [.service(Commenting.self)],
        separatorFollowsVisibility: true,
        title: { context in context.placement.role == .viewerMenu ? "Comment on selection" : "Add Comment" },
        isVisible: { context in context.service(Commenting.self)?.offersComment(context) ?? false },
        isEnabled: { context in
            guard let commenting = context.service(Commenting.self) else { return false }
            return commenting.offersComment(context) && commenting.canComment(context)
        },
        act: { context in context.service(Commenting.self)?.comment(context) })

    /// Every action above, in the order the apps contribute them.
    public static let all: [FileActionContribution] = [open, delete, export, find, findNext, findPrevious, previous, next, addComment]
}
