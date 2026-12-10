/// The keys of each app's File Actions, the built-in plugin that gives the reader's actions: written here, where both
/// apps read them, so each keeps them from any other plugin as the other does. Each app's tests check that its own
/// File Actions claims exactly these.
extension PluginKeys {
    private static let command: KeyModifiers = .command

    /// RelayBar's: the actions both apps offer, then RelayBar's own.
    public static let relayBarFileActions = PluginKeys(plugin: "file-actions", app: .relayBar, keys: [
        AppKey("Open Quickly…", [KeyShortcut("o", modifiers: command)]),
        AppKey("Open Folder…", [KeyShortcut("o", modifiers: [.command, .shift])]),
        AppKey("Close", [KeyShortcut("w", modifiers: command)]),
        AppKey("Undo", [KeyShortcut("z", modifiers: command)]),
        AppKey("Redo", [KeyShortcut("z", modifiers: [.command, .shift])]),
        AppKey("Cut, Copy, Paste and Select All", [KeyShortcut("x", modifiers: command), KeyShortcut("c", modifiers: command),
                                                  KeyShortcut("v", modifiers: command), KeyShortcut("a", modifiers: command)]),
        AppKey("Paste and Match Style", [KeyShortcut("v", modifiers: [.command, .option, .shift])]),
        AppKey("Search Library…", [KeyShortcut("f", modifiers: [.command, .shift])]),
        AppKey("Back", [KeyShortcut("[", modifiers: command)]),
        AppKey("Parent Folder", [KeyShortcut(.up, modifiers: command)]),
        AppKey("Refresh Folder", [KeyShortcut("r", modifiers: command)]),
        AppKey("Full Screen Viewer", [KeyShortcut("f", modifiers: [.control, .command])]),
        AppKey("Contact Sheet", keys: [ActionKey("g", at: .viewer)]),
        AppKey("Play", keys: [ActionKey(.space, at: .viewer, when: .notSelecting)]),
        AppKey("Leave the viewer or the selection", keys: [ActionKey(.escape, at: .viewer), ActionKey(.escape, at: .fileGrid),
                                                          ActionKey(.escape, at: .unhandled)]),
        AppKey("Pin and Next", keys: [ActionKey("f", at: .window), ActionKey("f", at: .fileGrid)]),
        AppKey("Choose the file", keys: [ActionKey(.space, at: .window, when: .selecting)]),
    ], actions: BuiltInActions.all)

    /// The mobile app's: the reader's actions both apps offer that take a key.
    public static let mobileFileActions = PluginKeys(plugin: "file-actions", app: .mobile, actions: [
        BuiltInActions.find, BuiltInActions.findNext, BuiltInActions.findPrevious, BuiltInActions.previous, BuiltInActions.next,
        BuiltInActions.addComment, BuiltInActions.export,
    ])
}
