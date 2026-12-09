import Foundation
import ReaderCore
import Testing

@testable import MobileCore

/// No host, screen or menu names an action: outside the files that define actions, production code names one only
/// where a feature gives it, and never compares an action's id with a literal. A place runs what the actions declare.
@Test func noProductionCodeOutsideTheActionsNamesAnAction() throws {
  let actions = BuiltInActions.all + MobileActions.reader
    + [MobileActions.follow, MobileActions.pinPlace, MobileActions.movePlaceUp, MobileActions.movePlaceDown]
  let ids = Set(actions.map(\.id))
  #expect(ids.isSuperset(of: ["open", "delete", "pin-place", "open-companion", "move-place-up", "follow"]))
  let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
  let named = try NSRegularExpression(pattern: #"\b(BuiltInActions|LibraryActions|MobileActions)\.(\w+)"#)
  var found: [String] = []
  for folder in ["Apps/RelayBarMobile/Sources", "Packages/AppComposition/Sources"].map(root.appendingPathComponent) {
    let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)?.compactMap { $0 as? URL }
      .filter { $0.pathExtension == "swift" && !$0.path.contains("/.build/") } ?? []
    #expect(!files.isEmpty)
    for url in files where !["BuiltInActions.swift", "LibraryActions.swift", "MobileActions.swift"].contains(url.lastPathComponent) {
      let text = try String(contentsOf: url, encoding: .utf8)
      // A broker's operation names ("delete", "archive") are not action ids and pass.
      let handlesActions = text.range(of: #"\bFileAction(Contribution|Registry|Context|Host)\b|\bPlacedAction\b|\baction\.id\b"#,
                                      options: .regularExpression) != nil
      for (number, line) in text.components(separatedBy: "\n").enumerated() {
        let place = "\(url.lastPathComponent):\(number + 1) \(line.trimmingCharacters(in: .whitespaces))"
        for match in named.matches(in: line, range: NSRange(line.startIndex..., in: line)) {
          let member = (line as NSString).substring(with: match.range(at: 2))
          if !["all", "reader", "plugin"].contains(member) && !line.contains(".add(") { found.append(place) }
        }
        if handlesActions, ids.contains(where: { line.contains("\"\($0)\"") }) { found.append(place) }
      }
    }
  }
  #expect(found == [], "production code names an action outside the files that define actions")
}
