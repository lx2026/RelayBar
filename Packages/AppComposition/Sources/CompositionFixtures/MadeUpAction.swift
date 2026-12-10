import Composition
import ReaderCore

/// A made-up action, test-only, for what a new action costs: this one file, and one line in each app's tests that
/// mounts its plugin. It shows in RelayBar's Media menu and in the reader's More menu on mobile, for the file on show,
/// and takes ⌃⌥⌘K.
public enum MadeUpAction {
    @MainActor public static var runs = 0
    public static let action = FileActionContribution(
        id: "test-made-up", placements: [.appMenu(.media, group: 3, order: 0), .viewerMenu(order: 20, separatorBefore: true)],
        shortcut: KeyShortcut("k", modifiers: [.control, .option, .command]),
        title: { _ in "Made-Up Action" }, isVisible: { $0.host.shownFile != nil }, act: { _ in runs += 1 })
    public static let plugin = Plugin.actions("test-made-up", action)
}
