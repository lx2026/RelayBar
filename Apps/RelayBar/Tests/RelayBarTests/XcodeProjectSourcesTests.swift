import Foundation
import XCTest

/// The package builds every Swift file in the app's source folder, but the Xcode project that builds the release
/// bundle lists its files one by one. A file added to the folder and not to the project passes every test and then
/// fails the release build.
final class XcodeProjectSourcesTests: XCTestCase {
    private static let app = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    func testEveryAppSourceFileIsCompiledByTheXcodeProject() throws {
        let project = try String(
            contentsOf: Self.app.appendingPathComponent("RelayBar.xcodeproj/project.pbxproj"), encoding: .utf8)
        let folder = Self.app.appendingPathComponent("Sources/RelayBar")
        let files = try XCTUnwrap(FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil))
            .compactMap { $0 as? URL }
            .filter { $0.pathExtension == "swift" }
            .map(\.lastPathComponent)
        XCTAssertGreaterThan(files.count, 20)
        let missing = files.filter { !project.contains("/* \($0) in Sources */") }.sorted()
        XCTAssertEqual(missing, [], "Add these to RelayBar.xcodeproj: the release build does not compile them.")
    }
}
