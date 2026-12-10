import HouseStyle
import CompositionFixtures
import Foundation
import XCTest

/// Outside the kernel's inputs and the Plugins window, no code asks whether a plugin is on: what a window shows comes
/// from what the plugin's running node contributes or offers, or from where the kernel places it. This scan fails on
/// any read of a saved plugin choice anywhere else in RelayBar's sources, the reader's included.
final class PluginChoiceReadsTests: XCTestCase {
    private let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("Sources")

    /// A read of a saved plugin choice: the choices' own answer, called or handed on as a function, the app's or the
    /// composer's, or the reader's copy.
    private let choiceRead = try! NSRegularExpression(pattern: #"[Cc]hoices\.isEnabled\b|plugins\.isEnabled\b|"#
        + #"isEnabled\((Relay|Reader|Preview)Plugins|\.overrides\[|composer\.isEnabled\(|isPluginEnabled\(|"#
        + #"\$pluginChoices|\.enabled\(\s*[A-Za-z.]*([Pp]lugin|PaperAppearance)"#)

    /// Where a choice is read on purpose, as a file and the exact declaration, `Type.member`, whose extent the scan finds
    /// by its braces: the trees that place each plugin's nodes from its choice, and the Plugins window's composer.
    private let kernelInputs: Set<String> = [
        "RelayBar/RelayBarComposition.swift:RelayBarComposition.tree",
        "RelayBar/RelayBarComposition.swift:RelayBarComposition.makePluginComposer",
        "RelayBar/RelayBarComposition.swift:RelayBarComposition.isPluginEnabled",
        "ReaderKit/Services/ReaderComposition.swift:ReaderComposition.tree",
        "ReaderKit/Services/ReaderComposition.swift:ReaderComposition.mediaNodes",
    ]

    /// Reads kept until a later step of the plan; must end empty.
    private let notYet: Set<String> = []

    func testNoCodeOutsideTheKernelAndThePluginsWindowReadsASavedPluginChoice() throws {
        let files = try XCTUnwrap(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
            .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
        XCTAssertGreaterThan(files.count, 100)
        var reads: [String] = [], used: Set<String> = []
        for file in files {
            let relative = file.path.replacingOccurrences(of: sources.path + "/", with: "")
            let text = try String(contentsOf: file, encoding: .utf8)
            for hit in PluginNameScan.places(of: choiceRead, swift: text, file: relative) {
                if kernelInputs.contains(hit.place) || notYet.contains(hit.place) { used.insert(hit.place); continue }
                reads.append(hit.description)
            }
        }
        XCTAssertEqual(reads, [], "Saved plugin choices read outside the kernel")
        XCTAssertEqual(kernelInputs.subtracting(used).sorted(), [], "allowed but no longer read")
        XCTAssertTrue(notYet.isEmpty)
    }

    /// The scan finds a read where one is written, so an empty result means none, not a pattern that matches nothing.
    func testTheChoiceScanFindsTheReadsItLooksFor() {
        for sample in ["return pluginChoices.isEnabled(plugin) && enabled", "chosen.plugins.isEnabled(RelayPlugins.recovery)",
                       "previews.$pluginChoices.map { $0 }",
                       "list.place(.site(Root.self), enabled: chosen.plugins.isEnabled)", "app.isPluginEnabled(ReaderPlugins.comments)",
                       "document.isEnabled(ReaderPlugins.comments)", "x.enabled(PaperAppearance.plugin, host: h)"] {
            XCTAssertNotNil(choiceRead.firstMatch(in: sample, range: NSRange(sample.startIndex..., in: sample)), sample)
        }
        let action = "}.disabled(!item.action.isEnabled(context))"
        XCTAssertNil(choiceRead.firstMatch(in: action, range: NSRange(action.startIndex..., in: action)))
    }
}
