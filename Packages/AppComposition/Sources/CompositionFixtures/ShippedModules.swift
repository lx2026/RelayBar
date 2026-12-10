import Foundation

/// For each app's check that test support stays out of what it ships: the modules an app links, read from its
/// manifest and its Xcode project, and where any of them reaches the test support.
public enum ShippedModules {
    /// The modules a test support target provides, which nothing an app ships may link or import.
    public static let testSupport: Set<String> = ["CompositionFixtures", "OpenSSHTestServer"]

    /// The text of target `name`'s declaration in a package manifest: from its `.target(` to the matching bracket.
    public static func declaration(of name: String, inManifest manifest: String) -> String? {
        let openers = [".target(", ".executableTarget(", ".testTarget(", ".library(", ".executable(", ".product("]
        var searched = manifest.startIndex
        while let named = manifest.range(of: "name: \"\(name)\"", range: searched..<manifest.endIndex) {
            searched = named.upperBound
            let before = manifest[..<named.lowerBound]
            guard let open = openers.compactMap({ before.range(of: $0, options: .backwards) })
                .max(by: { $0.lowerBound < $1.lowerBound }), [".target(", ".executableTarget(", ".testTarget("]
                .contains(String(manifest[open])) else { continue }
            var depth = 0
            var index = manifest.index(before: open.upperBound)
            while index < manifest.endIndex {
                if manifest[index] == "(" { depth += 1 }
                if manifest[index] == ")" { depth -= 1; if depth == 0 { return String(manifest[open.lowerBound...index]) } }
                index = manifest.index(after: index)
            }
        }
        return nil
    }

    /// The products an Xcode project's targets link from Swift packages.
    public static func linkedProducts(inProject project: String) -> Set<String> {
        let pattern = try! NSRegularExpression(pattern: "isa = XCSwiftPackageProductDependency;[^}]*?productName = ([^;]+);")
        let text = project as NSString
        return Set(pattern.matches(in: project, range: NSRange(location: 0, length: text.length)).map {
            text.substring(with: $0.range(at: 1)).trimmingCharacters(in: .whitespaces)
        })
    }

    /// Each problem with `modules`, the modules an app ships, each a target of `manifest` with its sources in
    /// `sources/<module>`: a module that depends on test support, or a source that imports it or imports a module
    /// `@testable`.
    public static func problems(_ modules: Set<String>, manifest: String, sources: URL) -> [String] {
        var problems: [String] = []
        for module in modules.sorted() {
            guard let declaration = declaration(of: module, inManifest: manifest) else {
                problems.append("\(module) is not a target of the manifest"); continue
            }
            for support in testSupport.sorted() where declaration.contains("\"\(support)\"") {
                problems.append("\(module) depends on \(support)")
            }
            let folder = sources.appendingPathComponent(module)
            let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)?
                .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" } ?? []
            for file in files {
                let text = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
                for support in testSupport.sorted() where text.contains("import \(support)") {
                    problems.append("\(module)/\(file.lastPathComponent) imports \(support)")
                }
                if text.contains("@testable import") { problems.append("\(module)/\(file.lastPathComponent) imports @testable") }
            }
        }
        return problems
    }
}
