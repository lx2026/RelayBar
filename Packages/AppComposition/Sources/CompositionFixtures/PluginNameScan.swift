import Foundation

/// Finds production code that names a plugin: a plugin's constant, an accessor of one plugin's own value, or a
/// plugin's id or former id as a string. Outside a plugin's own declarations, the place an app lists the plugins it
/// mounts, the kernel and the Plugins screens' composers, code asks what a place declares and names no plugin.
///
/// Each hit is keyed by its file, relative to the scanned folder, and the declaration it sits in
/// (`MobileCore/CompositionTree.swift:tree`); a string id also carries its value (`File.swift:decl:"paper"`), so an
/// allowance for a word that happens to be an id covers that word in that declaration only.
public enum PluginNameScan {
    public struct Hit: CustomStringConvertible, Sendable {
        public let place: String
        public let line: Int
        public let text: String
        public var description: String { "\(place) (line \(line)): \(text)" }
    }

    /// The plugins' ids and former ids, and the names of the constants that hold their descriptors, read from every
    /// folder of `roots`: what the scan looks for.
    public struct Names: Sendable {
        public var ids: Set<String> = []
        public var constants: Set<String> = []
    }

    /// Accessors of one plugin's own value, named by a type outside the plugin.
    public static let accessors = [
        #"\b(?:PreviewPlugins|ReaderPlugins|RelayPlugins)\.\w+"#, #"\bPaperAppearance\.plugin\b"#,
        #"\b(?:KindAddition|BuiltInKinds)\.moreImages\b"#,
    ]

    public static func swiftFiles(in folder: URL) -> [URL] {
        (FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)?.compactMap { $0 as? URL } ?? [])
            .filter { $0.pathExtension == "swift" }.sorted { $0.path < $1.path }
    }

    public static func names(in roots: [URL]) throws -> Names {
        var names = Names()
        let descriptor = try NSRegularExpression(pattern: #"PluginDescriptor\(\s*id:\s*"([^"]+)""#)
        let former = try NSRegularExpression(pattern: #"formerIDs:\s*\[([^\]]*)\]"#)
        let quoted = try NSRegularExpression(pattern: #""([^"]+)""#)
        let constant = try NSRegularExpression(
            pattern: #"\blet\s+(\w+)\s*(?::\s*PluginDescriptor\s*)?=\s*(?:PluginDescriptor\(|(?:PreviewPlugins|ReaderPlugins|RelayPlugins)\.(?!all\b)\w+\s*$|PaperAppearance\.plugin\s*$)"#,
            options: [.anchorsMatchLines])
        for file in roots.flatMap(swiftFiles) {
            let text = try String(contentsOf: file, encoding: .utf8)
            let range = NSRange(text.startIndex..., in: text)
            for match in descriptor.matches(in: text, range: range) { names.ids.insert(text[match.range(at: 1)]) }
            for match in former.matches(in: text, range: range) {
                let list = text[match.range(at: 1)]
                let inner = NSRange(list.startIndex..., in: list)
                for id in quoted.matches(in: list, range: inner) { names.ids.insert(list[id.range(at: 1)]) }
            }
            for match in constant.matches(in: text, range: range) {
                // A descriptor held in a type is reached through the type, which `accessors` covers.
                let line = text[text.lineRange(for: Range(match.range, in: text)!)]
                if !line.contains("static ") { names.constants.insert(text[match.range(at: 1)]) }
            }
        }
        return names
    }

    /// Every line of the folder's Swift files that names a plugin, outside comments.
    public static func hits(in folder: URL, names: Names) throws -> [Hit] {
        let constants = names.constants.sorted().map { #"\b"# + NSRegularExpression.escapedPattern(for: $0) + #"\b"# }
        let code = try NSRegularExpression(pattern: (accessors + constants).joined(separator: "|"))
        let ids = names.ids.sorted().map { "\"" + $0 + "\"" }
        var hits: [Hit] = []
        let root = folder.resolvingSymlinksInPath().path
        for file in swiftFiles(in: folder) {
            let relative = String(file.resolvingSymlinksInPath().path.dropFirst(root.count + 1))
            let lines = try String(contentsOf: file, encoding: .utf8).split(separator: "\n", omittingEmptySubsequences: false)
            for (index, line) in lines.enumerated() {
                let text = String(line)
                let trimmed = text.trimmingCharacters(in: .whitespaces)
                guard !trimmed.hasPrefix("//") else { continue }
                let place = relative + ":" + declaration(lines, index)
                if code.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil {
                    hits.append(Hit(place: place, line: index + 1, text: trimmed))
                }
                for id in ids where text.contains(id) {
                    hits.append(Hit(place: place + ":" + id, line: index + 1, text: trimmed))
                }
            }
        }
        return hits
    }

    /// The declaration a line sits in: the function, initialiser, case or type it is in, or the constant or property
    /// it declares at file or type level; for a line inside one, the nearest earlier line indented less that declares
    /// one.
    public static func declaration(_ lines: [Substring], _ index: Int) -> String {
        enum Kind { case member, value, type }
        func indent(_ line: Substring) -> Int { line.prefix { $0 == " " }.count }
        func name(_ line: Substring) -> (String, Kind)? {
            let text = String(line)
            for (pattern, kind) in [(#"\bfunc\s+(\w+)"#, Kind.member), (#"\b(init)\("#, .member),
                                    (#"\b(?:struct|enum|class|extension|actor)\s+(\w+)"#, .type),
                                    (#"^\s*(?:@\w+(?:\([^)]*\))?\s+)*(?:(?:public|package|private|fileprivate|internal|static|nonisolated|lazy)\s+)*(?:let|var)\s+(\w+)"#, .value),
                                    (#"^\s*case\s+(\w+)"#, .member)] {
                guard let regex = try? NSRegularExpression(pattern: pattern),
                      let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { continue }
                return (String(text[Range(match.range(at: 1), in: text)!]), kind)
            }
            return nil
        }
        func enclosing(_ from: Int, depth: Int) -> (String, Kind)? {
            for line in lines[..<from].reversed()
            where indent(line) < depth && !line.trimmingCharacters(in: .whitespaces).isEmpty {
                // A value that opens no block holds nothing below it.
                let opens = ["{", "(", "["].contains { line.trimmingCharacters(in: .whitespaces).hasSuffix($0) }
                if let found = name(line), found.1 != .value || opens { return found }
            }
            return nil
        }
        let parent = enclosing(index, depth: indent(lines[index]))
        if let own = name(lines[index]), own.1 != .value || parent == nil || parent?.1 == .type { return own.0 }
        return parent?.0 ?? ""
    }

    /// The hits not allowed, as lines to report.
    public static func unexplained(_ hits: [Hit], allowed: [String: String]) -> [String] {
        hits.filter { allowed[$0.place] == nil }.map(\.description)
    }

    /// The allowances no hit uses: each must still be needed.
    public static func unused(_ allowed: [String: String], hits: [Hit]) -> [String] {
        let used = Set(hits.map(\.place))
        return allowed.keys.filter { !used.contains($0) }.sorted()
    }
}

private extension String {
    subscript(_ range: NSRange) -> String { String(self[Range(range, in: self)!]) }
}

private extension Substring {
    subscript(_ range: NSRange) -> String { String(self[Range(range, in: self)!]) }
}
