import Foundation
import XCTest

/// Outside the kernel's inputs and the Plugins window, no code asks whether a plugin is on: what a window shows comes
/// from what the plugin's running node contributes or offers, or from where the kernel places it. This scan fails on
/// any read of a saved plugin choice anywhere else in RelayBar's sources, the reader's included.
final class PluginChoiceReadsTests: XCTestCase {
    private let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("Sources")

    /// A read of a saved plugin choice: the choices' own answer, the app's or the composer's, or the reader's copy.
    private let choiceRead = try! NSRegularExpression(pattern: #"[Cc]hoices\.isEnabled\(|plugins\.isEnabled\(|"#
        + #"isEnabled\((Relay|Reader|Preview)Plugins|\.overrides\[|composer\.isEnabled\(|isPluginEnabled\(|"#
        + #"\$pluginChoices|\.enabled\(\s*[A-Za-z.]*([Pp]lugin|PaperAppearance)"#)

    /// Where a choice is read on purpose, as a file and the declaration a read sits in: the trees that place each
    /// plugin's nodes from its choice, and the Plugins window's composer.
    private let kernelInputs: Set<String> = [
        "RelayBar/RelayBarComposition.swift:tree",
        "RelayBar/RelayBarComposition.swift:makePluginComposer",
        "RelayBar/RelayBarComposition.swift:isPluginEnabled",
        "ReaderKit/Services/ReaderComposition.swift:tree",
        "ReaderKit/Services/ReaderComposition.swift:mediaNodes",
    ]

    /// Reads kept until a later step of the plan; must end empty.
    private let notYet: Set<String> = []

    /// The declaration a line sits in: its own, or the nearest earlier line, indented less, that declares a function,
    /// an initialiser or a lazy property.
    private func enclosing(_ lines: [Substring], _ index: Int) -> String {
        func indent(_ line: Substring) -> Int { line.prefix { $0 == " " }.count }
        func declared(_ line: Substring) -> String? {
            let text = String(line)
            for pattern in [#"func\s+(\w+)"#, #"lazy var\s+(\w+)"#, #"\b(init)\("#] {
                if let match = text.range(of: pattern, options: .regularExpression) {
                    return String(text[match]).replacingOccurrences(of: #"^(func|lazy var)\s+|\($"#, with: "",
                                                                     options: .regularExpression)
                }
            }
            return nil
        }
        if let own = declared(lines[index]) { return own }
        let depth = indent(lines[index])
        for line in lines[..<index].reversed()
        where indent(line) < depth && !line.trimmingCharacters(in: .whitespaces).isEmpty {
            if let name = declared(line) { return name }
        }
        return ""
    }

    func testNoCodeOutsideTheKernelAndThePluginsWindowReadsASavedPluginChoice() throws {
        let files = try XCTUnwrap(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
            .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
        XCTAssertGreaterThan(files.count, 100)
        var reads: [String] = []
        for file in files {
            let relative = file.path.replacingOccurrences(of: sources.path + "/", with: "")
            let lines = try String(contentsOf: file, encoding: .utf8).split(separator: "\n", omittingEmptySubsequences: false)
            for (index, line) in lines.enumerated() {
                let string = String(line), trimmed = string.trimmingCharacters(in: .whitespaces)
                guard !trimmed.hasPrefix("//"),
                      choiceRead.firstMatch(in: string, range: NSRange(string.startIndex..., in: string)) != nil else { continue }
                let place = relative + ":" + enclosing(lines, index)
                if kernelInputs.contains(place) || notYet.contains(place) { continue }
                reads.append("\(relative):\(index + 1) in \(enclosing(lines, index)): \(trimmed)")
            }
        }
        XCTAssertEqual(reads, [], "Saved plugin choices read outside the kernel")
        XCTAssertTrue(notYet.isEmpty)
    }

    /// The scan finds a read where one is written, so an empty result means none, not a pattern that matches nothing.
    func testTheChoiceScanFindsTheReadsItLooksFor() {
        for sample in ["return pluginChoices.isEnabled(plugin) && enabled", "chosen.plugins.isEnabled(RelayPlugins.recovery)",
                       "previews.$pluginChoices.map { $0 }", "app.isPluginEnabled(RelayPlugins.comments)",
                       "document.isEnabled(ReaderPlugins.comments)", "x.enabled(PaperAppearance.plugin, host: h)"] {
            XCTAssertNotNil(choiceRead.firstMatch(in: sample, range: NSRange(sample.startIndex..., in: sample)), sample)
        }
        let action = "}.disabled(!item.action.isEnabled(context))"
        XCTAssertNil(choiceRead.firstMatch(in: action, range: NSRange(action.startIndex..., in: action)))
    }
}
