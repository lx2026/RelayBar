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

/// The keys either app answers, one table for both: a plugin may claim none of them, in either app, so the two
/// Plugins screens agree about any plugin. Each app gives them as a reservation (`FileActionContribution.appKeys`),
/// less the claims of the actions it gives itself, which hold their own keys. Each app's tests enumerate the keys the
/// app really answers (its menu bar's key equivalents, its views' key handlers, the text system's bindings) and fail
/// on one this table and the app's actions do not claim.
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
        // RelayBar's own actions' shortcuts and keys, which mobile reserves as RelayBar's actions hold them.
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
        // The actions both apps give, as they declare their keys.
        AppKey("Open", keys: [ActionKey(.down, modifiers: .command, at: .fileList), ActionKey(.return, at: .fileGrid),
                              ActionKey("g", at: .fileGrid, when: .onFile)]),
        AppKey("Delete", keys: [KeyPlace.window, .fileList].flatMap { place in
            AppKey.every([.delete, .forwardDelete], with: [[], .command]).map { ActionKey($0.key, modifiers: $0.modifiers, at: place) }
        }),
        AppKey("Find, Find Next and Find Previous", [KeyShortcut("f", modifiers: command), KeyShortcut("g", modifiers: command),
                                                    KeyShortcut("g", modifiers: [.command, .shift])]),
        AppKey("Find", keys: [ActionKey("f", modifiers: .shift, at: .document)]),
        AppKey("Previous and Next", keys: [ActionKey(.left, at: .window, when: .viewing), ActionKey(.right, at: .window, when: .viewing)]),
        AppKey("Export", [KeyShortcut("e", modifiers: [.command, .shift])]),
        AppKey("Add Comment", [KeyShortcut("m", modifiers: [.command, .option])]),
        // Mobile's own keys on iPad.
        AppKey("Searching files by name", [KeyShortcut("o", modifiers: command)]),
        AppKey("Open location", [KeyShortcut("k", modifiers: command)]),
        // RelayBar's tree, for its selected row: the Show row, moving through rows, opening and closing folders, and
        // finding a row by typing its name.
        AppKey("The tree's own keys", [KeyShortcut(.space), KeyShortcut(.return)] + AppKey.every([.up, .down], with: KeyModifiers.every)
               + AppKey.every([.left, .right] + characters, with: [[], .shift, .option, [.shift, .option]]), in: [.fileList]),
        // RelayBar's grid, for its current tile: choosing all and none, and moving the current tile.
        AppKey("The grid's own keys", [KeyShortcut("a", modifiers: command), KeyShortcut("a", modifiers: [.command, .shift])]
               + AppKey.every([.space] + arrows, with: KeyModifiers.every), in: [.fileGrid]),
        // A video's player while it has the focus: playing, stepping and its volume.
        AppKey("The video player's own keys", AppKey.every([.space] + arrows, with: [[], .option]), in: [.viewer]),
        // A document's web view, in both apps: scrolling and choosing text.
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
        // RelayBar's search results, which take Escape and move through their rows with every modifier.
        AppKey("The search results' own keys", AppKey.every([.escape, .up, .down], with: KeyModifiers.every), in: [.typing]),
    ]

    /// Every claim of the table.
    public static let claims: Set<String> = table.reduce(into: Set<String>()) { $0.formUnion($1.claims) }

    /// The uses of the table that claim `claim`.
    public static func uses(_ claim: String) -> [String] { table.filter { $0.claims.contains(claim) }.map(\.use) }
}
