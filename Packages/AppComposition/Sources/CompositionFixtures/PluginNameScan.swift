import Composition
import Foundation

/// Finds production code that names a plugin. Outside a plugin's own declarations, the place an app lists the plugins
/// it mounts, the kernel and the Plugins screens' composers, code asks what a place declares and names no plugin.
///
/// What a plugin is named by comes from the app's real plugin list at test time: each plugin's id, former ids and
/// title. In the sources the scan then finds every construction of a `PluginDescriptor`, every constant whose value
/// holds a plugin (a descriptor, another such constant, or a plugin's id or title), whatever type holds it, and every
/// reference to one; and every string that is a plugin's id or title. Text resources and property lists are read too.
///
/// Each hit is keyed by its file, relative to the scanned folder, and the declaration it sits in, found by its brackets
/// (`MobileCore/CompositionTree.swift:MobileComposition.tree`); a string also carries its value
/// (`File.swift:decl:"paper"`), so an allowance for a word that happens to be an id covers that word there only.
public enum PluginNameScan {
    public struct Hit: CustomStringConvertible, Sendable {
        public let place: String
        public let line: Int
        public let text: String
        public var description: String { "\(place) (line \(line)): \(text)" }
    }

    /// What the scan looks for.
    public struct Names: Sendable {
        /// Each plugin's id and former ids.
        public var ids: Set<String> = []
        /// Each plugin's title.
        public var titles: Set<String> = []
        /// Constants at file level that hold a plugin, by name.
        public var constants: Set<String> = []
        /// Constants a type holds that hold a plugin, as `Type.name`.
        public var members: Set<String> = []
    }

    /// The file kinds read besides Swift: text resources and property lists.
    public static let textExtensions: Set<String> = ["plist", "json", "html", "md", "txt", "csv", "ipynb", "js", "css",
                                                     "strings", "xml", "h", "modulemap"]

    public static func swiftFiles(in folder: URL) -> [URL] { files(in: folder).filter { $0.pathExtension == "swift" } }

    static func files(in folder: URL) -> [URL] {
        (FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)?.compactMap { $0 as? URL } ?? [])
            .filter { $0.pathExtension == "swift" || textExtensions.contains($0.pathExtension) }
            .sorted { $0.path < $1.path }
    }

    /// The names of `plugins`, the app's real list, and the constants in the Swift files of `roots` that hold one.
    public static func names(of plugins: [PluginDescriptor], in roots: [URL]) throws -> Names {
        let sources = try roots.flatMap(swiftFiles).map { try String(contentsOf: $0, encoding: .utf8) }
        return try Self.names(of: plugins, sources: sources)
    }

    /// The names of `plugins` and the constants in `sources`, Swift text, that hold one: for a sample.
    public static func names(of plugins: [PluginDescriptor], sources: [String]) throws -> Names {
        var names = Names()
        for plugin in plugins {
            names.ids.insert(plugin.id)
            names.ids.formUnion(plugin.formerIDs)
            names.titles.insert(plugin.title)
        }
        try names.findConstants(in: sources.map(SwiftOutline.init))
        return names
    }

    /// The place of each read `pattern` matches in `text`, outside comments and strings, as `file:Type.member`.
    public static func places(of pattern: NSRegularExpression, swift text: String, file: String) -> [Hit] {
        let outline = SwiftOutline(text)
        let code = outline.code as NSString
        return pattern.matches(in: outline.code, range: NSRange(location: 0, length: code.length)).map {
            Hit(place: file + ":" + outline.place($0.range.location), line: outline.line($0.range.location),
                text: outline.lineText($0.range.location))
        }
    }

    /// The names of the plugins written in the Swift sources themselves: for a scan over sources whose plugin list it
    /// cannot load, such as a sample.
    public static func names(in roots: [URL], plugins: [PluginDescriptor] = []) throws -> Names {
        try names(of: plugins, in: roots)
    }

    /// Every place in the folder's files that names a plugin, outside comments.
    public static func hits(in folder: URL, names: Names) throws -> [Hit] {
        let root = folder.resolvingSymlinksInPath().path
        var found: [Hit] = []
        for file in files(in: folder) {
            let relative = String(file.resolvingSymlinksInPath().path.dropFirst(root.count + 1))
            let text = try String(contentsOf: file, encoding: .utf8)
            found += file.pathExtension == "swift" ? try Self.hits(swift: text, file: relative, names: names)
                : Self.hits(resource: text, file: relative, names: names)
        }
        return found
    }

    /// The hits in one Swift source.
    public static func hits(swift text: String, file: String, names: Names) throws -> [Hit] {
        let outline = SwiftOutline(text)
        var hits: [Hit] = []
        func hit(_ offset: Int, suffix: String = "") {
            hits.append(Hit(place: file + ":" + outline.place(offset) + suffix, line: outline.line(offset),
                            text: outline.lineText(offset)))
        }
        for match in try names.matches(in: outline) { hit(match.location) }
        for literal in outline.literals where names.ids.contains(literal.text) || names.titles.contains(literal.text) {
            hit(literal.offset, suffix: ":\"" + literal.text + "\"")
        }
        return hits.sorted { $0.line < $1.line }
    }

    /// The hits in a text resource or property list: each id or title standing as a whole value, quoted or between
    /// tags, keyed by the file and the value.
    public static func hits(resource text: String, file: String, names: Names) -> [Hit] {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        var hits: [Hit] = []
        for (index, line) in lines.enumerated() {
            for value in names.ids.union(names.titles).sorted()
            where ["\"\(value)\"", ">\(value)<", "'\(value)'"].contains(where: line.contains) {
                hits.append(Hit(place: file + ":\"" + value + "\"", line: index + 1,
                                text: line.trimmingCharacters(in: .whitespaces)))
            }
        }
        return hits
    }

    /// Where the shared sources name a shared plugin on purpose, each declaration with its reason. Each app's scan
    /// reads the shared sources too, with its own plugins' names, and adds the words its own ids share there.
    public static let sharedAllowed: [String: String] = [
        // Each shared plugin's own declarations: its descriptor, its id, title and former ids.
        "PreviewSupport/PreviewPolicy.swift:PreviewPlugins.notebook": "Notebook Preview's descriptor",
        "PreviewSupport/PreviewPolicy.swift:PreviewPlugins.notebook:\"notebook-preview\"": "Notebook Preview's id",
        "PreviewSupport/PreviewPolicy.swift:PreviewPlugins.notebook:\"Notebook Preview\"": "Notebook Preview's title",
        "PreviewSupport/PreviewPolicy.swift:PreviewPlugins.table": "Table Preview's descriptor",
        "PreviewSupport/PreviewPolicy.swift:PreviewPlugins.table:\"table-preview\"": "Table Preview's id",
        "PreviewSupport/PreviewPolicy.swift:PreviewPlugins.table:\"Table Preview\"": "Table Preview's title",
        "PreviewSupport/PreviewPolicy.swift:PreviewPlugins.moreImages": "More Image Formats' descriptor",
        "PreviewSupport/PreviewPolicy.swift:PreviewPlugins.moreImages:\"more-images\"": "More Image Formats' id",
        "PreviewSupport/PreviewPolicy.swift:PreviewPlugins.moreImages:\"More Image Formats\"": "More Image Formats' title",
        "PreviewSupport/PreviewPolicy.swift:PreviewPlugins.promptSearch": "Prompt Search's descriptor",
        "PreviewSupport/PreviewPolicy.swift:PreviewPlugins.promptSearch:\"prompt-search\"": "Prompt Search's id",
        "PreviewSupport/PreviewPolicy.swift:PreviewPlugins.promptSearch:\"Prompt Search\"": "Prompt Search's title",
        "PreviewSupport/PreviewPolicy.swift:PreviewPlugins.websiteLabels": "Website Labels' descriptor",
        "PreviewSupport/PreviewPolicy.swift:PreviewPlugins.websiteLabels:\"service-labels\"": "Website Labels' id",
        "PreviewSupport/PreviewPolicy.swift:PreviewPlugins.websiteLabels:\"Website Labels\"": "Website Labels' title",
        "PreviewSupport/PreviewPolicy.swift:PreviewPlugins.websiteLabels:\"services\"":
            "Website Labels' former id, so saved choices still load",
        "HouseStyle/PaperAppearance.swift:PaperAppearance.plugin": "Paper Appearance's descriptor",
        "HouseStyle/PaperAppearance.swift:PaperAppearance.plugin:\"paper\"": "Paper Appearance's id",
        "HouseStyle/PaperAppearance.swift:PaperAppearance.plugin:\"Paper Appearance\"": "Paper Appearance's title",
        "HouseStyle/PaperAppearance.swift:PaperAppearance.node": "Paper Appearance's app-wide node, in its own file",
        "HouseStyle/PaperAppearance.swift:PaperAppearance.hostNode": "Paper Appearance's node in a host, in its own file",
        "ReaderCore/FileKinds.swift:KindAddition.moreImages": "More Image Formats' kind addition, with its extensions",
        "ReaderCore/FileKinds.swift:KindAddition.shipped": "the kind additions the apps ship, for archives written before",
        "AssetGrouping/AssetCompanionNames.swift:AssetCompanionNames.allMedia":
            "every extension that may own companions, the shipped additions' included, for archives written before",
        // Words that are also an id, used for something else.
        "HouseStyle/HousePalette.swift:HousePalette.paper:\"paper\"": "the paper colour's name",
    ]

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

extension PluginNameScan.Names {
    /// The pattern of code that names a plugin: a descriptor built, or a constant holding one referred to.
    func codePattern() throws -> NSRegularExpression {
        let constants = constants.sorted().map { #"(?<![\w.])"# + NSRegularExpression.escapedPattern(for: $0) + #"\b"# }
        let members = members.sorted().map { member -> String in
            let parts = member.split(separator: ".").map { NSRegularExpression.escapedPattern(for: String($0)) }
            return #"\b"# + parts.joined(separator: #"\s*\.\s*"#) + #"\b"#
        }
        return try NSRegularExpression(pattern: ([#"\bPluginDescriptor\s*\("#] + constants + members).joined(separator: "|"))
    }

    /// The places in an outline's code that name a plugin: what `codePattern` finds, and inside a type that holds a plugin
    /// constant, that constant named bare or through `Self` (`recovery` or `Self.recovery` inside `RelayPlugins`), not
    /// an argument label of the same word.
    func matches(in outline: SwiftOutline) throws -> [NSRange] {
        let pattern = try codePattern()
        var found = pattern.matches(in: outline.code, range: NSRange(location: 0, length: (outline.code as NSString).length))
            .map(\.range)
        let code = outline.code as NSString
        let byHolder = Dictionary(grouping: members.map { member -> (String, String) in
            let parts = member.split(separator: ".")
            return (String(parts[parts.count - 2]), String(parts[parts.count - 1]))
        }, by: \.0)
        for (holder, pairs) in byHolder {
            let types = outline.declarations.filter { $0.kind == .type && $0.name == holder }
            guard !types.isEmpty else { continue }
            let names = pairs.map { NSRegularExpression.escapedPattern(for: $0.1) }.joined(separator: "|")
            let bare = try NSRegularExpression(pattern: #"(?<![\w.])(?:Self\s*\.\s*)?(?:"# + names + #")\b(?!\s*:(?!:))"#)
            for type in types {
                let range = NSRange(location: type.start, length: type.end - type.start)
                for match in bare.matches(in: outline.code, range: range) {
                    // Not the declaration of the constant itself, which `let`/`var` names.
                    let before = code.substring(with: NSRange(location: max(type.start, match.range.location - 5),
                                                              length: min(5, match.range.location - type.start)))
                    if ["let ", "var ", "func "].contains(where: before.hasSuffix) { continue }
                    // Not a parameter of the same name, inside the function that takes it.
                    let name = code.substring(with: match.range).components(separatedBy: ".").last!
                        .trimmingCharacters(in: .whitespaces)
                    if outline.enclosing(match.range.location).contains(where: { declaration in
                        declaration.kind == .member && Self.takes(name, code, declaration)
                    }) { continue }
                    found.append(match.range)
                }
            }
        }
        return Set(found.map { [$0.location, $0.length] }).map { NSRange(location: $0[0], length: $0[1]) }
            .sorted { $0.location < $1.location }
    }

    /// Whether what a reference names is read further (`plugin.id`, `catalog.extensions(of: "image")`,
    /// `addition.extensions`): a value derived from the plugin, not the plugin. A collection transformed by a closure
    /// (`extensions.map { … }`) still holds what it held.
    static func isDerived(_ code: NSString, after match: NSRange) -> Bool {
        let end = match.location + match.length
        let rest = code.substring(with: NSRange(location: end, length: min(120, code.length - end)))
        guard let read = rest.range(of: #"^\s*\??\s*\.\s*\w+"#, options: .regularExpression) else { return false }
        return rest[read.upperBound...].range(of: #"^\s*\{"#, options: .regularExpression) == nil
    }

    /// Whether a function or initialiser takes a parameter named `name`, as its signature before its body reads.
    static func takes(_ name: String, _ code: NSString, _ declaration: SwiftOutline.Declaration) -> Bool {
        let text = code.substring(with: NSRange(location: declaration.start, length: declaration.end - declaration.start))
        let signature = text.prefix { $0 != "{" }
        return signature.range(of: #"[(,]\s*(?:\w+\s+)?"# + NSRegularExpression.escapedPattern(for: name) + #"\s*:"#,
                               options: .regularExpression) != nil
    }

    /// Whether a value is a function's answer (`= script(kinds: catalog)`), derived from what it is given, rather than
    /// a value built from it (`= KindCatalog(extensions: extensions)`, `= [recovery, services]`).
    static func isFunctionAnswer(_ code: NSString, _ declaration: SwiftOutline.Declaration) -> Bool {
        let text = code.substring(with: NSRange(location: declaration.start, length: declaration.end - declaration.start))
        return text.range(of: #"^[^=\n{]*=\s*(?:try\s+)?[a-z]\w*\s*\("#, options: .regularExpression) != nil
    }

    /// Whether the code just before `offset` reads `id:`.
    static func isIDArgument(_ code: NSString, before offset: Int) -> Bool {
        let start = max(0, offset - 12)
        let before = code.substring(with: NSRange(location: start, length: offset - start))
        return before.range(of: #"\bid:\s*$"#, options: .regularExpression) != nil
    }

    /// Finds, until nothing more is found, each constant whose value holds a plugin: its declaration's extent builds a
    /// descriptor, names a constant already found, or gives a plugin's id as a value's own id.
    mutating func findConstants(in outlines: [SwiftOutline]) throws {
        var changed = true
        while changed {
            changed = false
            for outline in outlines {
                let code = outline.code as NSString
                let matches = try matches(in: outline)
                for declaration in outline.declarations where declaration.kind == .value {
                    // A local value inside a function is not a constant anything else can refer to.
                    guard !declaration.parents.contains(where: { parent in
                        !declaration.holders.contains(parent)
                    }) else { continue }
                    let range = NSRange(location: declaration.start, length: declaration.end - declaration.start)
                    // A value given a plugin's id as its own (`id: plugin.id`) is that plugin's value; any other
                    // read further of a plugin is derived from it.
                    let named = matches.contains {
                        range.contains($0.location)
                            && (!Self.isDerived(code, after: $0) || Self.isIDArgument(code, before: $0.location))
                    }
                    // A plugin's id given as a value's own id (`id: "more-images"`): that plugin's value.
                    let literal = outline.literals.contains { literal in
                        range.contains(literal.offset) && ids.contains(literal.text)
                            && Self.isIDArgument(code, before: literal.offset)
                    }
                    guard named || literal, !Self.isFunctionAnswer(code, declaration) else { continue }
                    if let holder = declaration.holders.last, declaration.isStatic {
                        changed = members.insert(holder + "." + declaration.name).inserted || changed
                    } else if declaration.holders.isEmpty {
                        changed = constants.insert(declaration.name).inserted || changed
                    }
                }
            }
        }
    }
}
