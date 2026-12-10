import Composition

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

extension BuiltInActions {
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
}

extension SharedPlugins {
    /// Both apps mount it with one line.
    public static let delete = Plugin.actions("delete", BuiltInActions.delete)
}
