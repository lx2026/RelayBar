import Foundation
import XCTest

/// The reader is part of RelayBar: no text a person can see names Frame or treats RelayBar as another app. Internal
/// identifiers keep their names, and so do the markers already written on hosts and disks.
final class ProductNameTests: XCTestCase {
    /// Text that may say Frame: a video property and the markers already written beside people's files.
    private static let allowed: Set<String> = [
        "Frame rate",
        #"Frame Archive 1\n"#,
        #"Frame Remote Assets 1\n"#
    ]

    private static let repository = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()

    /// "Frame" as a word, not as part of a dotted identifier such as `com.example.Frame` or `Frame.Workspace`.
    private static let word = try! NSRegularExpression(pattern: #"(?<![.\w])Frame(?![\w]|\.\w)"#)

    private static func namesFrame(_ text: String) -> Bool {
        word.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    func testNoVisibleStringInEitherSourceTreeNamesReader() throws {
        let literal = try NSRegularExpression(pattern: #""((?:[^"\\\n]|\\.)*)"|'((?:[^'\\\n]|\\.)*)'"#)
        var found: [String] = []
        var scanned = 0
        for tree in ["Apps/RelayBar/Sources", "Apps/Reader/Sources"] {
            let root = Self.repository.appendingPathComponent(tree)
            let files = try XCTUnwrap(FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil))
            for case let file as URL in files where file.pathExtension == "swift" {
                scanned += 1
                let lines = try String(contentsOf: file, encoding: .utf8).components(separatedBy: "\n")
                for (index, line) in lines.enumerated() {
                    let code = line.trimmingCharacters(in: .whitespaces)
                    if code.hasPrefix("//") { continue }
                    for match in literal.matches(in: line, range: NSRange(line.startIndex..., in: line)) {
                        let range = match.range(at: 1).location != NSNotFound ? match.range(at: 1) : match.range(at: 2)
                        guard let text = Range(range, in: line).map({ String(line[$0]) }) else { continue }
                        if Self.namesFrame(text), !Self.allowed.contains(text) {
                            found.append("\(tree)/\(file.path.dropFirst(root.path.count + 1)):\(index + 1): \(text)")
                        }
                    }
                }
            }
        }
        XCTAssertGreaterThan(scanned, 100, "both source trees were read")
        XCTAssertEqual(found, [], found.joined(separator: "\n"))
    }

    func testNoInfoPlistValueNamesReader() throws {
        var found: [String] = []
        var plists = 0
        for tree in ["Apps/RelayBar", "Apps/Reader/Sources"] {
            let root = Self.repository.appendingPathComponent(tree)
            let files = try XCTUnwrap(FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil))
            for case let file as URL in files where file.lastPathComponent == "Info.plist" && !file.path.contains("/.build/") {
                plists += 1
                let value = try PropertyListSerialization.propertyList(from: Data(contentsOf: file), format: nil)
                for text in Self.strings(in: value) where Self.namesFrame(text) {
                    found.append("\(file.lastPathComponent): \(text)")
                }
            }
        }
        XCTAssertGreaterThan(plists, 0)
        XCTAssertEqual(found, [], found.joined(separator: "\n"))
    }

    /// The app `./scripts/build-app.sh` makes, when `RELAYBAR_BUILT_APP` names it: every Info.plist value, every file
    /// and folder name, and every string table in it. Module and symbol names inside the binary are not scanned.
    func testTheBuiltAppNamesNoReader() throws {
        guard let path = ProcessInfo.processInfo.environment["RELAYBAR_BUILT_APP"] else {
            throw XCTSkip("Set RELAYBAR_BUILT_APP to a built RelayBar.app to scan it.")
        }
        let app = URL(fileURLWithPath: path).standardizedFileURL
        XCTAssertEqual(app.pathExtension, "app")
        let files = try XCTUnwrap(FileManager.default.enumerator(at: app, includingPropertiesForKeys: nil))
        var found: [String] = []
        var names = 0, plists = 0, tables = 0
        for case let file as URL in files {
            let relative = String(file.standardizedFileURL.path.dropFirst(app.path.count + 1))
            names += 1
            if Self.namesFrame(file.lastPathComponent) { found.append("name: \(relative)") }
            switch file.pathExtension {
            case "plist" where file.lastPathComponent == "Info.plist", "strings", "stringsdict", "loctable":
                if file.pathExtension == "plist" { plists += 1 } else { tables += 1 }
                let value = try PropertyListSerialization.propertyList(from: Data(contentsOf: file), format: nil)
                for text in Self.strings(in: value) where Self.namesFrame(text) && !Self.allowed.contains(text) {
                    found.append("\(relative): \(text)")
                }
            default: continue
            }
        }
        XCTAssertGreaterThan(names, 100, "the whole bundle was walked")
        XCTAssertGreaterThan(plists, 1, "the app's and its helpers' Info.plist files were read")
        XCTAssertGreaterThan(tables, 0, "string tables were read")
        XCTAssertEqual(found, [], found.joined(separator: "\n"))
    }

    private static func strings(in value: Any) -> [String] {
        switch value {
        case let text as String: [text]
        case let array as [Any]: array.flatMap(strings)
        case let dictionary as [String: Any]: dictionary.keys.map { $0 } + dictionary.values.flatMap(strings)
        default: []
        }
    }
}
