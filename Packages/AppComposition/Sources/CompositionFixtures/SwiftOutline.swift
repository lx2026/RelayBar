import Foundation

/// A Swift file read just far enough to say which declaration each place in it belongs to: comments and string
/// literals are set apart, and each declaration's extent is found by its brackets, not by indentation.
public struct SwiftOutline {
    /// A declaration and the part of the file it spans, by UTF-16 offset.
    public struct Declaration: Sendable {
        public enum Kind: Sendable { case type, member, value }
        public let name: String
        public let kind: Kind
        /// Whether it is `static` or `class` (a type's own value, reached as `Type.name`).
        public let isStatic: Bool
        public let start: Int
        public let end: Int
        /// The declarations it sits in, outermost first.
        public let parents: [String]
        /// The types it sits in, outermost first.
        public let holders: [String]
        /// Its name with the types it sits in, as a scan's key names it (`FileView.place`).
        public var place: String { (holders + [name]).joined(separator: ".") }
    }

    /// One string literal: its contents (interpolations included as written) and where it starts.
    public struct Literal: Sendable {
        public let text: String
        public let offset: Int
    }

    public let text: String
    /// The file with every comment and string literal blanked out, so a pattern searched in it finds only code.
    public let code: String
    public let declarations: [Declaration]
    public let literals: [Literal]
    /// The code interpolated into each string literal (`"\\(code)"`), with where it starts: code too, which a scan
    /// reads with an outline of its own.
    public let interpolations: [Literal]
    private let lineStarts: [Int]

    public init(_ text: String) {
        self.text = text
        let units = Array(text.utf16)
        var code = units
        var literals: [Literal] = []
        var interpolations: [Literal] = []
        // Blank comments and strings, keeping newlines, and collect each literal's text.
        var index = 0
        func blank(_ range: Range<Int>) { for i in range where code[i] != 10 { code[i] = 32 } }
        func at(_ i: Int, _ s: String) -> Bool {
            let u = Array(s.utf16)
            return i + u.count <= units.count && Array(units[i..<(i + u.count)]) == u
        }
        while index < units.count {
            if at(index, "//") {
                let end = units[index...].firstIndex(of: 10) ?? units.count
                blank(index..<end); index = end
            } else if at(index, "/*") {
                var depth = 0, i = index
                repeat {
                    if at(i, "/*") { depth += 1; i += 2 } else if at(i, "*/") { depth -= 1; i += 2 } else { i += 1 }
                } while depth > 0 && i < units.count
                blank(index..<i); index = i
            } else if units[index] == 34 || (units[index] == 35 && Self.rawQuote(units, index) != nil) {
                let hashes = units[index] == 35 ? Self.rawQuote(units, index)! : 0
                let open = index + hashes
                let multi = at(open, "\"\"\"")
                let quote = multi ? 3 : 1
                var i = open + quote
                var parens = 0
                var interpolationStart = 0
                let closer = String(repeating: "\"", count: quote) + String(repeating: "#", count: hashes)
                let escape = "\\" + String(repeating: "#", count: hashes)
                while i < units.count {
                    if parens == 0, at(i, closer) { break }
                    if at(i, escape + "(") {
                        if parens == 0 { interpolationStart = i + escape.utf16.count + 1 }
                        parens += 1; i += escape.utf16.count + 1; continue
                    }
                    if parens > 0, units[i] == 40 { parens += 1 } else if parens > 0, units[i] == 41 {
                        parens -= 1
                        if parens == 0 {
                            interpolations.append(Literal(text: String(utf16CodeUnits: Array(units[interpolationStart..<i]),
                                                                       count: i - interpolationStart), offset: interpolationStart))
                        }
                    }
                    if parens == 0, at(i, escape), hashes == 0 { i += 2; continue }
                    i += 1
                }
                let contentStart = open + quote, contentEnd = min(i, units.count)
                literals.append(Literal(text: String(utf16CodeUnits: Array(units[contentStart..<contentEnd]),
                                                     count: contentEnd - contentStart), offset: index))
                let end = min(i + closer.utf16.count, units.count)
                // Its closing quote stays, so a line ending in a string does not read as one continued.
                blank(index..<end); if end > index { code[end - 1] = 34 }; index = end
            } else {
                index += 1
            }
        }
        self.code = String(utf16CodeUnits: code, count: code.count)
        self.literals = literals
        self.interpolations = interpolations
        var starts = [0]
        for (i, unit) in units.enumerated() where unit == 10 { starts.append(i + 1) }
        lineStarts = starts
        declarations = Self.declarations(in: code)
    }

    /// The number of `#` before a raw string's quote at `index`, or nil.
    private static func rawQuote(_ units: [UInt16], _ index: Int) -> Int? {
        var i = index
        while i < units.count, units[i] == 35 { i += 1 }
        return i < units.count && units[i] == 34 && i > index ? i - index : nil
    }

    private static let keywords: Set<String> = [
        "let", "var", "func", "init", "deinit", "subscript", "struct", "enum", "class", "extension", "actor", "protocol",
        "case", "typealias", "static", "if", "guard", "for", "while", "switch", "return", "in", "is", "as", "where",
    ]

    /// Every declaration in blanked code, with its extent: from its keyword to the end of the line on which every
    /// bracket opened after it has closed, carried on while the next line continues the expression.
    private static func declarations(in code: [UInt16]) -> [Declaration] {
        struct Open { let name: String; let kind: Declaration.Kind; let isStatic: Bool; let start: Int; let depth: Int
                      var opened = false }
        var result: [Declaration] = []
        var stack: [Open] = []
        var depth = 0
        var i = 0
        var previousWord = ""
        func isIdentifier(_ u: UInt16) -> Bool {
            (u >= 65 && u <= 90) || (u >= 97 && u <= 122) || (u >= 48 && u <= 57) || u == 95
        }
        func word(at start: Int) -> (String, Int) {
            var j = start
            while j < code.count, isIdentifier(code[j]) { j += 1 }
            return (String(utf16CodeUnits: Array(code[start..<j]), count: j - start), j)
        }
        func nextWord(after j: Int) -> (String, Int)? {
            var k = j
            while k < code.count, code[k] == 32 || code[k] == 9 { k += 1 }
            guard k < code.count, isIdentifier(code[k]) || code[k] == 96 else { return nil }
            if code[k] == 96 { k += 1 }
            return word(at: k)
        }
        func close(at end: Int) {
            let open = stack.removeLast()
            result.append(Declaration(name: open.name, kind: open.kind, isStatic: open.isStatic, start: open.start,
                                      end: end, parents: stack.map(\.name),
                                      holders: stack.filter { $0.kind == .type }.map(\.name)))
        }
        /// Whether the line after `newline` continues the expression on this one.
        func continues(_ newline: Int) -> Bool {
            var k = newline - 1
            while k >= 0, code[k] == 32 || code[k] == 9 { k -= 1 }
            if k >= 0, [61, 43, 44, 40, 91, 58, 63, 124, 38].contains(code[k]) { return true } // = + , ( [ : ? | &
            if k >= 1, code[k] == 62, code[k - 1] == 45 { return true } // ->
            var n = newline + 1
            while n < code.count, code[n] == 32 || code[n] == 9 || code[n] == 10 { n += 1 }
            return n < code.count && (code[n] == 46 || code[n] == 63 || code[n] == 58) // . ? :
        }
        while i < code.count {
            let unit = code[i]
            if isIdentifier(unit), i == 0 || !isIdentifier(code[i - 1]) {
                let (w, end) = word(at: i)
                var declared: (String, Declaration.Kind)?
                switch w {
                case "func":
                    if let (name, _) = nextWord(after: end) { declared = (name, .member) }
                case "init", "deinit", "subscript":
                    if previousWord != "." && previousWord != "self" && previousWord != "super" { declared = (w, .member) }
                case "struct", "enum", "class", "extension", "actor", "protocol":
                    if let (name, _) = nextWord(after: end), !keywords.contains(name) { declared = (name, .type) }
                case "let", "var":
                    if let (name, _) = nextWord(after: end), !keywords.contains(name) { declared = (name, .value) }
                case "case":
                    if let (name, _) = nextWord(after: end), !keywords.contains(name), !name.first!.isNumber {
                        declared = (name, .member)
                    }
                default: break
                }
                if let (name, kind) = declared {
                    let line = Self.lineText(code, at: i)
                    let isStatic = line.contains("static ") || line.hasPrefix("class ") || line.contains(" class func")
                        || line.contains(" class var")
                    stack.append(Open(name: name, kind: kind, isStatic: isStatic, start: i, depth: depth))
                }
                previousWord = w
                i = end
                continue
            }
            if unit == 46 { previousWord = "." }
            if unit == 123 || unit == 40 || unit == 91 { // { ( [
                depth += 1
                if let last = stack.indices.last, stack[last].depth == depth - 1 { stack[last].opened = true }
            } else if unit == 125 || unit == 41 || unit == 93 { // } ) ]
                depth -= 1
                // A declaration whose own block or the block it sits in closes here ends here.
                while let last = stack.last, last.depth > depth { close(at: i + 1) }
            } else if unit == 10 {
                while let last = stack.last, last.depth == depth, !continues(i) { close(at: i) }
            }
            i += 1
        }
        while !stack.isEmpty { close(at: code.count) }
        return result
    }

    private static func lineText(_ code: [UInt16], at index: Int) -> String {
        var s = index
        while s > 0, code[s - 1] != 10 { s -= 1 }
        var e = index
        while e < code.count, code[e] != 10 { e += 1 }
        return String(utf16CodeUnits: Array(code[s..<e]), count: e - s).trimmingCharacters(in: .whitespaces)
    }

    /// The declarations containing `offset`, outermost first.
    public func enclosing(_ offset: Int) -> [Declaration] {
        declarations.filter { $0.start <= offset && offset < $0.end }.sorted { $0.start < $1.start }
    }

    /// The declaration a place in the file belongs to, as an allowance names it: the outermost declaration that is not
    /// a type, with the types it sits in (`MobileComposition.tree`, `MobilePlugin.dataSaver`, `dataSaverPlugin`); or
    /// the innermost type; "" at file level outside any.
    public func place(_ offset: Int) -> String {
        let found = enclosing(offset)
        if let member = found.first(where: { $0.kind != .type }) {
            return (member.holders + [member.name]).joined(separator: ".")
        }
        return found.last.map { ($0.holders + [$0.name]).joined(separator: ".") } ?? ""
    }

    /// The 1-based line of an offset.
    public func line(_ offset: Int) -> Int {
        var low = 0, high = lineStarts.count - 1
        while low < high {
            let mid = (low + high + 1) / 2
            if lineStarts[mid] <= offset { low = mid } else { high = mid - 1 }
        }
        return low + 1
    }

    /// The text of the line holding an offset, trimmed.
    public func lineText(_ offset: Int) -> String {
        let units = Array(text.utf16)
        return Self.lineText(units, at: min(offset, max(units.count - 1, 0)))
    }
}
