import Composition

/// Finds text in the document on show.
@MainActor public protocol TextFinding {
    func offersFind(_ context: FileActionContext) -> Bool
    func canFind(_ context: FileActionContext) -> Bool
    func find(_ context: FileActionContext)
    func canStepMatch(_ context: FileActionContext) -> Bool
    func stepMatch(_ context: FileActionContext, by offset: Int)
}

extension BuiltInActions {
    /// Find… in the Edit menu and ⇧F in a document; Find in Document in the viewer's menu where no menu bar has Find.
    /// Both take ⌘F.
    public static let find = FileActionContribution(
        id: "find",
        placements: [.appMenu(.edit, group: 3, order: 0), .viewerMenu(order: 0, separatorBefore: false)],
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
}

extension SharedPlugins {
    /// Both apps mount it with one line.
    public static let find = Plugin.actions("find", BuiltInActions.find, BuiltInActions.findNext, BuiltInActions.findPrevious)
}
