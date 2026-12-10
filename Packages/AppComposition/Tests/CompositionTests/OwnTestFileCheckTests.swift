import Composition
import CompositionFixtures
import Foundation
import XCTest

private enum Holds: DeclarationKey {
    typealias Value = String
    static func describe(_ value: String) -> String { value }
}

private enum Site: PluginSite { typealias Environment = Void }

private struct Idle: Feature { func run(_ context: FeatureContext) async throws {} }

/// A plugin's own test file is required only where it states what the app does without its node; such a file names
/// that declaration, and any file asserts something and is for a plugin of the list.
final class OwnTestFileCheckTests: XCTestCase {
    private func plugin(_ id: String, _ declarations: [PluginDeclaration], nodes: Bool = true) -> Plugin {
        Plugin(describedBy: PluginDescriptor(id: id, title: id, summary: "A sample.", symbol: "leaf", isOnByDefault: true,
                                             group: .previews, position: 1),
               declares: declarations, nodes: nodes ? [.at(Site.self) { _ in FeatureNode(id) { Idle() } }] : [])
    }

    func testAFileIsRequiredOnlyWhereAPluginStatesWhatHoldsWithoutItsNodeAndMustNameItAndAssert() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("own-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        func write(_ id: String, _ text: String) throws {
            try text.write(to: folder.appendingPathComponent(id + ".swift"), atomically: true, encoding: .utf8)
        }
        let plugins = [
            plugin("holds", [.declare(Holds.self, "Keeps the colours")]),
            plugin("needs-only", [.declare(Holds.self, "Renders", needs: "needs-only")]),
            plugin("no-nodes", [.declare(Holds.self, "Adds a kind")], nodes: false),
            plugin("unnamed", [.declare(Holds.self, "Pins from menus")]),
            plugin("empty", [.declare(Holds.self, "Saves data")]),
        ]
        try write("needs-only", "func test() { XCTAssertTrue(true) }")
        try write("unnamed", "func test() { XCTAssertTrue(true) }")
        try write("empty", "// XCTAssertTrue(false) in a comment\nfunc test() { let s = \"#expect(Saves data)\" }")
        try write("gone", "func test() { #expect(true) }")
        XCTAssertEqual(FailedNodeCheck.ownTestFileProblems(in: folder, plugins: plugins), [
            "holds: states what holds without its node ([\"Keeps the colours\"]) but has no test file holds.swift",
            "unnamed.swift does not name “Pins from menus”, which holds without the node",
            "empty.swift asserts nothing",
            "gone.swift is for no plugin of the list",
        ])
    }
}
