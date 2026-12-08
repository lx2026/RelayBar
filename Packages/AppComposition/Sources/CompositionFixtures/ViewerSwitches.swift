import Foundation
import PreviewSupport

/// Finds, in an app's sources, every `switch` over a file's viewer (`ReaderViewer`), so a test can hold each app to the
/// rule that every place acting by viewer names every viewer and has no `default` (Task 116). A new viewer is then a
/// compile error at each site until it is handled there.
public enum ViewerSwitches {
    public struct Site: Equatable, CustomStringConvertible {
        public let file: String
        public let line: Int
        /// The viewers its cases name, at its own level.
        public let cases: Set<String>
        /// True when it has a `default` at its own level.
        public let hasDefault: Bool
        public var description: String { "\(file):\(line)" }
    }

    /// Each switch over an expression ending in `.viewer` in the Swift files under `sources`.
    public static func sites(in sources: URL) throws -> [Site] {
        let files = FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil)?
            .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }.sorted { $0.path < $1.path } ?? []
        var sites: [Site] = []
        let opening = try NSRegularExpression(pattern: #"switch [^{\n]*\.viewer\s*\{"#)
        for file in files {
            let text = try String(contentsOf: file, encoding: .utf8)
            let characters = Array(text.utf16)
            for match in opening.matches(in: text, range: NSRange(location: 0, length: characters.count)) {
                var depth = 1, index = match.range.location + match.range.length
                var topLevel = ""
                while index < characters.count, depth > 0 {
                    let unit = characters[index]
                    if unit == UInt16(UInt8(ascii: "{")) { depth += 1 }
                    if unit == UInt16(UInt8(ascii: "}")) { depth -= 1 }
                    if depth == 1 { topLevel += String(utf16CodeUnits: [unit], count: 1) }
                    index += 1
                }
                let labels = topLevel.components(separatedBy: .newlines).flatMap { line -> [String] in
                    line.components(separatedBy: ";").compactMap { part in
                        let trimmed = part.trimmingCharacters(in: .whitespaces)
                        guard trimmed.hasPrefix("case ") else { return nil }
                        return String(trimmed.dropFirst(5).prefix { $0 != ":" })
                    }
                }
                let named = Set(ReaderViewer.allCases.map(\.rawValue).filter { viewer in
                    labels.contains { $0.components(separatedBy: ",").contains { $0.trimmingCharacters(in: .whitespaces) == "." + viewer } }
                }).union(labels.contains { $0.contains("nil") } ? ["nil"] : [])
                let hasDefault = topLevel.components(separatedBy: .newlines).contains {
                    $0.components(separatedBy: ";").contains { $0.trimmingCharacters(in: .whitespaces).hasPrefix("default") }
                }
                let line = text.utf16.prefix(match.range.location).filter { $0 == UInt16(UInt8(ascii: "\n")) }.count + 1
                let relative = String(file.path.dropFirst(sources.path.count + 1))
                sites.append(Site(file: relative, line: line, cases: named, hasDefault: hasDefault))
            }
        }
        return sites
    }

    /// The sites that miss a viewer or have a `default`; empty when every site is exhaustive by name.
    public static func faults(in sites: [Site]) -> [String] {
        let all = Set(ReaderViewer.allCases.map(\.rawValue))
        return sites.compactMap { site in
            if site.hasDefault { return "\(site) has a default" }
            let missing = all.subtracting(site.cases)
            return missing.isEmpty ? nil : "\(site) does not name \(missing.sorted().joined(separator: ", "))"
        }
    }
}
