import CompositionFixtures
import Foundation
import XCTest

/// The modules RelayBar ships are its app target and the package libraries its Xcode project links; none links or
/// imports test support.
final class PackageTargetTests: XCTestCase {
    func testTheShippedModulesLinkNoTestSupport() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let manifest = try String(contentsOf: root.appendingPathComponent("Package.swift"), encoding: .utf8)
        let project = try String(contentsOf: root.appendingPathComponent("RelayBar.xcodeproj/project.pbxproj"), encoding: .utf8)
        let local = ShippedModules.linkedProducts(inProject: project).filter { ShippedModules.declaration(of: $0, inManifest: manifest) != nil }
        XCTAssertEqual(local.union(["RelayBar"]), shippedModules)
        XCTAssertEqual(ShippedModules.problems(shippedModules, manifest: manifest, sources: root.appendingPathComponent("Sources")), [])
    }
}
