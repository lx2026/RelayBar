import Foundation
import ReaderCore
import XCTest
@testable import ReaderKit

/// No host, screen or menu names an action: outside the files that define actions, production code names one only
/// where a feature gives it, and never compares an action's id with a literal. A place runs what the actions declare.
final class ActionNamingTests: XCTestCase {
  func testNoProductionCodeOutsideTheActionsNamesAnAction() throws {
    let ids = Set(LibraryActions.reader.map(\.id))
    XCTAssertTrue(ids.isSuperset(of: ["open", "delete", "export", "find", "pin-and-next", "escape", "select-mode"]))
    let found = try ActionNaming.namings(of: ids, in: [Self.root.appendingPathComponent("Apps/RelayBar/Sources"),
                                                        Self.root.appendingPathComponent("Packages/AppComposition/Sources")])
    XCTAssertEqual(found, [], "production code names an action outside the files that define actions")
  }

  /// The repository's root, from this file's place in it.
  static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
}

/// The source scan, the same in both apps' tests.
enum ActionNaming {
  /// The files that define actions, where naming them is their job.
  static let definitions: Set<String> = ["BuiltInActions.swift", "LibraryActions.swift", "MobileActions.swift"]

  /// Each line, as `file:line text`, that names one of `ids` outside the definitions: a reference to one action of the
  /// action lists other than where a feature gives it (`.add(`), or an action id as a literal in a file that handles
  /// file actions. A broker's operation names (`"delete"`, `"archive"`) are not action ids and pass.
  static func namings(of ids: Set<String>, in folders: [URL]) throws -> [String] {
    let named = try NSRegularExpression(pattern: #"\b(BuiltInActions|LibraryActions|MobileActions)\.(\w+)"#)
    var found: [String] = []
    for folder in folders {
      let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)?.compactMap { $0 as? URL }
        .filter { $0.pathExtension == "swift" && !$0.path.contains("/.build/") } ?? []
      XCTAssertFalse(files.isEmpty, "no sources under \(folder.lastPathComponent)")
      for url in files where !definitions.contains(url.lastPathComponent) {
        let text = try String(contentsOf: url, encoding: .utf8)
        let handlesActions = text.range(of: #"\bFileAction(Contribution|Registry|Context|Host)\b|\bPlacedAction\b|\baction\.id\b"#,
                                        options: .regularExpression) != nil
        for (number, line) in text.components(separatedBy: "\n").enumerated() {
          let place = "\(url.lastPathComponent):\(number + 1) \(line.trimmingCharacters(in: .whitespaces))"
          let range = NSRange(line.startIndex..., in: line)
          for match in named.matches(in: line, range: range) {
            let member = (line as NSString).substring(with: match.range(at: 2))
            if !["all", "reader", "plugin"].contains(member) && !line.contains(".add(") { found.append(place) }
          }
          if handlesActions, ids.contains(where: { line.contains("\"\($0)\"") }) { found.append(place) }
        }
      }
    }
    return found
  }
}
