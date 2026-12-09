import Composition
import Foundation
import ReaderCore

/// Test-only actions, one for each kind of key a plugin might take, that both apps' tests give as plugins at once: each
/// app must accept or refuse each as `refused` says, with the reason `reason` names, so the two Plugins screens agree
/// about any plugin. Whether a key is the apps' own is the shared table's (`AppKeys`), and `refused` states it again
/// here, so a change to the table that frees or takes one of these keys fails both apps' tests.
public enum KeyProbe: String, CaseIterable, Sendable {
    /// ⌘Q, RelayBar's Quit.
    case quit
    /// ⌘K, mobile's Open location on iPad.
    case openLocation
    /// ⌘O, RelayBar's Open Quickly and mobile's File Search.
    case fileSearch
    /// ⌘, RelayBar's Settings….
    case settings
    /// ← in the file list, RelayBar's tree closing a folder.
    case treeKey
    /// ⇧X without ⌘, which a text field types in either app.
    case typingShortcut
    /// ⇧⌘/, the Help menu's search.
    case help
    /// ⌘⌫ at the window, Delete's in RelayBar, held for it in both.
    case deleteAtWindow
    /// Escape nothing took, RelayBar's leaving the viewer.
    case escapeUnhandled
    /// ⌃⌘J, which neither app answers.
    case freeShortcut
    /// ⌃⌥⌘J at the document, which neither app answers.
    case freeDocumentKey
    /// X in the viewer, which neither app answers.
    case freeViewerKey
    /// ⌥X in the viewer: the viewer takes only unmodified keys.
    case viewerKeyWithModifiers
    /// J at the document: the document takes only modified keys.
    case documentKeyWithoutModifiers
    /// É, which no keyboard names the same in both apps.
    case untakeableCharacter

    public var descriptor: PluginDescriptor {
        PluginDescriptor(id: "test-probe-\(rawValue)", title: "Probe", summary: "Takes a key, to see whether the app lets it.",
                         symbol: "testtube.2", isOnByDefault: true, group: "Test")
    }

    public var action: FileActionContribution {
        let id = "test-probe-\(rawValue)"
        let placements: [FileActionPlacement] = [.rowMenu(order: 30, separatorBefore: false)]
        let title: @MainActor @Sendable (FileActionContext) -> String = { _ in "Probe" }
        func shortcut(_ shortcut: KeyShortcut) -> FileActionContribution {
            FileActionContribution(id: id, placements: placements, shortcut: shortcut, title: title, act: { _ in })
        }
        func key(_ key: ActionKey) -> FileActionContribution {
            FileActionContribution(id: id, placements: placements, keys: [key], title: title, act: { _ in })
        }
        return switch self {
        case .quit: shortcut(KeyShortcut("q", modifiers: .command))
        case .openLocation: shortcut(KeyShortcut("k", modifiers: .command))
        case .fileSearch: shortcut(KeyShortcut("o", modifiers: .command))
        case .settings: shortcut(KeyShortcut(",", modifiers: .command))
        case .treeKey: key(ActionKey(.left, at: .fileList))
        case .typingShortcut: shortcut(KeyShortcut("x", modifiers: .shift))
        case .help: shortcut(KeyShortcut("/", modifiers: [.command, .shift]))
        case .deleteAtWindow: key(ActionKey(.delete, modifiers: .command, at: .window))
        case .escapeUnhandled: key(ActionKey(.escape, at: .unhandled))
        case .freeShortcut: shortcut(KeyShortcut("j", modifiers: [.control, .command]))
        case .freeDocumentKey: key(ActionKey("j", modifiers: [.control, .option, .command], at: .document))
        case .freeViewerKey: key(ActionKey("x", at: .viewer))
        case .viewerKeyWithModifiers: key(ActionKey("x", modifiers: .option, at: .viewer))
        case .documentKeyWithoutModifiers: key(ActionKey("j", at: .document))
        case .untakeableCharacter: shortcut(KeyShortcut("é", modifiers: [.control, .command]))
        }
    }

    /// Whether both apps refuse it.
    public var refused: Bool { ![.freeShortcut, .freeDocumentKey, .freeViewerKey].contains(self) }

    /// What the reason the Plugins screen shows says, in either app.
    public var reason: String? {
        switch self {
        case .freeShortcut, .freeDocumentKey, .freeViewerKey: nil
        case .viewerKeyWithModifiers: "has modifiers, and that place takes only unmodified keys"
        case .documentKeyWithoutModifiers: "has no modifiers, and the document takes only modified keys"
        case .untakeableCharacter: "is not a key either app can take"
        default: "is already given by"
        }
    }

    /// Whether the shared table of the apps' keys claims it, which a refusal by claim needs.
    public var claimsAnAppKey: Bool { !action.claims.isDisjoint(with: AppKeys.claims) }
}

/// The roles an app's drawing code places actions at, read from its sources: each place it asks the registry for, by
/// the placement it names (`at: .viewerBar(`, `place: .findBar(`, `for: .appMenu(`, `placement: .key(`), a row's menu
/// (`rowMenu(`), the primary action (`.primary`) and the keys it takes (`registry.key(`, `registry.owners(`). A test compares them with the roles the contract says the app draws
/// (`AppSurfaces`), so a role drawn or dropped without the contract saying so fails.
public enum PlacementScan {
    public static func drawnRoles(under folders: [String], root: URL = SourceScans.root) throws -> Set<String> {
        let roles: Set<String> = ["appMenu", "primary", "rowMenu", "rowBar", "listMenu", "placeMenu", "viewerBar", "folderBar",
                                  "viewerBarEnd", "viewerMenu", "navigation", "choosing", "findBar", "unavailable",
                                  "folderUnavailable", "key"]
        let named = try NSRegularExpression(pattern: #"\b(?:at|place|placement|for):\s*(?:FileActionPlacement)?\.(\w+)\b"#)
        var found = Set<String>()
        for folder in folders {
            for url in SourceScans.swiftFiles(under: folder, root: root) {
                for raw in try String(contentsOf: url, encoding: .utf8).components(separatedBy: "\n") {
                    let line = SourceScans.code(raw)
                    for match in named.matches(in: line, range: NSRange(line.startIndex..., in: line)) {
                        let role = (line as NSString).substring(with: match.range(at: 1))
                        if roles.contains(role) { found.insert(role) }
                    }
                    if line.range(of: #"\browMenu\("#, options: .regularExpression) != nil { found.insert("rowMenu") }
                    if line.range(of: #"\bregistry\.(?:key|owners)\("#, options: .regularExpression) != nil { found.insert("key") }
                    if line.range(of: #"(?:registry|Registry\(\w*\))\.primary\b|\.primary\(\{|primary\(\s*\{"#, options: .regularExpression) != nil {
                        found.insert("primary")
                    }
                }
            }
        }
        return found
    }
}

/// The places in an app's sources that answer a key themselves: key equivalents, key commands, key handlers and the
/// text fields that take what is typed. A test names each, with what it answers, and fails on one it does not name, so
/// a new key handler cannot answer a key the shared table (`AppKeys`) and the app's actions do not claim.
public enum KeyHandlerScan {
    /// A place that answers keys: its file by path, the code on its line that it is found by, and the presses it
    /// answers where (none for one that answers only the actions' own keys, which the actions claim).
    public struct Site: Sendable {
        public let path: String, code: String, answers: [AppKey], reason: String
        public init(_ path: String, _ code: String, answers: [AppKey], because reason: String) {
            self.path = path; self.code = code; self.answers = answers; self.reason = reason
        }
    }
    /// The calls that answer a key, in both apps.
    public static let pattern = #"keyboardShortcut\(|onKeyPress|UIKeyCommand|pressesBegan|keyCommands|\.onSubmit\b|\bTextField\(|\bSecureField\(|\bTextEditor\(|override func keyDown|performKeyEquivalent|addLocalMonitorForEvents\(matching: \[?\.keyDown|cancelOperation|doCommandBy"#

    /// Each line under `folders` that answers a key and that no site names, as `path:line text`, and each site no line
    /// matches.
    public static func unnamed(under folders: [String], sites: [Site], skipping: Set<String> = [],
                               root: URL = SourceScans.root) throws -> [String] {
        var found: [String] = []
        var used = Set<Int>()
        for folder in folders {
            for url in SourceScans.swiftFiles(under: folder, root: root) {
                let path = SourceScans.relativePath(url, root: root)
                guard !skipping.contains(where: { path.hasPrefix($0) }) else { continue }
                for (number, raw) in try String(contentsOf: url, encoding: .utf8).components(separatedBy: "\n").enumerated() {
                    let trimmed = raw.trimmingCharacters(in: .whitespaces)
                    guard !trimmed.hasPrefix("//"), trimmed.range(of: pattern, options: .regularExpression) != nil else { continue }
                    if let index = sites.firstIndex(where: { $0.path == path && ($0.code.isEmpty || raw.contains($0.code)) }) {
                        used.insert(index)
                    } else {
                        found.append("\(path):\(number + 1) \(trimmed)")
                    }
                }
            }
        }
        for (index, site) in sites.enumerated() where !used.contains(index) { found.append("no line of \(site.path) holds \(site.code)") }
        return found
    }
}
