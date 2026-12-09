import ReaderCore
import PreviewSupport
import CompositionFixtures
import Foundation
import Testing

/// Outside the kernel's inputs and the Plugins screen, no code asks whether a plugin is on: what a screen shows comes
/// from what the plugin's running node contributes or offers. This scan fails on any read of a saved plugin choice
/// anywhere else in the app's sources.
private let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
  .deletingLastPathComponent().appending(path: "Sources")

/// A read of a saved plugin choice: the document's own accessors, the choices' answer called or handed on as a
/// function, the per-host overrides, or the composer's answer.
private let choiceRead = try! NSRegularExpression(
  pattern: #"\.enabled\(\s*[A-Za-z.]*(?:[Pp]lugin|PaperAppearance)|plugins\.isEnabled\b|hostPlugins|\.overrides\[|composer\.isEnabled\("#)

/// Where a choice is read on purpose: the document that saves the choices, property by property, and the tree and
/// composer that turn them into placements. The Plugins screen asks the composer, which answers from these. Each entry
/// is a file and the exact declaration, `Type.member`, whose extent the scan finds by its braces.
private let kernelInputs: Set<String> = [
  // The document that saves the choices: its stored choices, the per-host choice the tree reads, setting it,
  // forgetting a host, and its coding.
  "MobileCore/Stores.swift:Preferences.hostPlugins",
  "MobileCore/Stores.swift:Preferences.enabled",
  "MobileCore/Stores.swift:Preferences.set",
  "MobileCore/Stores.swift:Preferences.forget",
  "MobileCore/Stores.swift:Preferences.CodingKeys.hosts",
  "MobileCore/Stores.swift:Preferences.init",
  // The tree places each plugin's nodes from its choice, the host's or the app's.
  "MobileCore/CompositionTree.swift:MobileComposition.tree",
  // The Plugins screen's composer reads and writes the choices.
  "MobileCore/CompositionTree.swift:MobileComposition.composer",
  // The tree is planned again when the choices change.
  "MobileCore/CompositionTree.swift:MobileComposition.init",
]

/// Reads kept until a later step of the plan; must end empty.
private let notYet: Set<String> = []

@Test func noCodeOutsideTheKernelAndThePluginsScreenReadsASavedPluginChoice() throws {
  let files = try #require(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
    .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
  #expect(files.count > 30)
  var reads: [String] = []
  var used: Set<String> = []
  for file in files {
    let relative = file.path.replacingOccurrences(of: sources.path + "/", with: "")
    let text = try String(contentsOf: file, encoding: .utf8)
    for hit in PluginNameScan.places(of: choiceRead, swift: text, file: relative) {
      if kernelInputs.contains(hit.place) || notYet.contains(hit.place) { used.insert(hit.place); continue }
      reads.append(hit.description)
    }
  }
  #expect(reads.isEmpty, "Saved plugin choices read outside the kernel:\n\(reads.joined(separator: "\n"))")
  #expect(kernelInputs.subtracting(used).isEmpty, "Allowed but no longer read: \(kernelInputs.subtracting(used).sorted())")
  #expect(notYet.isEmpty)
}

/// A read written in a new property of the document is reported at that property, not allowed by the document's name.
@Test func aChoiceReadInANewPropertyOfTheDocumentIsReported() {
  let text = """
  package struct Preferences: Codable {
    package var plugins = PluginChoices()
    package func enabled(_ plugin: PluginDescriptor, host: UUID) -> Bool { plugins.isEnabled(plugin) }
  }
  extension Preferences {
    var savesData: Bool { plugins.isEnabled(dataSaverPlugin) }
  }
  """
  let places = PluginNameScan.places(of: choiceRead, swift: text, file: "MobileCore/Stores.swift").map(\.place)
  #expect(places == ["MobileCore/Stores.swift:Preferences.enabled", "MobileCore/Stores.swift:Preferences.savesData"])
  #expect(!kernelInputs.contains("MobileCore/Stores.swift:Preferences.savesData"))
}

/// The scan finds a read where one is written, so an empty result means none, not a pattern that matches nothing.
@Test func theChoiceScanFindsTheReadsItLooksFor() {
  for sample in [
    "if prefs.value.enabled(PreviewPlugins.table, host: id) {", "choices.plugins.isEnabled(PreviewPlugins.notebook)",
    "let local = profiles.value.hostPlugins?[id]", "x.enabled(PaperAppearance.plugin, host: h)",
    "core.composer.isEnabled(plugin)", "plugins.place(.site(AppRoot.self), enabled: choices.plugins.isEnabled)",
  ] {
    #expect(choiceRead.firstMatch(in: sample, range: NSRange(sample.startIndex..., in: sample)) != nil, "\(sample)")
  }
  let action = "}.disabled(!item.action.isEnabled(context))"
  #expect(choiceRead.firstMatch(in: action, range: NSRange(action.startIndex..., in: action)) == nil)
}
