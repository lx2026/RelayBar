import Foundation

/// Presses an app answers itself, in the parts of a screen where it answers them: what a file action's claims are
/// checked against besides other actions' (`FileActionContribution.appKeys`).
public struct AppKey: Sendable {
    /// What the app does with it, as a person would say it.
    public let use: String
    public let presses: [KeyShortcut]
    public let regions: [PressRegion]
    public let conditions: KeyConditions

    /// `presses`, answered in `regions` (every part of a screen unless said) while `conditions` hold.
    public init(_ use: String, _ presses: [KeyShortcut], in regions: [PressRegion] = PressRegion.allCases,
                when conditions: KeyConditions = []) {
        self.use = use; self.presses = presses; self.regions = regions; self.conditions = conditions
    }

    /// Keys an action of the app takes at its places, as the action declares them.
    public init(_ use: String, keys: [ActionKey]) {
        self.use = use
        presses = []
        regions = []
        conditions = []
        self.keys = keys
    }

    private var keys: [ActionKey] = []

    /// Every press it answers, in each part of a screen and each state, as claims read (`FileActionContribution.claims`).
    public var claims: Set<String> {
        var claims = Set<String>()
        for press in presses {
            for cell in PressCell.cells(regions, conditions) {
                claims.insert(FileActionContribution.claim(press.key, press.modifiers, cell))
            }
        }
        for key in keys {
            for cell in PressCell.cells(key.place.regions, key.conditions) {
                claims.insert(FileActionContribution.claim(key.key, key.modifiers, cell))
            }
        }
        return claims
    }

    /// Each of `keys` with each of `modifiers`.
    public static func every(_ keys: [Key], with modifiers: [KeyModifiers]) -> [KeyShortcut] {
        keys.flatMap { key in modifiers.map { KeyShortcut(key, modifiers: $0) } }
    }
}

/// The keys one plugin an app ships takes, written in the shared package where both apps read them, whichever app
/// ships it (`PluginKeys.shipped`). A plugin's own file in an app gives its actions; this says their keys again, and each
/// app's tests check that what every mounted plugin claims is what its declaration says.
public struct PluginKeys: Sendable {
    public enum App: Sendable, CaseIterable { case relayBar, mobile }
    /// The plugin's id.
    public let plugin: String
    public let app: App
    /// Every press its actions answer, as claims read (`FileActionContribution.claims`).
    public let claims: Set<String>

    /// The keys of `keys` and of `actions`, as the actions declare them.
    public init(plugin: String, app: App, keys: [AppKey] = [], actions: [FileActionContribution] = []) {
        self.plugin = plugin; self.app = app
        claims = keys.reduce(into: Set(actions.flatMap(\.claims))) { $0.formUnion($1.claims) }
    }

    /// Every key a plugin either app ships takes.
    public static var shippedClaims: Set<String> { shipped.reduce(into: Set<String>()) { $0.formUnion($1.claims) } }

    /// The keys of the plugins `app` ships.
    public static func shippedClaims(by app: App) -> Set<String> {
        shipped.filter { $0.app == app }.reduce(into: Set<String>()) { $0.formUnion($1.claims) }
    }

    /// What either app keeps from any plugin other than its own: the table and every key a plugin either app ships
    /// takes, the same in both apps, so a plugin gets the same answer in each.
    public static var reserved: Set<String> { AppKeys.claims.union(shippedClaims) }
}

/// The keys either app answers outside any plugin, one table for both: its menu bar's own items, the text system's,
/// its tree's, grid's and embedded views' keys. With the keys of every plugin either app ships (`PluginKeys`), they
/// are what a plugin may not claim, in either app, so the two Plugins screens agree about any plugin. Each app gives
/// them as a reservation (`FileActionContribution.appKeys`), less the claims of the actions it gives itself, which
/// hold their own keys. Each app's tests enumerate the keys the app really answers (its menu bar's key equivalents,
/// its views' key handlers, the text system's bindings) and fail on one this table and the app's actions do not claim.
///
/// Not here, because no action can name them: Tab, Home, End, Page Up and Down, the function keys and the numeric
/// keypad's Enter. Not here either, because they are not the reader's: a dialog's or a sheet's own keys, which no action
/// key reaches while it is up; the system's keys that come before any app, such as ⌘Tab, ⌘Space and iPad's ⌘H; and
/// the Services menu's keys, which other apps choose.
public enum AppKeys {
    private static let command: KeyModifiers = .command
    private static let withoutCommand = KeyModifiers.every.filter { !$0.contains(.command) }
    private static let arrows: [Key] = [.up, .down, .left, .right]
    private static let characters = Key.characters.map(Key.character)

    public static let table: [AppKey] = [
        // RelayBar's menu bar: the items that are not file actions.
        AppKey("Settings…", [KeyShortcut(",", modifiers: command)]),
        AppKey("Hide RelayBar", [KeyShortcut("h", modifiers: command)]),
        AppKey("Hide Others", [KeyShortcut("h", modifiers: [.command, .option])]),
        AppKey("Quit RelayBar", [KeyShortcut("q", modifiers: command)]),
        AppKey("Minimize", [KeyShortcut("m", modifiers: command)]),
        AppKey("Search the menus from Help", [KeyShortcut("/", modifiers: [.command, .shift])]),
        // Cut, Copy, Paste and Select All, which the text system answers in both apps.
        AppKey("Cut, Copy, Paste and Select All", [KeyShortcut("x", modifiers: command), KeyShortcut("c", modifiers: command),
                                                  KeyShortcut("v", modifiers: command), KeyShortcut("a", modifiers: command)]),
        // Open, which mobile gives outside any plugin, for the rows and tiles it has none of yet.
        AppKey("Open", keys: [ActionKey(.down, modifiers: .command, at: .fileList), ActionKey(.return, at: .fileGrid),
                              ActionKey("g", at: .fileGrid, when: .onFile)]),
        // Mobile's own keys on iPad.
        AppKey("Searching files by name", [KeyShortcut("o", modifiers: command)]),
        AppKey("Open location", [KeyShortcut("k", modifiers: command)]),
        // What each system adds to the menu bar itself, which neither app's sources name and no test process can ask
        // (a test does not finish launching an app, and the macOS test process has no UIKit menu builder): established
        // from the platforms' documentation. AppKit adds Edit ▸ Emoji & Symbols (⌃⌘Space), View ▸ Enter Full Screen
        // (⌃⌘F) for a window that can fill the screen, and Window ▸ Show All Tabs (⇧⌘\) where windows take tabs.
        // UIKit's standard menus on iPad (`UIMenu.Identifier`) add File ▸ New Window (⌘N) and Close (⌘W), View ▸ Show
        // Sidebar (⌃⌘S) and Enter Full Screen (⌃⌘F), Window ▸ Minimize (⌘M), and Edit ▸ Emoji & Symbols. Start
        // Dictation has no key of its own, and Window ▸ Fill, Center and Move & Resize take fn, which no action can name.
        AppKey("Emoji & Symbols", [KeyShortcut(.space, modifiers: [.control, .command])]),
        AppKey("Enter Full Screen", [KeyShortcut("f", modifiers: [.control, .command])]),
        AppKey("Show All Tabs", [KeyShortcut("\\", modifiers: [.command, .shift])]),
        AppKey("New Window", [KeyShortcut("n", modifiers: command)]),
        AppKey("Close Window", [KeyShortcut("w", modifiers: command)]),
        AppKey("Show Sidebar", [KeyShortcut("s", modifiers: [.control, .command])]),
        // RelayBar's tree, for its selected row: the Show row, moving through rows, opening and closing folders, and
        // finding a row by typing its name.
        AppKey("The tree's own keys", [KeyShortcut(.space), KeyShortcut(.return)] + AppKey.every([.up, .down], with: KeyModifiers.every)
               + AppKey.every([.left, .right] + characters, with: [[], .shift, .option, [.shift, .option]]), in: [.fileList]),
        // RelayBar's grid, for its current tile: choosing all and none, and moving the current tile.
        AppKey("The grid's own keys", [KeyShortcut("a", modifiers: command), KeyShortcut("a", modifiers: [.command, .shift])]
               + AppKey.every([.space] + arrows, with: KeyModifiers.every), in: [.fileGrid]),
        // A video's player while it has the focus: playing, stepping and its volume. AVKit's player view
        // (`AVPlayerView` on the Mac, `AVPlayerViewController` on iPad) answers them and cannot be asked which it
        // answers: established from its documentation.
        AppKey("The video player's own keys", AppKey.every([.space] + arrows, with: [[], .option]), in: [.viewer]),
        // A document's web view and a PDF's view, in both apps: scrolling and choosing text. WebKit's `WKWebView` and
        // PDFKit's `PDFView` answer them and cannot be asked which they answer: established from their documentation.
        AppKey("Scrolling a document", AppKey.every([.space] + arrows, with: [[], .shift, .option, .command, [.shift, .option],
                                                                            [.shift, .command]]), in: [.document]),
        // Text being typed, in both apps: typing, moving and choosing in it with every key that has no ⌘, which is also
        // what RelayBar's search results take; the text system's ⌘ keys (`StandardKeyBinding.dict` on the Mac); and
        // saving a comment.
        AppKey("Typing text", AppKey.every(Key.all, with: withoutCommand), in: [.typing]),
        AppKey("Moving in text and choosing it", AppKey.every(arrows, with: [command, [.command, .shift]])
               + AppKey.every([.down, .left, .right], with: [[.command, .control], [.command, .control, .option]])
               + [KeyShortcut(.delete, modifiers: command), KeyShortcut(".", modifiers: command)]
               + AppKey.every([.space], with: [command, [.command, .control], [.command, .option]]), in: [.typing]),
        AppKey("Save the comment", [KeyShortcut(.return, modifiers: command)], in: [.typing]),
        // The format keys iPad's text system answers while text is typed (UIKit's Edit and Format menus, by their
        // documentation): Bold, Italic, Underline and Use Selection for Find.
        AppKey("Formatting text", [KeyShortcut("b", modifiers: command), KeyShortcut("i", modifiers: command),
                                   KeyShortcut("u", modifiers: command), KeyShortcut("e", modifiers: command)], in: [.typing]),
        // RelayBar's search results, which take Escape and move through their rows with every modifier.
        AppKey("The search results' own keys", AppKey.every([.escape, .up, .down], with: KeyModifiers.every), in: [.typing]),
    ]

    /// Every claim of the table.
    public static let claims: Set<String> = table.reduce(into: Set<String>()) { $0.formUnion($1.claims) }

    /// The uses of the table that claim `claim`.
    public static func uses(_ claim: String) -> [String] { table.filter { $0.claims.contains(claim) }.map(\.use) }
}
