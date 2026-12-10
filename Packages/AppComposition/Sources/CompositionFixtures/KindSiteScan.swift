import Foundation
import ReaderCore

/// Finds production code that knows a particular kind of file outside that kind's plugin files: a closed list of kinds
/// and every use of one of its cases, a member or type named for one kind, a question answered by kind, and a kind's
/// id or extension written as text. Everything it looks for is derived from an app's plugin list: the ids of the kinds,
/// viewers and kind additions its reader parts declare, and their extensions. Nothing here names a kind.
///
/// What counts:
/// - **A closed list of kinds**: an enum in the sources with a case named for a kind word, its plural or an
///   extension, where that word is not one of the kernel's own words for every kind (`generic`). Its declaration is a site (`File.swift:Enum:enum`), and so is every use of any of its cases: written with
///   its type or an alias of it (`Enum.case`, `Enum.allCases`, `Enum(rawValue:`), or with a leading dot where the type
///   is inferred (`case .pdf`, `== .pdf`, `[.pdf, .png]`, `return .pdf`), keyed `:.pdf`.
/// - **A member named for one kind**: a type, function, property or case declared in the sources whose name has a kind
///   word that is not generic as one of its words (`showsPDF`, `PDFReader`, `isVideo`, `HTMLPreview`, `moreImages`),
///   and every use of that name. `notKindNames` lists names whose kind word means something else, each with its
///   reason; an entry no longer declared fails.
/// - **A question answered by kind**: a property or function answering `Bool` whose own body holds one of the sites
///   above (`findsText`, `hasNoPreview`, `isMedia`), and every use of it.
/// - **A kind's word or extension as text**: a string that is a kind, viewer or addition id or an extension of one.
public extension PluginNameScan {
    /// What code that knows a particular kind is spelled with, derived from an app's plugin list and the sources.
    struct KindVocabulary: Sendable {
        /// Each kind's, viewer's and kind addition's id.
        public var words: Set<String> = []
        /// Each extension a kind or a kind addition claims.
        public var extensions: Set<String> = []
        /// Kind words the kernel's own contracts use for every kind (`FileKindDefinition`, `PageTool`,
        /// `SearchTextSource`): a name with one of these words is not named for a kind.
        public var generic: Set<String> = []
        /// Each closed list of kinds, by its name, with its cases.
        public var closedLists: [String: Set<String>] = [:]
        /// Type aliases of a closed list, each with the list it stands for.
        public var aliases: [String: String] = [:]
        /// Each declared name with a kind word among its words, `notKindNames` left out.
        public var members: Set<String> = []
        /// Each question answered by kind: a `Bool` property or function whose own body holds a site.
        public var questions: Set<String> = []

        public init() {}

        /// The words, by their parts (`more-images` is `more`, `images`), a name is said to be named for.
        var memberWords: [[String]] {
            words.subtracting(generic).flatMap { word -> [[String]] in
                let parts = word.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map { $0.lowercased() }
                guard !parts.isEmpty else { return [] }
                return [parts, parts.dropLast() + [parts.last! + "s"]]
            }
        }

        /// Whether `name` has a kind word among its words.
        func isNamedForAKind(_ name: String) -> Bool {
            let parts = PluginNameScan.words(of: name)
            return memberWords.contains { word in
                parts.count >= word.count && (0...(parts.count - word.count)).contains { Array(parts[$0..<($0 + word.count)]) == word }
            }
        }

        /// The leading-dot words looked for: each case of a closed list named for a kind word or an extension, or its
        /// plural.
        var dottedCases: Set<String> {
            let named = words.union(extensions).union(words.map { $0 + "s" })
            return Set(closedLists.values.flatMap { $0 }.filter { named.contains($0.lowercased()) })
        }
    }

    /// Names whose kind word means something else, each with its reason. Kept here, in one place, so a reviewer sees
    /// every exception; an entry no longer declared in the sources an app scans fails that app's check of it.
    static let notKindNames: [String: String] = [
        "isEmpty": "the standard library's question; `DetailsSections.isEmpty` asks it of a section's blocks",
        // A picture of any file, not the image kind.
        "systemImage": "an SF Symbol's name", "CachedCGImage": "a decoded picture of any file's thumbnail",
        "cacheImage": "keeps a decoded thumbnail of any file", "makeImage": "draws a picture of any file",
        "placeholderImage": "the picture shown while any file's thumbnail loads",
        "galleryImage": "the screen gallery's picture of any reader", "smallImage": "a folder tile's picture of any file",
        "serviceImage": "the screen gallery's picture of a website",
        // The details of every file, named for pictures: the shared details engine (task item 7). What in it differs
        // by kind is found by its cases and questions.
        "ImageMetadata": "the details of every file", "ImageMetadataReader": "reads the details of every file",
        "ImageDetails": "the details of every file", "ImageFileFacts": "the file facts every details rail shows",
        "ImageFileDetails": "the file facts every details rail shows",
        "ImageRepository": "the thumbnail store every kind's tile reads, named for pictures",
        // The Markdown and page engines' own names: shared engines every page kind is drawn with (task item 7). Where
        // a page kind is chosen is found by `DocumentPageBuilder.Kind` and the questions that read it.
        "MarkdownRenderer": "the Markdown engine", "MarkdownRenderOptions": "the Markdown engine's options",
        "MarkdownLineContext": "the Markdown engine's line places", "markdownLineContext": "the Markdown engine's line places",
        "MarkdownPage": "the Markdown engine's output", "ObsidianMarkdownCompatibility": "the Markdown engine's dialect",
        "ImageHandling": "the Markdown engine's handling of a picture in a page",
        "escapeMarkdownText": "the Markdown engine's escaping", "escapeHTMLText": "the page engine's escaping",
        "escapingRawHTML": "the Markdown engine's escaping", "isPlausibleRawHTMLStart": "the Markdown engine's parser",
        "maximumImageLabelLength": "the Markdown engine's limit on a picture's label in a page",
        "markdownImagePlaceholder": "the Markdown engine's picture in a page",
        "markdownImageDisplayLabel": "the Markdown engine's picture in a page",
        "mathImageMarkdown": "the Markdown engine's formula picture", "referenceMarkdownImage": "the Markdown engine's picture reference",
        "imageMarkdown": "the Markdown engine's picture syntax", "standardMarkdownLink": "the Markdown engine's link syntax",
        "DocumentHTML": "builds the web page every page kind is drawn in", "pageHTML": "the web page every page kind is drawn in",
        "htmlSnapshot": "the held picture of any page", "htmlOptions": "the page engine's options",
        // Words that name a kind and, as a whole name, something every kind has.
        "html": "a page's markup, which every page kind is drawn as", "image": "a picture of any file or of a page's part",
        "images": "whether a page shows its pictures", "table": "the runtime's table of nodes, or a table in a page",
        "json": "a JSON value or file of the app's own, such as a comments file",
        "CommentsJSON": "the comments file's JSON", "JSONStyles": "the code highlighter's colours for JSON in any page",
        "jsonStyles": "the code highlighter's colours for JSON in any page",
        "colourJSON": "the code highlighter's colours for JSON in any page",
        // Fixtures that name a port or a check by what they serve.
        "notebookPort": "the demo host's port that serves a notebook to the web view check",
        "checkPreviewRTC": "the web view check of a page's network",
    ]

    /// The words of an identifier, lowercased: `showsPDF` is `shows`, `pdf`; `PDFReader` is `pdf`, `reader`.
    static func words(of name: String) -> [String] {
        let pattern = try! NSRegularExpression(pattern: #"[A-Z]+(?=[A-Z][a-z])|[A-Z]+[0-9]*(?![a-z])|[A-Z]?[a-z]+[0-9]*|[0-9]+"#)
        let text = name as NSString
        return pattern.matches(in: name, range: NSRange(location: 0, length: text.length))
            .map { text.substring(with: $0.range).lowercased() }
    }

    /// The kind vocabulary of `kinds`, the reader parts of an app's plugins, over `sources` (Swift texts) and the
    /// kernel's contracts `kernel` (Swift texts of the shared contract files).
    static func kindVocabulary(of parts: [ReaderExtension], sources: [String], kernel: [String]) throws -> KindVocabulary {
        var vocabulary = KindVocabulary()
        for part in parts {
            for kind in part.kinds {
                vocabulary.words.insert(kind.id.rawValue.lowercased())
                vocabulary.words.insert(kind.viewer.rawValue.lowercased())
                vocabulary.extensions.formUnion(kind.extensions.map { $0.lowercased() })
            }
            for addition in part.additions {
                vocabulary.words.insert(addition.id.lowercased())
                vocabulary.extensions.formUnion(addition.extensions.map { $0.lowercased() })
            }
        }
        guard !vocabulary.words.isEmpty else { return vocabulary }
        let typeKeyword = try NSRegularExpression(pattern: #"\b(?:struct|enum|class|protocol|actor|typealias)\s+(\w+)"#)
        for text in kernel {
            let outline = SwiftOutline(text)
            let code = outline.code as NSString
            for match in typeKeyword.matches(in: outline.code, range: NSRange(location: 0, length: code.length)) {
                let parts = Set(words(of: code.substring(with: match.range(at: 1))))
                vocabulary.generic.formUnion(vocabulary.words.filter { parts.contains($0) })
            }
        }
        let outlines = sources.map(SwiftOutline.init)
        vocabulary.closedLists = try closedLists(in: outlines, vocabulary: vocabulary)
        let alias = try NSRegularExpression(pattern: #"\btypealias\s+(\w+)\s*=\s*(?:\w+\s*\.\s*)?(\w+)\b"#)
        for outline in outlines {
            let code = outline.code as NSString
            for match in alias.matches(in: outline.code, range: NSRange(location: 0, length: code.length)) {
                let target = code.substring(with: match.range(at: 2))
                if vocabulary.closedLists[target] != nil { vocabulary.aliases[code.substring(with: match.range(at: 1))] = target }
            }
        }
        for outline in outlines {
            for declaration in outline.declarations where declaration.parents == declaration.holders {
                if notKindNames[declaration.name] != nil { continue }
                if vocabulary.isNamedForAKind(declaration.name) { vocabulary.members.insert(declaration.name) }
            }
        }
        // How many times each name is declared: a question is one declaration, so its name read anywhere is it.
        var declared: [String: Int] = [:]
        for outline in outlines {
            for declaration in outline.declarations where declaration.parents == declaration.holders {
                declared[declaration.name, default: 0] += 1
            }
        }
        var asked: [String: Int] = [:]
        for outline in outlines {
            let code = outline.code as NSString
            // A word the kernel uses for every kind (`.text`, `.file`, `.page`) is too common a case name to make a
            // question by itself.
            let sites = try kindSites(in: outline, vocabulary: vocabulary)
                .filter { !vocabulary.generic.contains($0.key.hasPrefix(".") ? String($0.key.dropFirst()) : "") }.map(\.offset)
            for declaration in outline.declarations where declaration.parents == declaration.holders
                && declaration.kind != .type && isQuestion(code, declaration) {
                let range = declaration.start..<declaration.end
                // A site in its body other than its own name.
                let nameEnd = declaration.start + (code.substring(with: NSRange(location: declaration.start,
                    length: declaration.end - declaration.start)) as NSString).range(of: declaration.name).upperBound
                if sites.contains(where: { range.contains($0) && $0 >= nameEnd }) { asked[declaration.name, default: 0] += 1 }
            }
        }
        // A name declared once, or a name of two words or more of which one declaration only is a question (`isMedia`,
        // which the catalog's facts also hold); a one-word name declared again elsewhere (`mark`) is too common.
        for (name, count) in asked where count == 1
            && (declared[name] == 1 || PluginNameScan.words(of: name).count >= 2) {
            vocabulary.questions.insert(name)
        }
        vocabulary.questions.subtract(vocabulary.members)
        vocabulary.questions.subtract(notKindNames.keys)
        return vocabulary
    }

    /// Whether a declaration answers `Bool`: `var x: Bool {`, `func x(…) -> Bool`.
    static func isQuestion(_ code: NSString, _ declaration: SwiftOutline.Declaration) -> Bool {
        let text = code.substring(with: NSRange(location: declaration.start, length: declaration.end - declaration.start))
        let signature = String(text.prefix { $0 != "{" && $0 != "=" })
        return signature.range(of: #"^var\s+\w+\s*:\s*Bool\s*$"#, options: .regularExpression) != nil
            || signature.range(of: #"^func\s+\w+\s*(?:<[^>]*>)?\s*\([\s\S]*\)\s*(?:async\s*)?(?:throws\s*)?->\s*Bool\s*$"#,
                               options: [.regularExpression]) != nil
    }

    /// The enums of the sources that are closed lists of kinds, each with its cases.
    static func closedLists(in outlines: [SwiftOutline], vocabulary: KindVocabulary) throws -> [String: Set<String>] {
        let enumKeyword = try NSRegularExpression(pattern: #"\benum\s+(\w+)"#)
        let caseList = try NSRegularExpression(pattern: #"\bcase\s+([A-Za-z_`][\w`]*(?:\s*\([^)]*\))?(?:\s*=\s*[^,\n]+)?(?:\s*,\s*[A-Za-z_`][\w`]*(?:\s*\([^)]*\))?(?:\s*=\s*[^,\n]+)?)*)"#)
        let caseName = try NSRegularExpression(pattern: #"(?:^|,)\s*`?([A-Za-z_]\w*)"#)
        let distinctive = vocabulary.words.subtracting(vocabulary.generic)
        let strong = distinctive.union(distinctive.map { $0 + "s" }).union(vocabulary.extensions.subtracting(vocabulary.generic))
        var lists: [String: Set<String>] = [:]
        for outline in outlines {
            let code = outline.code as NSString
            for match in enumKeyword.matches(in: outline.code, range: NSRange(location: 0, length: code.length)) {
                guard let declaration = outline.declarations.first(where: { $0.kind == .type && $0.start == match.range.location })
                else { continue }
                let name = (declaration.holders + [declaration.name]).joined(separator: ".")
                guard notKindNames[name] == nil else { continue }
                var cases = Set<String>()
                let body = NSRange(location: declaration.start, length: declaration.end - declaration.start)
                for list in caseList.matches(in: outline.code, range: body) {
                    // Only a case of this enum, not one of a type or a function inside it.
                    let inner = outline.enclosing(list.range.location).filter { $0.kind != .member || $0.start != list.range.location }
                    guard inner.last?.start == declaration.start else { continue }
                    let text = code.substring(with: list.range(at: 1))
                    let stripped = text.replacingOccurrences(of: #"\([^)]*\)|=\s*[^,]+"#, with: "", options: .regularExpression)
                    for word in caseName.matches(in: stripped, range: NSRange(location: 0, length: (stripped as NSString).length)) {
                        let word = (stripped as NSString).substring(with: word.range(at: 1))
                        if !["let", "var", "is"].contains(word) { cases.insert(word) }
                    }
                }
                let lowered = Set(cases.map { $0.lowercased() })
                if !lowered.isDisjoint(with: strong) {
                    lists[name, default: []].formUnion(cases)
                }
            }
        }
        return lists
    }

    /// Each site in an outline's code with its key's suffix: `enum`, `Enum.case`, `.case`, a member's name.
    static func kindSites(in outline: SwiftOutline, vocabulary: KindVocabulary, questions: Bool) throws -> [(offset: Int, key: String)] {
        guard !vocabulary.words.isEmpty else { return [] }
        let code = outline.code as NSString
        let whole = NSRange(location: 0, length: code.length)
        var found: [(Int, String)] = []
        var taken = Set<Int>()
        // A closed list's own declaration.
        let enumKeyword = try NSRegularExpression(pattern: #"\benum\s+(\w+)"#)
        for match in enumKeyword.matches(in: outline.code, range: whole) {
            guard let declaration = outline.declarations.first(where: { $0.kind == .type && $0.start == match.range.location }),
                  vocabulary.closedLists[(declaration.holders + [declaration.name]).joined(separator: ".")] != nil
            else { continue }
            found.append((match.range.location, "enum"))
        }
        // A case written with its type, by its own name, its qualified name or an alias, and the list read whole. A
        // name two lists share (`Kind`) stands for the cases of both.
        var written: [String: Set<String>] = [:]
        for (list, cases) in vocabulary.closedLists {
            written[list, default: []].formUnion(cases)
            written[String(list.split(separator: ".").last!), default: []].formUnion(cases)
        }
        for (alias, list) in vocabulary.aliases { written[alias, default: []].formUnion(vocabulary.closedLists[list] ?? []) }
        for (name, cases) in written {
            let escaped = name.split(separator: ".").map { NSRegularExpression.escapedPattern(for: String($0)) }
                .joined(separator: #"\s*\.\s*"#)
            let explicit = try NSRegularExpression(pattern: #"(?<![\w.])"# + escaped + #"\s*(?:\.\s*`?(\w+)`?|\(\s*rawValue\s*:)"#)
            for match in explicit.matches(in: outline.code, range: whole) where !taken.contains(match.range.location) {
                let member = match.range(at: 1).location == NSNotFound ? "rawValue" : code.substring(with: match.range(at: 1))
                guard member == "rawValue" || cases.contains(member) || ["allCases", "init"].contains(member)
                else { continue }
                found.append((match.range.location, name + "." + member))
                taken.insert(match.range.location)
                if match.range(at: 1).location != NSNotFound { taken.insert(match.range(at: 1).location) }
            }
        }
        // A case with a leading dot where its type is inferred.
        let dotted = vocabulary.dottedCases.sorted().map(NSRegularExpression.escapedPattern(for:))
        if !dotted.isEmpty {
            let pattern = try NSRegularExpression(pattern: #"(?<![\w)\]?!>"])\.\s*`?("# + dotted.joined(separator: "|") + #")`?\b"#)
            for match in pattern.matches(in: outline.code, range: whole) {
                found.append((match.range.location, "." + code.substring(with: match.range(at: 1))))
                taken.insert(match.range(at: 1).location)
            }
        }
        // A member named for a kind, or a question answered by kind, wherever its name is written.
        let names = vocabulary.members.union(questions ? vocabulary.questions : [])
        if !names.isEmpty {
            let identifier = try NSRegularExpression(pattern: #"`?\b([A-Za-z_]\w*)\b`?"#)
            // A closed list's own cases are its `enum` site, not each a member.
            let caseLines = outline.declarations.filter { declaration in
                declaration.kind == .member && vocabulary.closedLists[declaration.holders.joined(separator: ".")] != nil
                    && code.substring(with: NSRange(location: declaration.start, length: 4)) == "case"
            }.map { $0.start..<$0.end }
            for match in identifier.matches(in: outline.code, range: whole) {
                let name = code.substring(with: match.range(at: 1))
                guard names.contains(name), !taken.contains(match.range(at: 1).location),
                      !caseLines.contains(where: { $0.contains(match.range(at: 1).location) }) else { continue }
                found.append((match.range(at: 1).location, name))
            }
        }
        return found.sorted { $0.0 < $1.0 }.map { (offset: $0.0, key: $0.1) }
    }

    /// Each kind site in an outline's code with its key's suffix, a string's included: `"md"` for a kind word or an
    /// extension written as text.
    static func kindSites(in outline: SwiftOutline, vocabulary: KindVocabulary) throws -> [(offset: Int, key: String)] {
        guard !vocabulary.words.isEmpty else { return [] }
        var sites = try kindSites(in: outline, vocabulary: vocabulary, questions: true)
        for literal in outline.literals
        where vocabulary.words.contains(literal.text.lowercased()) || vocabulary.extensions.contains(literal.text) {
            sites.append((offset: literal.offset, key: "\"" + literal.text + "\""))
        }
        return sites
    }
}

public extension PluginNameScan {
    /// Writes `hits` as JSON lines to the file `KIND_SITES_DUMP` names, appending, when that variable is set: how a
    /// builder of a later stage reads the sites the scan finds, grouped as the record prints them.
    static func dumpIfAsked(_ hits: [Hit], scope: String) {
        guard let path = ProcessInfo.processInfo.environment["KIND_SITES_DUMP"], !path.isEmpty else { return }
        let lines = hits.map { hit -> String in
            let object: [String: Any] = ["scope": scope, "place": hit.place, "line": hit.line, "text": hit.text, "kind": hit.isKind]
            return String(data: try! JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]), encoding: .utf8)!
        }
        let data = Data((lines.joined(separator: "\n") + "\n").utf8)
        if let handle = FileHandle(forWritingAtPath: path) {
            handle.seekToEndOfFile(); handle.write(data); try? handle.close()
        } else {
            FileManager.default.createFile(atPath: path, contents: data)
        }
    }
}

public extension PluginNameScan {
    /// What a site that knows a particular kind does, so a builder sees which extension point a group of sites needs.
    enum SiteRole: String, Sendable, CaseIterable {
        case declaresAClosedList = "declares a closed list of kinds"
        case choosesAViewer = "chooses a viewer"
        case holdsPerKindState = "holds per-kind state"
        case drawsViewerChrome = "draws a viewer's controls or takes its keys"
        case isAViewersOwnCode = "is a viewer's own code outside its plugin"
        case drawsATile = "draws a tile"
        case answersADetail = "answers a detail"
        case decidesAnAction = "decides an action"
        case filtersASearch = "filters a search"
        case namesAnExtension = "names an extension"
        case readsASettingsRow = "reads a Settings > Previews row or limit"
        case rendersAPage = "renders a page"
        case routesAFile = "routes a file to a screen"
        case pairsCompanions = "pairs companions or follows a link"
        case drawsACheckOrBoard = "draws an interface check row or a gallery board"
        case readsFromAHost = "decides how a file is read from a host or kept"
    }

    /// A declaration that still knows a particular kind outside its plugin files: the step of
    /// `viewer-stage-plan.md` part 4 that removes it, what it does, and each word the scan finds there (`.pdf`,
    /// `PhotoFormat.pdf`, `showsPDF`, `"pdf"`, `enum`; "" for the declaration itself, as the name scan keys a plugin's
    /// constant). No site is left to the PDF stage (step 16): by then the main window, the reader screen and the store
    /// must already be free of every kind.
    struct Later: Sendable {
        public let place: String
        public let step: Int
        public let does: SiteRole
        public let words: Set<String>
        public init(_ place: String, _ step: Int, _ does: SiteRole, _ words: Set<String>) {
            self.place = place; self.step = step; self.does = does; self.words = words
        }
        /// The stage of Task 120 that removes it: the store's sites go with the store split (task item 8), every other
        /// with the viewer stage (task items 5 and 6).
        public var stage: String {
            place.hasPrefix("ReaderKit/Store/") ? "store split (task item 8)" : "viewer stage (task items 5 and 6)"
        }
    }

    /// The first step of `viewer-stage-plan.md` part 4 that may remove a site, and the last: step 16 is the PDF proof,
    /// which may edit none.
    static let laterSteps = 2...15

    /// The keys of `later` as the scan keys its hits: `File.swift:Decl:word`, or `File.swift:Decl` for "".
    static func keys(of later: [Later]) -> [String: String] {
        var keys: [String: String] = [:]
        for entry in later {
            for word in entry.words {
                keys[word.isEmpty ? entry.place : entry.place + ":" + word] = "step \(entry.step): \(entry.does.rawValue)"
            }
        }
        return keys
    }

    /// Whether this scan can find `key`'s word at all: a shared site found only with another app's kinds is not stale
    /// in this app's scan.
    static func canFind(_ key: String, names: Names) -> Bool {
        guard let colon = key.range(of: ":", options: .backwards) else { return true }
        let word = String(key[colon.upperBound...])
        let kinds = names.kinds
        if word.hasPrefix("\"") {
            let text = String(word.dropFirst().dropLast())
            return names.ids.contains(text) || names.titles.contains(text) || kinds.words.contains(text.lowercased())
                || kinds.extensions.contains(text)
        }
        if word.hasPrefix(".") { return kinds.dottedCases.contains(String(word.dropFirst())) }
        if word == "enum" {
            let declaration = key[..<colon.lowerBound].split(separator: ":").last.map(String.init) ?? ""
            return kinds.closedLists[declaration] != nil
        }
        if let dot = word.firstIndex(of: "."), word.first?.isUppercase == true {
            let list = String(word[..<dot])
            return kinds.closedLists.keys.contains { $0 == list || $0.hasSuffix("." + list) } || kinds.aliases[list] != nil
        }
        if word.first?.isLetter == true, word.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" }) {
            return kinds.members.contains(word) || kinds.questions.contains(word)
        }
        return true
    }

    /// The entries of `later` no hit uses that this scan could find: each must still be needed.
    static func unused(_ later: [Later], hits: [Hit], names: Names) -> [String] {
        unused(keys(of: later), hits: hits).filter { canFind($0, names: names) }
    }

    /// The entries of `later` that break the rules of the list: a step outside `laterSteps`, no word, or a word
    /// listed twice for one declaration.
    static func misfiled(_ later: [Later]) -> [String] {
        var seen = Set<String>()
        var wrong = later.filter { !laterSteps.contains($0.step) || $0.words.isEmpty }.map(\.place)
        for entry in later { for word in entry.words where !seen.insert(entry.place + ":" + word).inserted { wrong.append(entry.place + ":" + word) } }
        return wrong.sorted()
    }

    /// The names of `notKindNames` no source in `roots` declares, as a type, member or case: each must still be needed.
    /// Read over both apps' sources and the shared ones, since an exception may be one app's.
    static func staleNotKindNames(in roots: [URL]) throws -> [String] {
        var declared = Set<String>()
        for file in roots.flatMap(swiftFiles) {
            let outline = SwiftOutline(try String(contentsOf: file, encoding: .utf8))
            for declaration in outline.declarations { declared.insert(declaration.name); declared.insert(declaration.place) }
        }
        return notKindNames.keys.filter { !declared.contains($0) }.sorted()
    }
}

public extension PluginNameScan {
    /// A site that knows a particular kind where the scan cannot see it, kept by hand: a name that says what it does
    /// rather than which kind (`playback`, `originalPreview`), a closed list read through a value (`photo.format.rawValue`
    /// as the Type row), or a node of a kind in a tree. Each with the step that removes it and why the scan misses it.
    struct HandKept: Sendable {
        public let place: String
        public let step: Int
        public let does: SiteRole
        public let why: String
        public init(_ place: String, _ step: Int, _ does: SiteRole, _ why: String) {
            self.place = place; self.step = step; self.does = does; self.why = why
        }
    }

    /// The hand-kept places no longer declared under `folder`, and the entries left to the PDF stage: each is stale or
    /// misfiled, and the list shrinks as the stage that removes a site deletes its entry.
    static func stale(_ kept: [HandKept], in folder: URL) throws -> [String] {
        let root = folder.resolvingSymlinksInPath().path
        var declared = Set<String>()
        for file in swiftFiles(in: folder) {
            let relative = String(file.resolvingSymlinksInPath().path.dropFirst(root.count + 1))
            for declaration in SwiftOutline(try String(contentsOf: file, encoding: .utf8)).declarations {
                declared.insert(relative + ":" + declaration.place)
            }
        }
        return kept.filter { !declared.contains($0.place) || !laterSteps.contains($0.step) }.map(\.place).sorted()
    }
}
