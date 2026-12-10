import Composition

/// Opens a file in its viewer or a folder's listing, as a tap on it would.
@MainActor public protocol FileOpening {
    /// "Open", or "Open Folder" where the app names a folder's.
    func openTitle(_ context: FileActionContext) -> String
    func canOpen(_ context: FileActionContext) -> Bool
    func open(_ context: FileActionContext)
}

extension BuiltInActions {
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
}

extension SharedPlugins {
    /// Both apps mount it with one line.
    public static let open = Plugin.actions("open", BuiltInActions.open)
}
