import Foundation
import XCTest

/// The package builds every Swift file in the app's source folder, but the Xcode project that builds the release
/// bundle lists its files one by one, apart from the one folder it keeps in step with the disk (`Sources/RelayBar/Plugins`,
/// so a new plugin's file joins the target by itself), named by its path. A file added elsewhere, another folder named
/// `Plugins` included, and not to the project passes every test and then fails the release build.
final class XcodeProjectSourcesTests: XCTestCase {
    private static let app = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    func testEveryAppSourceFileIsCompiledByTheXcodeProject() throws {
        let project = try String(
            contentsOf: Self.app.appendingPathComponent("RelayBar.xcodeproj/project.pbxproj"), encoding: .utf8)
        let folder = Self.app.appendingPathComponent("Sources/RelayBar")
        let synchronized = try Self.synchronizedFolders(project)
        XCTAssertEqual(synchronized, ["Sources/RelayBar/Plugins"], "the plugins' folder joins the target by itself")
        let root = Self.app.resolvingSymlinksInPath().path + "/"
        let files = try XCTUnwrap(FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil))
            .compactMap { $0 as? URL }
            .filter { $0.pathExtension == "swift" }
            .filter { file in
                let relative = String(file.resolvingSymlinksInPath().path.dropFirst(root.count))
                return !synchronized.contains { relative.hasPrefix($0 + "/") }
            }
            .map(\.lastPathComponent)
        XCTAssertGreaterThan(files.count, 20)
        let missing = files.filter { !project.contains("/* \($0) in Sources */") }.sorted()
        XCTAssertEqual(missing, [], "Add these to RelayBar.xcodeproj: the release build does not compile them.")
    }

    /// Only the synchronised folder is exempt: a folder of the same name elsewhere is not.
    func testOnlyTheSynchronisedFolderIsExemptByItsPath() throws {
        let project = """
            120 = {isa = PBXGroup; children = (140 /* Sources */,); sourceTree = "<group>"; };
            140 /* Sources */ = {isa = PBXGroup; children = (150 /* Views */, 3D0 /* Plugins */,); name = Sources; path = Sources/RelayBar; sourceTree = "<group>"; };
            150 /* Views */ = {isa = PBXGroup; children = (); path = Views; sourceTree = "<group>"; };
            3D0 /* Plugins */ = {isa = PBXFileSystemSynchronizedRootGroup; path = Plugins; sourceTree = "<group>"; };
            fileSystemSynchronizedGroups = (3D0 /* Plugins */,);
            """
        XCTAssertEqual(try Self.synchronizedFolders(project), ["Sources/RelayBar/Plugins"])
    }

    /// The folders the app's target keeps in step with the disk, each by its path from the project's folder: each
    /// synchronized group the target names, below the groups that hold it.
    static func synchronizedFolders(_ project: String) throws -> Set<String> {
        let group = try NSRegularExpression(
            pattern: #"(\w+) /\* [^*]+ \*/ = \{isa = PBXFileSystemSynchronizedRootGroup; path = ([^;]+);"#)
        let text = project as NSString
        let groups = group.matches(in: project, range: NSRange(location: 0, length: text.length)).map {
            (id: text.substring(with: $0.range(at: 1)), path: text.substring(with: $0.range(at: 2)))
        }
        // Each plain group: its id, the ids it holds and its own path, if any.
        let plain = try NSRegularExpression(
            pattern: #"(\w+)(?: /\* [^*]+ \*/)? = \{\s*isa = PBXGroup;\s*children = \(([^)]*)\);([^}]*)\}"#)
        let parents = plain.matches(in: project, range: NSRange(location: 0, length: text.length)).map { match in
            let rest = text.substring(with: match.range(at: 3))
            let path = rest.range(of: #"path = ([^;]+);"#, options: .regularExpression).map {
                String(rest[$0].dropFirst("path = ".count).dropLast())
            }
            return (id: text.substring(with: match.range(at: 1)), children: text.substring(with: match.range(at: 2)), path: path)
        }
        func path(of id: String, own: String?) -> String {
            guard let parent = parents.first(where: { $0.children.range(of: #"\b"# + id + #"\b"#, options: .regularExpression) != nil })
            else { return own ?? "" }
            let above = path(of: parent.id, own: parent.path)
            return [above, own ?? ""].filter { !$0.isEmpty }.joined(separator: "/")
        }
        guard let start = project.range(of: "fileSystemSynchronizedGroups = (") else { return [] }
        let list = project[start.upperBound...].prefix { $0 != ")" }
        return Set(groups.filter { list.contains($0.id) }.map { path(of: $0.id, own: $0.path) })
    }
}
