import Composition

/// Adds a comment on the text chosen in the document on show.
@MainActor public protocol Commenting {
    func offersComment(_ context: FileActionContext) -> Bool
    func canComment(_ context: FileActionContext) -> Bool
    func comment(_ context: FileActionContext)
}

extension BuiltInActions {
    /// Add Comment in the Edit menu, ⌥⌘M; Comment on selection in the viewer's menu where no menu bar has it.
    public static let addComment = FileActionContribution(
        id: "add-comment",
        placements: [.appMenu(.edit, group: 2, order: 0), .viewerMenu(order: 2, separatorBefore: false)],
        shortcut: KeyShortcut("m", modifiers: [.command, .option], reach: .appMenu),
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
}

extension SharedPlugins {
    /// Both apps mount it with one line.
    public static let comment = Plugin.actions("add-comment", BuiltInActions.addComment)
}
