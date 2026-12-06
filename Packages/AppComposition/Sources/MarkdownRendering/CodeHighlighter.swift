import CoreGraphics
import CoreText
import Foundation
import Highlighter

/// Highlights a code block once for each appearance. The page shows whichever matches.
final class CodeHighlighter: @unchecked Sendable {
    static let shared = CodeHighlighter()
    static let maximumHighlightedByteCount = 64 * 1_024

    struct Markup { let light: String; let dark: String }
    private final class Cached { let value: Markup; init(_ value: Markup) { self.value = value } }

    private let lock = NSLock()
    private var loaded = false
    private var light: Highlighter?
    private var dark: Highlighter?
    private var supportedLanguages: Set<String> = []
    private let cache = NSCache<NSString, Cached>()

    private init() {
        cache.countLimit = 256
        cache.totalCostLimit = 4 * 1_024 * 1_024
    }

    /// Nil when the block has no language, an unknown one, or is too large: it is then shown plain.
    func html(for code: String, language rawLanguage: String?) -> Markup? {
        guard code.utf8.count <= Self.maximumHighlightedByteCount, let rawLanguage, !rawLanguage.isEmpty else { return nil }
        let language = Self.aliases[rawLanguage] ?? rawLanguage
        lock.lock()
        defer { lock.unlock() }
        if !loaded {
            loaded = true
            light = Self.engine(theme: "github")
            dark = Self.engine(theme: "github-dark")
            supportedLanguages = Set(light?.supportedLanguages() ?? [])
        }
        guard supportedLanguages.contains(language), let light, let dark else { return nil }
        // Interpolated rather than digested: NSString bridging is lazy and NSCache does not hash the whole string.
        let key = "\(language)|\(code)" as NSString
        if let cached = cache.object(forKey: key) { return cached.value }
        guard let lightText = light.highlight(code, as: language), let darkText = dark.highlight(code, as: language) else { return nil }
        let markup = Markup(light: Self.markup(lightText), dark: Self.markup(darkText))
        cache.setObject(Cached(markup), forKey: key, cost: code.utf16.count * 6)
        return markup
    }

    /// The colours the highlighter gives each kind of JSON token, for one appearance.
    private struct JSONStyles { let key, string, number, literal, punctuation: String }
    private var jsonStyles: (light: JSONStyles, dark: JSONStyles)?

    /// A whole JSON text coloured as the highlighter colours JSON, in one pass, at any size. The highlighter itself
    /// takes minutes over megabytes, so it colours a short sample once per appearance and each token here takes the
    /// colour its kind had there. Nil when the highlighter is unavailable.
    func json(_ code: String) -> Markup? {
        lock.lock()
        let styles: (light: JSONStyles, dark: JSONStyles)?
        if let jsonStyles { styles = jsonStyles } else {
            lock.unlock()
            guard let probe = Self.probeMarkup() else { return nil }
            lock.lock()
            jsonStyles = probe
            styles = probe
        }
        lock.unlock()
        guard let styles else { return nil }
        return Markup(light: Self.colourJSON(code, styles.light), dark: Self.colourJSON(code, styles.dark))
    }

    private static let probe = #"{"key": "text", "n": 1, "t": true}"#
    private static func probeMarkup() -> (light: JSONStyles, dark: JSONStyles)? {
        guard let light = engine(theme: "github"), let dark = engine(theme: "github-dark"),
              let lightText = light.highlight(probe, as: "json"), let darkText = dark.highlight(probe, as: "json") else { return nil }
        func styles(_ text: NSAttributedString) -> JSONStyles {
            let source = probe as NSString
            func at(_ token: String) -> String { style(text.attributes(at: source.range(of: token).location, effectiveRange: nil)) }
            return JSONStyles(key: at(#""key""#), string: at(#""text""#), number: at("1"), literal: at("true"), punctuation: at("{"))
        }
        return (styles(lightText), styles(darkText))
    }

    /// Valid JSON, token by token: a string followed by ":" is a key. Punctuation and spaces between tokens run
    /// together in the text colour, as the highlighter groups them.
    private static func colourJSON(_ code: String, _ styles: JSONStyles) -> String {
        let bytes = Array(code.utf8)
        var result = ""
        result.reserveCapacity(bytes.count * 3)
        var index = 0, plain = 0
        func span(_ range: Range<Int>, _ style: String) {
            let piece = MarkdownRenderer.escaped(String(decoding: bytes[range], as: UTF8.self))
            let blank = bytes[range].allSatisfy { $0 == 0x20 || $0 == 0x0A || $0 == 0x09 }
            result += style.isEmpty || blank ? piece : "<span style=\"\(style)\">\(piece)</span>"
        }
        func token(_ end: Int, _ style: String) {
            if plain < index { span(plain..<index, styles.punctuation) }
            span(index..<end, style)
            index = end; plain = end
        }
        while index < bytes.count {
            switch bytes[index] {
            case UInt8(ascii: "\""):
                var end = index + 1
                while end < bytes.count, bytes[end] != UInt8(ascii: "\"") { end += bytes[end] == UInt8(ascii: "\\") ? 2 : 1 }
                end = min(end + 1, bytes.count)
                var next = end
                while next < bytes.count, bytes[next] == 0x20 || bytes[next] == 0x0A || bytes[next] == 0x09 { next += 1 }
                token(end, next < bytes.count && bytes[next] == UInt8(ascii: ":") ? styles.key : styles.string)
            case UInt8(ascii: "-"), UInt8(ascii: "0")...UInt8(ascii: "9"):
                var end = index + 1
                while end < bytes.count, "0123456789.eE+-".utf8.contains(bytes[end]) { end += 1 }
                token(end, styles.number)
            case UInt8(ascii: "a")...UInt8(ascii: "z"):
                var end = index + 1
                while end < bytes.count, (UInt8(ascii: "a")...UInt8(ascii: "z")).contains(bytes[end]) { end += 1 }
                token(end, styles.literal)
            default:
                index += 1
            }
        }
        if plain < bytes.count { span(plain..<bytes.count, styles.punctuation) }
        return result
    }

    private static func engine(theme: String) -> Highlighter? {
        guard let highlighter = Highlighter() else { return nil }
        guard highlighter.setTheme(theme, withFont: "Menlo-Regular", ofSize: 12) else { return nil }
        return highlighter
    }

    private static func markup(_ text: NSAttributedString) -> String {
        var result = ""
        text.enumerateAttributes(in: NSRange(location: 0, length: text.length)) { attributes, range, _ in
            let piece = MarkdownRenderer.escaped(text.attributedSubstring(from: range).string)
            let style = Self.style(attributes)
            let blank = piece.allSatisfy { $0 == " " || $0 == "\n" || $0 == "\t" }
            result += style.isEmpty || blank ? piece : "<span style=\"\(style)\">\(piece)</span>"
        }
        return result
    }

    private static func style(_ attributes: [NSAttributedString.Key: Any]) -> String {
        var style = ""
        if let color = attributes[.foregroundColor] as? HRColor,
           let rgb = color.cgColor.converted(to: Self.sRGB, intent: .defaultIntent, options: nil)?.components {
            style += String(format: "color:#%02x%02x%02x;",
                            Int((rgb[0] * 255).rounded()), Int((rgb[1] * 255).rounded()), Int((rgb[2] * 255).rounded()))
        }
        if let font = attributes[.font] as? HRFont {
            let traits = CTFontGetSymbolicTraits(font as CTFont)
            if traits.contains(.traitBold) { style += "font-weight:600;" }
            if traits.contains(.traitItalic) { style += "font-style:italic;" }
        }
        return style
    }

    private static let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!

    private static let aliases = [
        "c++": "cpp", "cs": "csharp", "html": "xml", "js": "javascript", "jsx": "javascript",
        "md": "markdown", "objc": "objectivec", "py": "python", "rb": "ruby", "sh": "bash",
        "shell": "bash", "ts": "typescript", "tsx": "typescript", "yml": "yaml", "zsh": "bash"
    ]
}
