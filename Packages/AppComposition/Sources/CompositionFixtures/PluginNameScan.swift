import Composition
import Foundation
import ReaderCore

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
        /// Whether it is a site that knows a particular kind (`KindSiteScan`): allowed by its exact key only.
        public let isKind: Bool
        public init(place: String, line: Int, text: String, isKind: Bool = false) {
            self.place = place; self.line = line; self.text = text; self.isKind = isKind
        }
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
        /// Each word another type declares, as a case or a member, with where (`Route.localhost`, `case localhost`).
        var otherDeclarations: [String: Set<String>] = [:]
        /// What code that knows a particular kind is spelled with: empty for a scan given no reader parts.
        public var kinds = PluginNameScan.KindVocabulary()
        /// Words another type declares too, as a case or a member that holds no plugin (`Route.localhost`): a
        /// leading-dot reference to one may be that type's, so the leading-dot spelling of a plugin by such a word is
        /// not looked for.
        public var ambiguous: Set<String> {
            Set(otherDeclarations.filter { !$0.value.isSubset(of: members) }.keys)
        }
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

    /// The names of every plugin in `plugins`, an app's real list, built in or switchable: its id and former ids, its
    /// title, the ids of the kinds, kind additions and Settings > Previews rows its reader parts bring, and the ids of the
    /// nodes it builds at `sites`, which must give every site a plugin of the list uses; and the constants in the Swift
    /// files of `roots` that hold one.
    @MainActor
    public static func names(of plugins: [Plugin], sites: [PluginSiteEnvironment], in roots: [URL]) throws -> Names {
        try names(of: plugins, words: words(of: plugins, at: sites), in: roots)
    }

    /// Whether a file is one of the kernel's contracts, whose type names are the words every kind shares: a file of
    /// `Composition` or directly in `ReaderCore`.
    static func isKernelContract(_ file: URL) -> Bool {
        let parts = file.standardizedFileURL.pathComponents
        guard parts.count >= 3, parts[parts.count - 3] == "Sources" else { return false }
        return ["Composition", "ReaderCore"].contains(parts[parts.count - 2])
    }

    /// The same for `sources`, Swift text: for a sample.
    @MainActor
    public static func names(of plugins: [Plugin], sites: [PluginSiteEnvironment], sources: [String],
                             kernel: [String] = []) throws -> Names {
        try names(of: plugins, words: words(of: plugins, at: sites), sources: sources, kernel: kernel)
    }

    /// The words of every plugin in `plugins` that need its nodes built: its id, the ids of the nodes it builds at
    /// `sites`, which must give every site a plugin of the list uses, and the ids its reader parts bring. Only this
    /// half runs on the main actor; the sources are read by `names(of:words:in:)`, anywhere.
    @MainActor
    public static func words(of plugins: [Plugin], at sites: [PluginSiteEnvironment]) throws -> Set<String> {
        var unbuilt: [String] = []
        var words: Set<String> = []
        for plugin in plugins {
            words.insert(plugin.id)
            let nodes = plugin.nodeIDs(at: sites)
            words.formUnion(nodes.ids)
            unbuilt += nodes.unbuilt.map { "\(plugin.id) at \($0)" }
            for part in plugin.parts(ReaderExtension.self) {
                words.formUnion(part.kinds.map(\.id.rawValue))
                words.formUnion(part.additions.map(\.id))
                words.formUnion(part.settings.map(\.id))
            }
        }
        guard unbuilt.isEmpty else {
            throw ScanError("The scan was not given every site its plugins use: " + unbuilt.joined(separator: ", "))
        }
        return words
    }

    /// The names of `plugins` with the `words` their nodes gave, and the constants in the Swift files of `roots` that
    /// hold one.
    public static func names(of plugins: [Plugin], words: Set<String>, in roots: [URL]) throws -> Names {
        let sources = try roots.flatMap(swiftFiles).map { try String(contentsOf: $0, encoding: .utf8) }
        let kernel = try roots.flatMap(swiftFiles).filter(isKernelContract).map { try String(contentsOf: $0, encoding: .utf8) }
        return try names(of: plugins, words: words, sources: sources, kernel: kernel)
    }

    static func names(of plugins: [Plugin], words: Set<String>, sources: [String], kernel: [String]) throws -> Names {
        var names = try Self.names(of: plugins.compactMap(\.descriptor), sources: sources)
        names.ids.formUnion(words)
        names.kinds = try kindVocabulary(of: plugins.readerExtensions, sources: sources, kernel: kernel)
        let outlines = sources.map(SwiftOutline.init)
        try names.findConstants(in: outlines)
        return names
    }

    struct ScanError: Error, CustomStringConvertible {
        let description: String
        init(_ description: String) { self.description = description }
    }

    /// The names of `plugins`, switchable ones only, and the constants in the Swift files of `roots` that hold one: for
    /// a sample. An app's scan reads every plugin of its list (`names(of:sites:in:)`).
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
        let outlines = sources.map(SwiftOutline.init)
        names.otherDeclarations = try PluginNameScan.Names.otherTypesWords(in: outlines)
        try names.findConstants(in: outlines)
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
            guard !ownFiles.contains(relative) else { continue }
            let text = try String(contentsOf: file, encoding: .utf8)
            found += file.pathExtension == "swift" ? try Self.hits(swift: text, file: relative, names: names)
                : Self.hits(resource: text, file: relative, names: names)
        }
        return found
    }

    /// The hits in one Swift source.
    public static func hits(swift text: String, file: String, names: Names) throws -> [Hit] {
        let outline = SwiftOutline(text)
        return try hits(in: outline, at: 0, of: outline, file: file, names: names).sorted { $0.line < $1.line }
    }

    /// The hits in `code`, an outline of a file or of code interpolated into one of its strings, starting `base`
    /// units into the file `outline` outlines, by which each hit is placed.
    static func hits(in code: SwiftOutline, at base: Int, of outline: SwiftOutline, file: String, names: Names) throws -> [Hit] {
        var hits: [Hit] = []
        func hit(_ offset: Int, suffix: String = "", isKind: Bool = false) {
            let offset = base + offset
            hits.append(Hit(place: file + ":" + outline.place(offset) + suffix, line: outline.line(offset),
                            text: outline.lineText(offset), isKind: isKind))
        }
        for match in try names.matches(in: code) { hit(match.location) }
        for match in try names.implicitMatches(in: code) { hit(match.range.location, suffix: ":." + match.name) }
        for literal in code.literals where names.ids.contains(literal.text) || names.titles.contains(literal.text) {
            hit(literal.offset, suffix: ":\"" + literal.text + "\"")
        }
        // A kind's site; a string also found as a plugin's word is found once, as the kind's.
        for site in try kindSites(in: code, vocabulary: names.kinds) { hit(site.offset, suffix: ":" + site.key, isKind: true) }
        let kinds = Set(hits.filter(\.isKind).map { "\($0.place)#\($0.line)" })
        hits = hits.filter { $0.isKind || !kinds.contains("\($0.place)#\($0.line)") }
        // Code interpolated into a string is code.
        for interpolation in code.interpolations {
            hits += try Self.hits(in: SwiftOutline(interpolation.text), at: base + interpolation.offset, of: outline,
                                  file: file, names: names)
        }
        return hits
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

    /// The scan's own files, which hold the words it looks for and its lists: not read.
    public static let ownFiles: Set<String> = ["CompositionFixtures/PluginNameScan.swift",
                                               "CompositionFixtures/KindSiteScan.swift",
                                               "CompositionFixtures/SharedKindSites.swift"]

    /// The folders that hold plugins' own files, each by its full path below its sources folder (`Apps/RelayBar/Sources`,
    /// `Apps/RelayBarMobile/Sources` or `Packages/AppComposition/Sources`). A folder named `Plugins` anywhere else is not
    /// one: a new plugin folder is added here, where a review sees it.
    public static let pluginFolders: Set<String> = [
        "ReaderKit/Plugins", "RelayBar/Plugins", "MobileCore/Plugins", "HouseStyle/Plugins", "ReaderCore/Plugins",
    ]

    /// Whether a file, relative to a sources folder, is a plugin's own file: one directly in a known plugin folder
    /// (`pluginFolders`). A plugin's own file names that plugin freely: its descriptor, id, title, declarations,
    /// settings and nodes.
    public static func isPluginFile(_ relative: String) -> Bool {
        let parts = relative.split(separator: "/")
        return parts.count > 1 && pluginFolders.contains(parts.dropLast().joined(separator: "/"))
    }

    /// The code that constructs a plugin, in any spelling: a `Plugin` or `PluginDescriptor` built by its type's name,
    /// through `.init`, `Self` or a type alias, or a plugin derived from another with `adding` or made to fail with
    /// `failing` (a test's means, which production code cannot reach). The labels only the plugin types' initialisers
    /// take (`describedBy:`, `builtIn:`, `isOnByDefault:`) catch a construction whose type is inferred or renamed.
    static func constructionPattern(aliases: Set<String>) throws -> NSRegularExpression {
        let types = (["Plugin", "PluginDescriptor"] + aliases.sorted()).map(NSRegularExpression.escapedPattern(for:))
            .joined(separator: "|")
        return try NSRegularExpression(pattern: #"\b(?:"# + types + #")\s*(?:\.\s*init\s*)?\(|"#
            + #"\b(?:describedBy|builtIn|isOnByDefault)\s*:|\.\s*adding\s*\(\s*(?:declares|settings|parts|nodes)\s*:|"#
            + #"\.\s*(?:failing|replacingNode)\s*\([^()]*\b(?:node|failingWith)\s*:|"#
            + #"\btypealias\s+\w+\s*=\s*(?:\w+\s*\.\s*)?(?:Plugin|PluginDescriptor)\b"#)
    }

    /// Each construction of a plugin in one Swift source, outside comments and strings, keyed as `hits` keys them.
    public static func constructions(swift text: String, file: String) throws -> [Hit] {
        let outline = SwiftOutline(text)
        let alias = try NSRegularExpression(pattern: #"\btypealias\s+(\w+)\s*=\s*(?:\w+\s*\.\s*)?(?:Plugin|PluginDescriptor)\b"#)
        let code = outline.code as NSString
        let aliases = Set(alias.matches(in: outline.code, range: NSRange(location: 0, length: code.length))
            .map { code.substring(with: $0.range(at: 1)) })
        // One construction may match twice (`Plugin(builtIn:` is a type call and a label): one hit per line.
        var seen = Set<String>()
        return try places(of: constructionPattern(aliases: aliases), swift: text, file: file)
            .filter { seen.insert("\($0.place)#\($0.line)").inserted }
    }

    /// Each construction of a plugin in the Swift files of `folder` outside a plugin's own file and outside `exempt`,
    /// files relative to `folder`: none may be found, since a plugin is constructed only in its own file.
    public static func constructionsOutsidePluginFiles(in folder: URL, exempt: Set<String> = []) throws -> [Hit] {
        let root = folder.resolvingSymlinksInPath().path
        return try swiftFiles(in: folder).flatMap { file -> [Hit] in
            let relative = String(file.resolvingSymlinksInPath().path.dropFirst(root.count + 1))
            guard !isPluginFile(relative), !exempt.contains(relative) else { return [] }
            return try constructions(swift: String(contentsOf: file, encoding: .utf8), file: relative)
        }
    }

    /// The shared files that define the plugin types themselves, whose initialisers the construction scan would read,
    /// and the fixtures' means of making a plugin's node fail.
    public static let pluginTypeFiles: Set<String> = ["Composition/Plugin.swift", "Composition/Plugins.swift",
                                                      "CompositionFixtures/FailingPlugins.swift"]

    /// Where the shared sources name a shared plugin on purpose, each declaration with its reason. Each app's scan
    /// reads the shared sources too, with its own plugins' names, and adds the words its own ids share there.
    public static let sharedAllowed: [String: String] = [
        // A shared plugin's own declarations are in its own file, under a `Plugins` folder, which the scan passes.
        "ReaderCore/FileKinds.swift:KindAddition.shipped": "the kind additions the apps ship, for archives written before",
        "AssetGrouping/AssetCompanionNames.swift:AssetCompanionNames.allMedia":
            "every extension that may own companions, the shipped additions' included, for archives written before",
        // Words that are also an id, used for something else.
        "HouseStyle/HousePalette.swift:HousePalette.paper:\"paper\"": "the paper colour's name",
    ]

    /// The hits not allowed, as lines to report: a hit in a plugin's own file is allowed, and a leading-dot hit
    /// (`decl:.word`) is allowed by its word there or by its whole declaration.
    public static func unexplained(_ hits: [Hit], allowed: [String: String]) -> [String] {
        hits.filter { hit in
            !keys(of: hit).contains { allowed[$0] != nil } && !isPluginFile(String(hit.place.prefix { $0 != ":" }))
        }.map(\.description)
    }

    /// The allowances no hit uses: each must still be needed.
    public static func unused(_ allowed: [String: String], hits: [Hit]) -> [String] {
        let used = Set(hits.flatMap(keys))
        return allowed.keys.filter { !used.contains($0) }.sorted()
    }

    /// The keys that may allow a hit: its place, and for a leading-dot hit its declaration too.
    static func keys(of hit: Hit) -> [String] {
        guard !hit.isKind else { return [hit.place] }
        guard let dot = hit.place.range(of: ":.", options: .backwards) else { return [hit.place] }
        return [hit.place, String(hit.place[..<dot.lowerBound])]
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

    /// The pattern of a plugin value written with a leading dot where its type is inferred (`[.comments]`,
    /// `place(.comments)`): a member of `Plugin` or `PluginDescriptor` named without its type. Nil when there is none.
    /// The same word may be another type's member (`ViewerCapabilities.comments`), so such a hit is keyed with its word
    /// (`File.swift:decl:.comments`), and an allowance for it covers that word there only.
    func implicitPattern() throws -> NSRegularExpression? {
        let names = members.filter { $0.hasPrefix("Plugin.") || $0.hasPrefix("PluginDescriptor.") }
            .map { String($0.split(separator: ".").last!) }.filter { !ambiguous.contains($0) }
            .map(NSRegularExpression.escapedPattern(for:)).sorted()
        guard !names.isEmpty else { return nil }
        return try NSRegularExpression(pattern: #"(?<![\w)\]?!>"])\.\s*("# + names.joined(separator: "|") + #")\b(?!\s*:(?!:))"#)
    }

    /// Each leading-dot plugin value in an outline's code, with the word it names.
    func implicitMatches(in outline: SwiftOutline) throws -> [(range: NSRange, name: String)] {
        guard let pattern = try implicitPattern() else { return [] }
        let code = outline.code as NSString
        return pattern.matches(in: outline.code, range: NSRange(location: 0, length: code.length))
            .map { ($0.range, code.substring(with: $0.range(at: 1))) }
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
        // A plugin derived from another with more parts (`shared.adding(nodes: …)`) is still that plugin.
        if rest[read].hasSuffix("adding") { return false }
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

    /// The words types other than `Plugin` and `PluginDescriptor` declare as an enum case or a member, each with where.
    static func otherTypesWords(in outlines: [SwiftOutline]) throws -> [String: Set<String>] {
        let cases = try NSRegularExpression(pattern: #"\bcase\s+([A-Za-z_]\w*(?:\s*\([^)]*\))?(?:\s*=\s*[^,\n]+)?(?:\s*,\s*[A-Za-z_]\w*(?:\s*\([^)]*\))?(?:\s*=\s*[^,\n]+)?)*)"#)
        let word = try NSRegularExpression(pattern: #"(?:^|,)\s*([A-Za-z_]\w*)"#)
        var words: [String: Set<String>] = [:]
        for outline in outlines {
            let code = outline.code as NSString
            for declaration in outline.declarations where declaration.kind != .type {
                guard let holder = declaration.holders.last, !["Plugin", "PluginDescriptor"].contains(holder) else { continue }
                words[declaration.name, default: []].insert(holder + "." + declaration.name)
            }
            for match in cases.matches(in: outline.code, range: NSRange(location: 0, length: code.length)) {
                // Not a `switch` arm (`case .a, .b:`), whose words start with a dot or a value.
                let list = code.substring(with: match.range(at: 1))
                let text = list as NSString
                for name in word.matches(in: list, range: NSRange(location: 0, length: text.length)) {
                    let name = text.substring(with: name.range(at: 1))
                    words[name, default: []].insert("case " + name)
                }
            }
        }
        return words
    }

    /// Whether a value's written type is a plugin or a list of plugins (`let x: [Plugin] = …`).
    static func isTypedAsPlugins(_ code: NSString, _ declaration: SwiftOutline.Declaration) -> Bool {
        let text = code.substring(with: NSRange(location: declaration.start, length: declaration.end - declaration.start))
        return text.range(of: #"^[^=\n{]*:\s*\[?\s*(?:Plugin|PluginDescriptor)\s*\]?\s*="#, options: .regularExpression) != nil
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
                    // A value whose type is written as plugins (`static let plugins: [Plugin] = [.comments]`)
                    // holds plugins, however they are spelled.
                    let inferred = Self.isTypedAsPlugins(code, declaration)
                    // A plugin's id given as a value's own id (`id: "more-images"`): that plugin's value.
                    let literal = outline.literals.contains { literal in
                        range.contains(literal.offset) && ids.contains(literal.text)
                            && Self.isIDArgument(code, before: literal.offset)
                    }
                    guard named || literal || inferred, !Self.isFunctionAnswer(code, declaration) else { continue }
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
