import Composition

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

extension BuiltInActions {
    /// Saves an exact copy of a file elsewhere: by the Mac's menu bar, a file row's menu and the viewer's message for a
    /// file it cannot show; Export Exact Copy… on the Mac and Save to Files on mobile in the viewer's menu.
    public static let export = FileActionContribution(
        id: "export",
        placements: [.appMenu(.media, group: 2, order: 2), .viewerMenu(order: 4, separatorBefore: false),
                     .rowMenu(order: 1, separatorBefore: false), .unavailable(order: 0)],
        shortcut: KeyShortcut("e", modifiers: [.command, .shift], reach: .appMenu),
        needs: [.service(FileExporting.self)],
        title: { context in context.service(FileExporting.self)?.exportTitle(context) ?? "Export Exact Copy…" },
        help: { context in context.service(FileExporting.self)?.exportHelp(context) },
        isVisible: { context in context.service(FileExporting.self)?.offersExport(context) ?? false },
        isEnabled: { context in context.service(FileExporting.self)?.canExport(context) ?? false },
        act: { context in context.service(FileExporting.self)?.export(context) })
}

extension SharedPlugins {
    /// Both apps mount it with one line.
    public static let export = Plugin.actions("export", BuiltInActions.export)
}
