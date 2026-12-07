import Foundation
import XCTest

/// RelayBar is one app with the reader inside it. Nothing in the repository, and nothing a person can see in the built
/// app, names the reader's earlier separate app, except what `ProductName.kept` and `ProductName.records` list. The
/// names that app wrote on disks and hosts appear only where `ProductName.allowsEarlier` says.
final class ProductNameTests: XCTestCase {
    /// The one allowlist. Everything else that names the earlier app fails `testNoTrackedFileNamesTheEarlierApp`.
    enum ProductName {
        /// Names that must stay as they are, matched in any letter case: the identifiers the carry-over reads.
        static let kept: [String] = [
            // The earlier app's bundle identifier: its preference files and Application Support folder.
            "com.lx2026.Frame",
            // The earlier app's app group, in the entitlement and the carry-over, and its stand-in in a release test.
            "FrameRelay",
            // The earlier access grant in RelayBar's defaults, which the carry-over removes.
            "frameViewer.readAccess.v1",
        ]

        /// What the earlier app wrote on disks, on hosts and in defaults, longest first, matched in any letter case:
        /// the comments folder, format and default description, the archive's marker, text, records and staging
        /// folder, the host archive's marker and text, and the split view's autosave name.
        static let earlier: [String] = [
            "Review comments made in Frame", "Frame.Workspace.Sidebar.v2", "Frame Remote Assets 1", ".frame-asset.json",
            "Frame Archive 1", ".frame-archive", "frame-comments", ".frame-remote", ".frame",
        ]
        /// The two tables the rename rule reads (Swift for the reader and the mobile app, Python for the helper).
        static let tables = ["Packages/AppComposition/Sources/DocumentReview/EarlierNames.swift",
                             "Apps/RelayBar/Sources/RelayBar/ReaderRemoteNames.swift"]
        /// An earlier on-disk name may appear in the tables, in tests, and in documents that describe the move.
        static func allowsEarlier(_ path: String) -> Bool {
            tables.contains(path) || path.contains("/Tests/") || path.contains("/UITests/") || path.hasSuffix(".md")
        }
        /// The reserved folder's earlier name where the word pattern below does not see it: in a path or a quoted name.
        static let folder = try! NSRegularExpression(pattern: #"\.frame(?=[/'"`])"#, options: .caseInsensitive)

        /// Records of how the repository got here. They are history and are not rewritten.
        static let records: [Record] = [
            // Task specs (the archive, Tasks 099 to 102 and the older open ones), verification records, the earlier
            // app's own records and the scripts that drew its design mock, the changelog's released sections, and
            // the release guide's dated history.
            .folder("docs/task-specs/"),
            .folder("docs/verification/"),
            .folder("Apps/Reader/docs/"),
            .folder("Apps/Reader/Scripts/"),
            .from("CHANGELOG.md", "\n## ["),
            .from("docs/system-specs/operations/build-and-release.md", "\n## Release and installation history"),
            // This check, which has to spell the name it looks for.
            .path("Apps/RelayBar/Tests/RelayBarTests/ProductNameTests.swift"),
        ]

        enum Record {
            /// Every file under the folder, and every link into it.
            case folder(String)
            /// The file from the first occurrence of the marker to its end.
            case from(String, String)
            /// The file at that path, which a record uses.
            case path(String)
        }

        /// The ordinary word, and system names that hold it.
        static let ordinary: [String] = [
            "Frame rate", "NSWindow Frame ", "frame-src", "frameRect", "frameInfo", "frameRate",
            "frameDidChangeNotification", "frameAutosaveName", "frameOfCell", "frameOfOutlineCell",
        ]

        /// The name as a word or the start of an identifier (`Frame`, `Frame's`, `FrameKit`), as an environment variable
        /// (`FRAME_…`), or in a lowercase identifier (`frameFind`, `frame-find`).
        static let word = try! NSRegularExpression(pattern: #"(?<![A-Za-z0-9_])(?:Frame(?![a-z])|FRAME(?![A-Z])|frame(?=[A-Z]|-))"#)
        static let recordLink = try! NSRegularExpression(pattern: #"[\w./-]*(?:verification|task-specs)/[\w./#-]*"#)

        /// Each mention of the earlier app in `text`, after the kept names, the ordinary word and links to records, and
        /// the earlier on-disk names where they are allowed.
        static func mentions(in text: String, allowingEarlier: Bool = false) -> [String] {
            var rest = text
            for name in kept + ordinary + (allowingEarlier ? earlier : []) {
                rest = rest.replacingOccurrences(of: name, with: " ", options: .caseInsensitive)
            }
            let range = NSRange(rest.startIndex..., in: rest)
            rest = recordLink.stringByReplacingMatches(in: rest, range: range, withTemplate: " ")
            let matches = word.matches(in: rest, range: NSRange(rest.startIndex..., in: rest))
                + folder.matches(in: rest, range: NSRange(rest.startIndex..., in: rest))
            return matches.map { match in
                let line = (rest as NSString).lineRange(for: match.range)
                return (rest as NSString).substring(with: line).trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }

        /// The part of the tracked file at `path` that is not a record, or nil when all of it is.
        static func scanned(_ path: String, _ text: String) -> String? {
            var text = text
            for record in records {
                switch record {
                case .folder(let folder) where path.hasPrefix(folder): return nil
                case .path(let kept) where path == kept: return nil
                case .from(let file, let marker) where file == path:
                    if let start = text.range(of: marker) { text = String(text[..<start.lowerBound]) }
                default: continue
                }
            }
            return text
        }
    }

    private static let repository = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()

    /// Every tracked path, and the text of every tracked file that is UTF-8 without a zero byte: sources of the Mac and
    /// mobile apps, the shared packages, scripts, project files, the website and the documents.
    func testNoTrackedFileNamesTheEarlierApp() throws {
        let git = Process()
        git.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        git.arguments = ["-C", Self.repository.path, "ls-files", "-z"]
        let pipe = Pipe()
        git.standardOutput = pipe
        try git.run()
        let listing = pipe.fileHandleForReading.readDataToEndOfFile()
        git.waitUntilExit()
        XCTAssertEqual(git.terminationStatus, 0)
        let paths = listing.split(separator: 0).map { String(decoding: $0, as: UTF8.self) }
        var found: [String] = []
        var texts = 0, records = 0
        for path in paths {
            let url = Self.repository.appendingPathComponent(path)
            guard let data = try? Data(contentsOf: url) else { continue }
            let text = data.contains(0) ? nil : String(data: data, encoding: .utf8)
            guard let scanned = ProductName.scanned(path, text ?? "") else { records += 1; continue }
            found += ProductName.mentions(in: path).map { _ in "path: \(path)" }
            guard text != nil else { continue }
            texts += 1
            found += ProductName.mentions(in: scanned, allowingEarlier: ProductName.allowsEarlier(path)).map { "\(path): \($0)" }
        }
        XCTAssertGreaterThan(texts, 400, "the tracked text files were read")
        XCTAssertGreaterThan(records, 100, "the records were set aside")
        XCTAssertEqual(found, [], found.joined(separator: "\n"))
    }

    /// The check finds the name where it would come back, and leaves the kept names, the ordinary word and records.
    func testTheCheckFindsTheNameAndOnlyTheName() {
        for text in ["Open in Frame", "Frame's window", "FrameKit", "import Frame", "FRAME_SNAPSHOT_DIR", "frameFind",
                     "--frame-page", "frame-document:", "Frame.", "the Frame app", "FRAME"] {
            XCTAssertEqual(ProductName.mentions(in: text).count, 1, text)
        }
        for text in ["frame rate", "Frame rate", "window.frame.width", ".frame(width: 4)", "iframe", "setFrameSize",
                     "Frameworks", "Frames of the drawn features", "frame-src 'none'", "frameRect", "NSWindow Frame main",
                     "view.frame = rect", "com.lx2026.Frame.plist", "39HYFR5Z65.FrameRelay",
                     "[Task 050](../../verification/050-frame-viewer-local-install.md)", "frameViewer.readAccess.v1"] {
            XCTAssertEqual(ProductName.mentions(in: text), [], text)
        }
        // The earlier on-disk names are found outside the tables, tests and documents, and only there.
        for text in ["notes/.frame/comments/a.md.json", "notes/.FRAME/comments", #""format": "frame-comments""#,
                     "Frame Archive 1\n", ".frame-remote", #"child_dir(parent,'.frame',saving)"#, #"folder = ".frame""#,
                     "Frame.Workspace.Sidebar.v2", ".frame-asset.json", "Review comments made in Frame on the document"] {
            XCTAssertFalse(ProductName.mentions(in: text).isEmpty, text)
            XCTAssertEqual(ProductName.mentions(in: text, allowingEarlier: true), [], text)
        }
        XCTAssertEqual(ProductName.mentions(in: "Open in Frame", allowingEarlier: true).count, 1, "only the on-disk names are allowed")
        for path in ProductName.tables + ["Apps/Reader/Tests/ReaderKitTests/EarlierNamesTests.swift", "docs/system-specs/modules/reader.md"] {
            XCTAssertTrue(ProductName.allowsEarlier(path), path)
        }
        for path in ["Apps/Reader/Sources/ReaderKit/Services/ArchiveService.swift", "Apps/RelayBar/Sources/RelayBar/ReaderRemoteHelper.swift",
                     "Packages/AppComposition/Sources/DocumentReview/CommentsFile.swift", "docs/index.html"] {
            XCTAssertFalse(ProductName.allowsEarlier(path), path)
        }
        XCTAssertNil(ProductName.scanned("docs/verification/053-frame-direct-delete.md", "Frame"))
        XCTAssertEqual(ProductName.scanned("CHANGELOG.md", "## Unreleased\nFrame\n## [1.0]\nFrame")
            .map { ProductName.mentions(in: $0) }?.count, 1, "the unreleased section is scanned and the released ones are not")
    }

    /// The app `./scripts/build-app.sh` makes, when `RELAYBAR_BUILT_APP` names it: every Info.plist value, every file
    /// and folder name, and every string table in it. Module and symbol names inside the binary are not scanned.
    func testTheBuiltAppNamesNoEarlierApp() throws {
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
            if !ProductName.mentions(in: file.lastPathComponent).isEmpty { found.append("name: \(relative)") }
            switch file.pathExtension {
            case "plist" where file.lastPathComponent == "Info.plist", "strings", "stringsdict", "loctable":
                if file.pathExtension == "plist" { plists += 1 } else { tables += 1 }
                let value = try PropertyListSerialization.propertyList(from: Data(contentsOf: file), format: nil)
                for text in Self.strings(in: value) where !ProductName.mentions(in: text).isEmpty {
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
