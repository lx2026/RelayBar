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

/// Each call of AppKit or UIKit for something that shows on the screen beyond the app's own views or starts another app:
/// a panel, an alert, a sheet, the share sheet, Save to Files, Finder, or opening a URL or a file elsewhere.
public enum ScreenEffectScan {
    static let pattern = try! NSRegularExpression(pattern: [
        #"\bNS(Save|Open)Panel\s*\("#, #"\bNSAlert\s*\("#, #"\.runModal\s*\("#, #"\bbeginSheet\b"#,
        #"\bNSWorkspace\s*\.\s*shared\s*\.\s*(open|activateFileViewerSelecting)\b"#, #"\bactivateFileViewerSelecting\s*\("#,
        #"\bUIApplication\s*\.\s*shared\s*\.\s*open\b"#, #"\bUIActivityViewController\s*\("#, #"\.fileExporter\s*\("#,
        #"(?<![\w.])openURL\s*\("#
    ].joined(separator: "|"))

    /// True when `line`, without its comment, calls one of them.
    public static func isCall(_ line: String) -> Bool {
        let code = SourceScans.code(line)
        return pattern.firstMatch(in: code, range: NSRange(code.startIndex..., in: code)) != nil
    }

    /// Each such call under `folder`, as `file:line text`, outside `seam`, the one file allowed them, by its path.
    public static func calls(under folder: String, allowing seam: String) throws -> [String] {
        let files = SourceScans.swiftFiles(under: folder)
        guard !files.isEmpty else { return ["no sources under \(folder)"] }
        guard files.contains(where: { SourceScans.relativePath($0) == seam }) else { return ["no seam at \(seam)"] }
        var found: [String] = []
        for url in files where SourceScans.relativePath(url) != seam {
            let text = try String(contentsOf: url, encoding: .utf8)
            for (number, line) in text.components(separatedBy: "\n").enumerated() where isCall(line) {
                found.append("\(SourceScans.relativePath(url)):\(number + 1) \(line.trimmingCharacters(in: .whitespaces))")
            }
        }
        return found
    }
}

/// Each place in production code that names a file action outside the files that define actions: no host, screen or menu
/// names one, so a place runs what the actions declare. A file defines actions by its path, never by its name.
public enum ActionNamingScan {
    /// A literal one file may hold, by the file's path from the root, with why it is not an action's id there, such as a
    /// broker's operation called "delete".
    public struct Allowance: Hashable, Sendable {
        public let path: String, literal: String, reason: String
        public init(_ path: String, _ literal: String, because reason: String) {
            self.path = path; self.literal = literal; self.reason = reason
        }
    }

    /// The lists of a type that defines actions that a feature or a plugin list may name: where all of them are given.
    static let lists: Set<String> = ["all", "reader", "plugin"]

    /// Each line under `folders`, as `path:line text`, outside `definitions` (paths from `root`) that holds a string
    /// literal equal to one of `ids`, unless an allowance names that file and literal, or that names a member of one of
    /// `types`, or of any type alias of one, other than one of its lists or where a feature gives it (`.add(`).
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
        let allowed = Set(allowances.map { "\($0.path)\u{1F}\($0.literal)" })
        for (url, text) in zip(files, texts) {
            let path = SourceScans.relativePath(url, root: root)
            guard !definitions.contains(path) else { continue }
            for (number, line) in lines(text).enumerated() {
                let place = "\(path):\(number + 1) \(line.raw.trimmingCharacters(in: .whitespaces))"
                let code = line.code
                for match in member.matches(in: code, range: NSRange(code.startIndex..., in: code)) {
                    let name = (code as NSString).substring(with: match.range(at: 2))
                    if !lists.contains(name), !code.contains(".add(") { found.append(place) }
                }
                if line.literals.contains(where: { ids.contains($0) && !allowed.contains("\(path)\u{1F}\($0)") }) {
                    found.append(place)
                }
            }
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
        ]
        for (path, text) in files {
            let url = root.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try text.write(to: url, atomically: true, encoding: .utf8)
        }
        let found = try namings(ids: ["zz-named"], types: ["LibraryActions"], definitions: ["Sources/Defs/LibraryActions.swift"],
                                folders: ["Sources"], root: root)
        let expected = ["Sources/Host/Literal.swift:1", "Sources/Host/Alias.swift:2", "Sources/Host/Alias2.swift:2",
                        "Sources/Host/Meta.swift:2", "Sources/Other/LibraryActions.swift:1", "Sources/Host/AfterURL.swift:1",
                        "Sources/Host/Lines.swift:2"]
        let missed = expected.filter { place in !found.contains { $0.hasPrefix(place + " ") } }
        let wrong = found.filter { $0.hasPrefix("Sources/Host/Clean.swift") || $0.hasPrefix("Sources/Defs/") }
        return missed.map { "missed \($0)" } + wrong.map { "flagged \($0)" }
    }
}
