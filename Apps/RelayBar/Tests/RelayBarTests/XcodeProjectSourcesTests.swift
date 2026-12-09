import Foundation
import XCTest

/// The package builds every Swift file in the app's source folder, but the Xcode project that builds the release
/// bundle lists its files one by one, apart from the folders it keeps in step with the disk (`Plugins`, so a new
/// plugin's file joins the target by itself). A file added elsewhere and not to the project passes every test and then
/// fails the release build.
final class XcodeProjectSourcesTests: XCTestCase {
    private static let app = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    func testEveryAppSourceFileIsCompiledByTheXcodeProject() throws {
        let project = try String(
            contentsOf: Self.app.appendingPathComponent("RelayBar.xcodeproj/project.pbxproj"), encoding: .utf8)
        let folder = Self.app.appendingPathComponent("Sources/RelayBar")
        let synchronized = try Self.synchronizedFolders(project)
        XCTAssertEqual(synchronized, ["Plugins"], "the plugins' folder joins the target by itself")
        let files = try XCTUnwrap(FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil))
            .compactMap { $0 as? URL }
            .filter { $0.pathExtension == "swift" }
            .filter { file in !synchronized.contains(file.deletingLastPathComponent().lastPathComponent) }
            .map(\.lastPathComponent)
        XCTAssertGreaterThan(files.count, 20)
        let missing = files.filter { !project.contains("/* \($0) in Sources */") }.sorted()
        XCTAssertEqual(missing, [], "Add these to RelayBar.xcodeproj: the release build does not compile them.")
    }

    /// The folders the app's target keeps in step with the disk: each synchronized group the target names.
    static func synchronizedFolders(_ project: String) throws -> Set<String> {
        let group = try NSRegularExpression(
            pattern: #"(\w+) /\* [^*]+ \*/ = \{isa = PBXFileSystemSynchronizedRootGroup; path = ([^;]+);"#)
        let text = project as NSString
        let groups = group.matches(in: project, range: NSRange(location: 0, length: text.length)).map {
            (id: text.substring(with: $0.range(at: 1)), path: text.substring(with: $0.range(at: 2)))
        }
        guard let start = project.range(of: "fileSystemSynchronizedGroups = (") else { return [] }
        let list = project[start.upperBound...].prefix { $0 != ")" }
        return Set(groups.filter { list.contains($0.id) }.map(\.path))
    }
}
