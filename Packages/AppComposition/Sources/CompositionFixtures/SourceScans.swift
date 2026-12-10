import Foundation

/// The scans both apps' tests run over their production sources, written once.
public enum SourceScans {
    /// The repository's root, from this file's place in it.
    public static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    /// The Swift files under `folder`, relative to `root`, without build products.
    public static func swiftFiles(under folder: String, root: URL = root) -> [URL] {
        let base = root.appendingPathComponent(folder)
        return (FileManager.default.enumerator(at: base, includingPropertiesForKeys: nil)?.compactMap { $0 as? URL } ?? [])
            .filter { $0.pathExtension == "swift" && !$0.path.contains("/.build/") }
            .sorted { $0.path < $1.path }
    }

    /// A file's path from the root, such as `Apps/RelayBar/Sources/ReaderKit/Services/ScreenEffects.swift`.
    public static func relativePath(_ url: URL, root: URL = root) -> String {
        let path = url.resolvingSymlinksInPath().standardizedFileURL.path
        let base = root.resolvingSymlinksInPath().standardizedFileURL.path + "/"
        return path.hasPrefix(base) ? String(path.dropFirst(base.count)) : path
    }

    /// A line without its comment.
    public static func code(_ line: String) -> String {
        line.range(of: "//").map { String(line[..<$0.lowerBound]) } ?? line
    }
}

/// Each use of AppKit, UIKit or SwiftUI for something that shows on the screen beyond the app's own views or starts
/// another app: a panel of any kind, an alert, a sheet run by AppKit, sharing, Quick Look, Finder, opening a URL, a file or
/// an application, a window shown, ordered in front, made key or taken to full screen, the app coming forward, joining the
/// Dock, unhiding or quitting, and the About panel. The types themselves count wherever they are named; a member counts
/// in every spelling that reaches it, through a stored or passed `NSWorkspace`, `NSApplication` or `UIApplication`, a
/// selector or a string naming it. A line counts without its comments; string literals are kept, so a selector named by a
/// string is caught. A literal built by concatenation or an escape cannot be caught by any scan and is forbidden.
public enum ScreenEffectScan {
    /// A file allowed such uses, by its path from the root, with why.
    public struct Allowance: Hashable, Sendable {
        public let path: String, reason: String
        public init(_ path: String, because reason: String) { self.path = path; self.reason = reason }
    }

    /// What a shared object may be asked without showing anything: anything else on it counts, including holding it.
    static let readers = [
        "NSWorkspace": "notificationCenter|accessibilityDisplayShouldReduceMotion|icon\\w*|urlForApplication\\w*|frontmostApplication|runningApplications",
        "UIApplication": "connectedScenes|applicationState|supportsMultipleScenes|preferredContentSizeCategory",
    ]

    static let pattern: NSRegularExpression = {
        let types = [
            "NSSavePanel", "NSOpenPanel", "NSAlert", "NSSharingServicePicker", "NSSharingService", "QLPreviewPanel",
            "QLPreviewController", "NSColorPanel", "NSFontPanel", "NSPrintPanel", "NSPrintOperation", "NSPageLayout",
            "NSDocumentController", "NSRunningApplication", "NSWindowController", "UIActivityViewController",
            "UIDocumentPickerViewController", "UIDocumentInteractionController", "UIPrintInteractionController",
            "SFSafariViewController", "PHPickerViewController", "UIImagePickerController", "ShareLink", "OpenURLAction",
            // Menus, popovers and help tags put on the screen from code.
            "NSPopover", "NSHelpManager", "UIMenuController", "UIEditMenuInteraction", "UIPopoverPresentationController",
        ]
        let members = [
            // Panels, alerts and AppKit sheets.
            #"runModal\w*"#, #"beginSheet\w*"#, #"beginCriticalSheet\w*"#, #"beginModalSession\w*"#, #"presentError"#,
            #"\.begin\s*(\{|\(\s*completionHandler)"#,
            // Finder, other apps, URLs.
            #"activateFileViewerSelecting"#, #"inFileViewerRootedAtPath"#, #"openApplication"#,
            #"\.open\s*\(\s*[^,()]+,\s*options\s*:"#,
            #"launchApplication\w*"#, #"withApplicationAt"#, #"openFile\s*\("#, #"/usr/bin/open\b"#, #"LSOpen\w*"#,
            #"showHelp"#, #"(?<![\w.])openURL\s*\("#, #"\\\.\s*(openURL|openWindow|openDocument|openSettings|openImmersiveSpace)\b"#,
            #"\bLink\s*\("#, #"requestSceneSessionActivation"#,
            // SwiftUI's system panels and Quick Look.
            #"\.(fileExporter|fileImporter|fileMover|fileDialog\w*|quickLookPreview)\s*\("#,
            // Menus, popovers and help tags shown from code.
            #"(?<!ScreenEffects\.)\bpopUp\s*\("#, #"popUpContextMenu"#, #"popUpStatusItemMenu"#, #"\.show\s*\(\s*relativeTo"#,
            #"showContextHelp"#, #"presentEditMenu"#, #"showMenu\s*\(\s*from"#, #"\.performClick\s*\("#,
            #"\.present\s*\([^)]*animated\s*:"#,
            // Windows.
            #"makeKeyAndOrderFront"#, #"orderFront\w*"#, #"orderBack\s*\("#, #"orderWindow"#, #"\.makeKey\s*\(\s*\)"#,
            #"\.makeMain\s*\(\s*\)"#, #"\.order\s*\(\s*\.(above|below)"#, #"setIsVisible"#, #"deminiaturize"#,
            #"(?<!ScreenEffects\.)toggleFullScreen\s*\((?!\s*\))"#, #"showWindow"#,
            // The app.
            #"(?<!ScreenEffects)\.activate\s*\(\s*\)"#, #"\bactivate\s*\(\s*(options|from|ignoringOtherApps)"#,
            #"activateIgnoringOtherApps"#, #"\.terminate\s*\(\s*[^)\s]"#, #"(?<!ScreenEffects\.)\bunhide\w*\s*\("#, #"requestUserAttention"#,
            #"(\bNSApp\b|\bNSApplication(\s*\.\s*shared)?)\s*\??\s*\.\s*(setActivationPolicy|activate\w*|terminate|hide\w*|unhide\w*|arrangeInFront|orderFront\w*)\b"#,
            #"\b(hideOtherApplications|unhideAllApplications|arrangeInFront|performMiniaturize|performZoom|miniaturize)\b"#,
        ]
        var holding = [#"(:|\bas[!?]?)\s*(NSWorkspace|UIApplication)\b(?!\s*\.)"#, #"(?<!ScreenEffects)\.setActivationPolicy\s*\("#,
                       #"\b(NSWorkspace|UIApplication)\s*\(\s*\)"#,
                       #"=\s*(NSApp|NSApplication\s*\.\s*shared)\s*(;|,|\)|$)"#]
        for (type, allowed) in readers {
            holding.append("\\b\(type)\\s*\\.\\s*shared\\b(?!\\s*\\??\\s*\\.\\s*(\(allowed))\\b)")
        }
        let parts = ["\\b(" + types.joined(separator: "|") + ")\\b"] + members + holding
        return try! NSRegularExpression(pattern: parts.map { "(?:\($0))" }.joined(separator: "|"))
    }()

    /// True when `line`, without its comment, uses one of them; a function's declared name does not count.
    public static func isCall(_ line: String) -> Bool {
        // A declaration's own name is not a use of it: an override that keeps a window off screen declares one.
        let code = SourceScans.code(line).replacingOccurrences(of: #"\bfunc\s+\w+"#, with: "func _", options: .regularExpression)
        return pattern.firstMatch(in: code, range: NSRange(code.startIndex..., in: code)) != nil
    }

    /// Each such use under `folders`, as `file:line text`, outside the files `allowances` name, by their paths.
    public static func calls(under folders: [String], allowing allowances: [Allowance], root: URL = SourceScans.root) throws -> [String] {
        var found: [String] = []
        var files: [URL] = []
        for folder in folders {
            let under = SourceScans.swiftFiles(under: folder, root: root)
            if under.isEmpty { found.append("no sources under \(folder)") }
            files += under
        }
        let paths = Set(files.map { SourceScans.relativePath($0, root: root) })
        for allowance in allowances where !paths.contains(allowance.path) { found.append("no file at \(allowance.path)") }
        let allowed = Set(allowances.map(\.path))
        for url in files where !allowed.contains(SourceScans.relativePath(url, root: root)) {
            let text = try String(contentsOf: url, encoding: .utf8)
            for (number, line) in text.components(separatedBy: "\n").enumerated() where isCall(line) {
                found.append("\(SourceScans.relativePath(url, root: root)):\(number + 1) \(line.trimmingCharacters(in: .whitespaces))")
            }
        }
        return found
    }

    /// Lines that reach a screen effect in each way the reviews named, and lines that do not; returns each the scan gets
    /// wrong, empty when it gets every one right.
    public static func missedDodges() -> [String] {
        let effects = [
            "let panel = NSSavePanel()", "let panel = NSSavePanel.init()", "panel.begin { _ in }", "panel.begin(completionHandler: done)",
            "let p = NSOpenPanel()", "let alert = NSAlert()", "panel.runModal()", "window.beginSheet(sheet)",
            "window.beginSheetModal(for: window) { _ in }", "alert.beginSheetModal(for: w)", "NSWorkspace.shared.open(url)",
            "NSWorkspace.shared.activateFileViewerSelecting([u])", "let w = NSWorkspace.shared; w.open(u)", "let w = NSWorkspace.shared",
            "let w: NSWorkspace = .shared", "func show(on w: NSWorkspace) {}", "(any as! NSWorkspace).open(u)",
            "_ = NSWorkspace .shared .open(url)", "NSWorkspace.shared.selectFile(path, inFileViewerRootedAtPath: \"\")",
            "w.selectFile(path, inFileViewerRootedAtPath: root)", "NSWorkspace.shared.openApplication(at: u, configuration: c)",
            "let picker = NSSharingServicePicker(items: [u])", "NSSharingService(named: .sendViaAirDrop)",
            "QLPreviewPanel.shared().makeKeyAndOrderFront(nil)", "@Environment(\\.openURL) private var openURL", "openURL(url)",
            "@Environment(\\.openWindow) var openWindow", "Link(\"Site\", destination: url)", "ShareLink(item: text)",
            ".fileExporter(isPresented: $x, item: y, contentTypes: [.data])", ".quickLookPreview($url)",
            "UIApplication.shared.open(url)", "let app = UIApplication.shared", "app.open(url, options: [:])",
            "UIActivityViewController(activityItems: [], applicationActivities: nil)",
            "NSApplication.shared.orderFrontStandardAboutPanel(nil)", "NSApp.sendAction(Selector((\"orderFrontStandardAboutPanel:\")), to: nil, from: nil)",
            "window.toggleFullScreen(nil)", "w.toggleFullScreen(self)", "NSApp.sendAction(#selector(NSWindow.toggleFullScreen(_:)), to: nil, from: nil)",
            "window.makeKeyAndOrderFront(nil)", "library.store.window()?.makeKeyAndOrderFront(nil)", "window.orderFrontRegardless()",
            "window.makeKey()", "window.deminiaturize(nil)", "controller.showWindow(nil)", "NSApplication.shared.activate()",
            "NSApp.activate(ignoringOtherApps: true)", "app.activate()", "let s = NSSelectorFromString(\"activateIgnoringOtherApps:\")",
            "NSRunningApplication.current.activate(options: [])", "NSApplication.shared.setActivationPolicy(.regular)",
            "NSApp.setActivationPolicy(.regular)", "let app = NSApplication.shared", "NSApplication.shared.terminate(nil)",
            "app.terminate(self)", "NSApp.unhideWithoutActivation()", "NSApp.requestUserAttention(.critical)",
            "open.executableURL = URL(fileURLWithPath: \"/usr/bin/open\")",
            "app.addItem(standard(\"Show All\", #selector(NSApplication.unhideAllApplications(_:)), \"\"))",
            "NSMenuItem(title: \"Hide\", action: #selector(NSApplication.hide(_:)), keyEquivalent: \"h\")",
            "windows.addItem(NSMenuItem(title: \"Minimize\", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: \"m\"))",
            "window.miniaturize(nil)", "NSApp.hideOtherApplications(nil)", "app.setActivationPolicy(.regular)",
            "menu.popUp(positioning: nil, at: point, in: self)", "menu.popUp (positioning: item, at: .zero, in: view)",
            "NSMenu.popUpContextMenu(menu, with: event, for: view)", "statusItem.popUpStatusItemMenu(menu)",
            "let popover = NSPopover()", "popover.show(relativeTo: rect, of: view, preferredEdge: .maxY)",
            "NSHelpManager.shared.showContextHelp(for: self, locationHint: point)", "button.performClick(nil)",
            "UIMenuController.shared.showMenu(from: view, rect: rect)", "interaction.presentEditMenu(with: configuration)",
            "controller.present(sheet, animated: true)", "let p = controller.popoverPresentationController as UIPopoverPresentationController?",
        ]
        let quiet = [
            "// NSAlert() in a comment", "/// shows NSWorkspace.shared.open(url)", "ScreenEffects.open(url, with: openURL)",
            "ScreenEffects.toggleFullScreen(window)", "ScreenEffects.activate()", "ScreenEffects.bringForward(window)",
            "let center = NSWorkspace.shared.notificationCenter", "NSWorkspace.shared.accessibilityDisplayShouldReduceMotion",
            "forName: NSWorkspace.didWakeNotification,", "UIApplication.shared.applicationState != .background",
            "for scene in UIApplication.shared.connectedScenes {}", "public func toggleFullScreen() {", "store.toggleFullScreen()",
            "try catalog.activate(url, rootID: record.id)", "NSLayoutConstraint.activate([a, b])", "process.terminate()",
            "selectFile(item)", "selectFile(photo, keepingSelection: keepingSelection)", "comments.begin()",
            "findTypeAhead.begin(in: window())", "NSApp.appearance = nil", "guard let window = NSApp?.mainWindow ?? NSApp?.keyWindow",
            "open override func makeKeyAndOrderFront(_ sender: Any?) { orderInOffscreen() }", "NavigationLink(value: x) { }",
            "openLink(url)", "FavoriteRecord.makeKey(rootID: rootID, relativePath: path)", "ScreenEffects.unhideWithoutActivation()",
            "app.addItem(standard(.showAll, \"Show All\", \"\"))",
            "func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {",
            "ScreenEffects.setActivationPolicy(.regular)", "ScreenEffects.minimize(window)",
            "ScreenEffects.popUp(menu, at: point, in: self)", "button.toolTip = \"Library actions\"", ".popoverCard()",
            "func popoverIconMenu(style: PopoverIconButtonStyle = .row()) -> some View {",
        ]
        return effects.filter { !isCall($0) }.map { "missed \($0)" } + quiet.filter(isCall).map { "flagged \($0)" }
    }
}

/// Each place in production code that names a file action outside the files that define actions: no host, screen or menu
/// names one, so a place runs what the actions declare. A file defines actions by its path, never by its name.
public enum ActionNamingScan {
    /// A literal one declaration may hold, by its file's path from the root and the code that declares or uses it, as
    /// written on its line, with why it is not an action's id there, such as a broker's operation called "delete": the
    /// same literal elsewhere in that file is still found. An allowance no line matches is reported, so none outlives
    /// its declaration.
    public struct Allowance: Hashable, Sendable {
        public let path: String, literal: String, declaration: String, reason: String
        public init(_ path: String, _ literal: String, in declaration: String, because reason: String) {
            self.path = path; self.literal = literal; self.declaration = declaration; self.reason = reason
        }
        func allows(_ path: String, _ literal: String, on line: String) -> Bool {
            self.path == path && self.literal == literal && line.contains(declaration)
        }
    }

    /// The lists of a type that defines actions that a feature or a plugin list may name: where all of them are given.
    static let lists: Set<String> = ["all", "reader", "plugin"]

    /// Each line under `folders`, as `path:line text`, outside `definitions` (paths or folders from `root`) that holds a string
    /// literal equal to one of `ids`, unless an allowance names that file and literal, or that names a member of one of
    /// `types`, or of any type alias of one, other than one of its lists, where a feature gives it (`.add(`) or where a plugin declares it (`PluginActions(`).
    public static func namings(ids: Set<String>, types: Set<String>, definitions: Set<String>, folders: [String],
                               allowing allowances: [Allowance] = [], root: URL = SourceScans.root) throws -> [String] {
        var found: [String] = []
        var files: [URL] = []
        for folder in folders {
            let under = SourceScans.swiftFiles(under: folder, root: root)
            if under.isEmpty { found.append("no sources under \(folder)") }
            files += under
        }
        let texts = try files.map { try String(contentsOf: $0, encoding: .utf8) }
        let names = aliases(of: types, in: texts)
        let member = try NSRegularExpression(
            pattern: #"\b("# + names.sorted().map(NSRegularExpression.escapedPattern).joined(separator: "|") + #")\s*\.\s*(\w+)"#)
        var used = Set<Allowance>()
        for (url, text) in zip(files, texts) {
            let path = SourceScans.relativePath(url, root: root)
            guard !definitions.contains(where: { path.hasPrefix($0) }) else { continue }
            for (number, line) in lines(text).enumerated() {
                let place = "\(path):\(number + 1) \(line.raw.trimmingCharacters(in: .whitespaces))"
                let code = line.code
                for match in member.matches(in: code, range: NSRange(code.startIndex..., in: code)) {
                    let name = (code as NSString).substring(with: match.range(at: 2))
                    if !lists.contains(name), !code.contains(".add("), !code.contains("PluginActions(") { found.append(place) }
                }
                for literal in line.literals where ids.contains(literal) {
                    if let allowance = allowances.first(where: { $0.allows(path, literal, on: line.raw) }) {
                        used.insert(allowance)
                    } else {
                        found.append(place)
                        break
                    }
                }
            }
        }
        for allowance in allowances where !used.contains(allowance) {
            found.append("no line of \(allowance.path) holds \"\(allowance.literal)\" in \(allowance.declaration)")
        }
        return found
    }

    /// `types` and every name that stands for one of them: a type alias of one, of an alias, or a name given its
    /// metatype, followed until nothing new is found.
    static func aliases(of types: Set<String>, in texts: [String]) -> Set<String> {
        let alias = try! NSRegularExpression(pattern: #"\btypealias\s+(\w+)\s*(?:<[^>]*>)?\s*=\s*([\w.]+)"#)
        let metatype = try! NSRegularExpression(pattern: #"\b(\w+)\s*(?::[^=]*)?=\s*([\w.]+)\.self\b"#)
        var names = types
        var changed = true
        while changed {
            changed = false
            for text in texts {
                let code = lines(text).map(\.code).joined(separator: "\n")
                for pattern in [alias, metatype] {
                    for match in pattern.matches(in: code, range: NSRange(code.startIndex..., in: code)) {
                        let name = (code as NSString).substring(with: match.range(at: 1))
                        let target = (code as NSString).substring(with: match.range(at: 2))
                        let last = target.split(separator: ".").last.map(String.init) ?? target
                        if names.contains(last) || names.contains(target), names.insert(name).inserted { changed = true }
                    }
                }
            }
        }
        return names
    }

    /// One line of source: as written, its code without comments, and the string literals on it. A literal over several
    /// lines counts each of its lines, trimmed.
    struct Line { var raw: String; var code = ""; var literals: [String] = [] }

    static func lines(_ text: String) -> [Line] {
        var result: [Line] = []
        var multiline = false
        for raw in text.components(separatedBy: "\n") {
            var line = Line(raw: raw)
            let characters = Array(raw)
            var index = 0
            var literal: String?
            if multiline {
                if let end = raw.range(of: "\"\"\"") {
                    line.literals.append(String(raw[..<end.lowerBound]).trimmingCharacters(in: .whitespaces))
                    multiline = false
                    index = raw.distance(from: raw.startIndex, to: end.upperBound)
                } else {
                    line.literals.append(raw.trimmingCharacters(in: .whitespaces))
                    result.append(line)
                    continue
                }
            }
            while index < characters.count {
                let character = characters[index]
                if var open = literal {
                    if character == "\\", index + 1 < characters.count {
                        open.append(characters[index + 1]); index += 2; literal = open; continue
                    }
                    if character == "\"" { line.literals.append(open); line.code.append("\"\""); literal = nil } else { open.append(character); literal = open }
                    index += 1
                    continue
                }
                if character == "/", index + 1 < characters.count, characters[index + 1] == "/" { break }
                if character == "\"" {
                    if index + 2 < characters.count, characters[index + 1] == "\"", characters[index + 2] == "\"" {
                        multiline = true
                        break
                    }
                    literal = ""
                    index += 1
                    continue
                }
                line.code.append(character)
                index += 1
            }
            result.append(line)
        }
        return result
    }
}

public extension ActionNamingScan {
    /// The scan run over a made-up tree, one file for each way of naming an action without spelling its type: an id
    /// compared in a file that never names the action types, a type alias of a type that defines actions, a file named
    /// like a definition at another path, a literal after a URL on the same line, and an id in a literal of several
    /// lines. Returns each dodge the scan missed, and any place it flagged in a file that names nothing; empty when the
    /// scan catches every one.
    static func missedDodges() throws -> [String] {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("action-naming-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let files: [String: String] = [
            "Sources/Defs/LibraryActions.swift": #"enum LibraryActions { static let named = Action(id: "zz-named") }"#,
            "Sources/Host/Literal.swift": #"let shown = entries.first { $0.id == "zz-named" }"#,
            "Sources/Host/Alias.swift": "typealias Acts = LibraryActions\nlet found = Acts.named",
            "Sources/Host/Alias2.swift": "typealias Again = Acts\nlet again = Again.named",
            "Sources/Host/Meta.swift": "let kind = LibraryActions.self\nlet meta = kind.named",
            "Sources/Other/LibraryActions.swift": #"let named = "zz-named""#,
            "Sources/Host/AfterURL.swift": #"let link = "https://example.com"; let id = "zz-named""#,
            "Sources/Host/Lines.swift": "let text = \"\"\"\n  zz-named\n  \"\"\"",
            "Sources/Host/Clean.swift": "// \"zz-named\" in a comment\nlet all = LibraryActions.all\nlet word = \"zz-named-not\"",
            "Sources/Host/Allowed.swift": "broker.run(operation: \"zz-named\")\nlet shown = entries.first { $0.id == \"zz-named\" }",
        ]
        for (path, text) in files {
            let url = root.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try text.write(to: url, atomically: true, encoding: .utf8)
        }
        let found = try namings(ids: ["zz-named"], types: ["LibraryActions"], definitions: ["Sources/Defs/LibraryActions.swift"],
                                folders: ["Sources"],
                                allowing: [.init("Sources/Host/Allowed.swift", "zz-named", in: "broker.run(operation:",
                                                 because: "the broker's operation")], root: root)
        let expected = ["Sources/Host/Literal.swift:1", "Sources/Host/Alias.swift:2", "Sources/Host/Alias2.swift:2",
                        "Sources/Host/Meta.swift:2", "Sources/Other/LibraryActions.swift:1", "Sources/Host/AfterURL.swift:1",
                        "Sources/Host/Lines.swift:2", "Sources/Host/Allowed.swift:2"]
        let missed = expected.filter { place in !found.contains { $0.hasPrefix(place + " ") } }
        let wrong = found.filter {
            $0.hasPrefix("Sources/Host/Clean.swift") || $0.hasPrefix("Sources/Defs/") || $0.hasPrefix("Sources/Host/Allowed.swift:1 ")
                || $0.hasPrefix("no line of")
        }
        return missed.map { "missed \($0)" } + wrong.map { "flagged \($0)" }
    }
}
