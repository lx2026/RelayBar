import Foundation
import Testing

/// Outside the kernel's inputs and the Plugins screen, no code asks whether a plugin is on: what a screen shows comes
/// from what the plugin's running node contributes or offers. This scan fails on any read of a saved plugin choice
/// anywhere else in the app's sources.
private let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
  .deletingLastPathComponent().appending(path: "Sources")

/// A read of a saved plugin choice: the document's own accessors, the per-host overrides, or the composer's answer.
private let choiceRead = try! NSRegularExpression(
  pattern: #"\.enabled\(\s*[A-Za-z.]*(?:[Pp]lugin|PaperAppearance)|plugins\.isEnabled\(|hostPlugins|\.overrides\[|composer\.isEnabled\("#)

/// Where a choice is read on purpose: the document that saves the choices, and the tree and composer that turn them
/// into placements. The Plugins screen asks the composer, which answers from these. Each entry is a file and the declaration a read sits in.
private let kernelInputs: Set<String> = [
  // The document that saves the choices: its stored choices, the per-host choice the tree reads, setting it,
  // forgetting a host, and its coding.
  "MobileCore/Stores.swift:Preferences",
  "MobileCore/Stores.swift:enabled",
  "MobileCore/Stores.swift:set",
  "MobileCore/Stores.swift:forget",
  "MobileCore/Stores.swift:CodingKeys",
  "MobileCore/Stores.swift:init",
  // The tree function places each plugin's nodes from its choice.
  "MobileCore/CompositionTree.swift:tree",
  // The Plugins screen's composer reads and writes the choices.
  "MobileCore/CompositionTree.swift:composer",
  // The tree is planned again when the choices change.
  "MobileCore/CompositionTree.swift:init",
]

/// Reads kept until a later step of the plan; must end empty.
private let notYet: Set<String> = []

/// The declaration a line sits in: the nearest earlier line, indented less, that declares a function, an initialiser,
/// a lazy property or a type.
private func enclosing(_ lines: [Substring], _ index: Int) -> String {
  func indent(_ line: Substring) -> Int { line.prefix { $0 == " " }.count }
  let depth = indent(lines[index])
  for line in lines[..<index].reversed() where indent(line) < depth && !line.trimmingCharacters(in: .whitespaces).isEmpty {
    let text = String(line)
    for pattern in [#"func\s+(\w+)"#, #"lazy var\s+(\w+)"#, #"\b(init)\("#, #"\b(?:struct|enum|class|extension)\s+(\w+)"#] {
      if let match = text.range(of: pattern, options: .regularExpression) {
        let found = String(text[match])
        return found.replacingOccurrences(of: #"^(func|lazy var|struct|enum|class|extension)\s+|\($"#, with: "",
                                          options: .regularExpression)
      }
    }
  }
  return ""
}

@Test func noCodeOutsideTheKernelAndThePluginsScreenReadsASavedPluginChoice() throws {
  let files = try #require(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
    .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
  #expect(files.count > 30)
  var reads: [String] = []
  for file in files {
    let relative = file.path.replacingOccurrences(of: sources.path + "/", with: "")
    let text = try String(contentsOf: file, encoding: .utf8)
    let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
    for (index, line) in lines.enumerated() {
      let string = String(line)
      guard !string.trimmingCharacters(in: .whitespaces).hasPrefix("//"),
        choiceRead.firstMatch(in: string, range: NSRange(string.startIndex..., in: string)) != nil
      else { continue }
      let place = relative + ":" + enclosing(lines, index)
      if kernelInputs.contains(place) || notYet.contains(place) { continue }
      reads.append("\(relative):\(index + 1) in \(enclosing(lines, index)): \(string.trimmingCharacters(in: .whitespaces))")
    }
  }
  #expect(reads.isEmpty, "Saved plugin choices read outside the kernel:\n\(reads.joined(separator: "\n"))")
  #expect(notYet.isEmpty)
}

/// The scan finds a read where one is written, so an empty result means none, not a pattern that matches nothing.
@Test func theChoiceScanFindsTheReadsItLooksFor() {
  for sample in [
    "if prefs.value.enabled(tablePlugin, host: id) {", "choices.plugins.isEnabled(notebookPlugin)",
    "let local = profiles.value.hostPlugins?[id]", "x.enabled(PaperAppearance.plugin, host: h)",
    "core.composer.isEnabled(plugin)",
  ] {
    #expect(choiceRead.firstMatch(in: sample, range: NSRange(sample.startIndex..., in: sample)) != nil, "\(sample)")
  }
  let action = "}.disabled(!item.action.isEnabled(context))"
  #expect(choiceRead.firstMatch(in: action, range: NSRange(action.startIndex..., in: action)) == nil)
}
