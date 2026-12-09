import Foundation

/// The scans both apps' tests run over their production sources, written once.
public enum SourceScans {
    /// The repository's root, from this file's place in it.
    public static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    /// The Swift files under `folder`, relative to the root, without build products.
    public static func swiftFiles(under folder: String) -> [URL] {
        let base = root.appendingPathComponent(folder)
        return (FileManager.default.enumerator(at: base, includingPropertiesForKeys: nil)?.compactMap { $0 as? URL } ?? [])
            .filter { $0.pathExtension == "swift" && !$0.path.contains("/.build/") }
            .sorted { $0.path < $1.path }
    }

    /// A file's path from the root, such as `Apps/RelayBar/Sources/ReaderKit/Services/ScreenEffects.swift`.
    public static func relativePath(_ url: URL) -> String {
        let path = url.standardizedFileURL.path, base = root.standardizedFileURL.path + "/"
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
