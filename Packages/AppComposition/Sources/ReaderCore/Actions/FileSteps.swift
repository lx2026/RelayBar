import Composition

/// Shows the file before or after the one on show.
@MainActor public protocol FileStepping {
    /// True where the files run top to bottom, so Previous points up.
    var stepsVertically: Bool { get }
    func canStep(_ context: FileActionContext, by offset: Int) -> Bool
    func step(_ context: FileActionContext, by offset: Int)
}

extension BuiltInActions {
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
}

extension SharedPlugins {
    /// Both apps mount it with one line.
    public static let fileSteps = Plugin.actions("file-steps", BuiltInActions.previous, BuiltInActions.next)
}
