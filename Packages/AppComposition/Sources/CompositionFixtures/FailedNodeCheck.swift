import Composition
import CompositionUI
import Foundation

/// The check both apps run over every plugin of their list, with no list of its own: each node the plugin runs is
/// failed in turn, and what the Plugins screens report is compared with what the plugin's declarations state. In each
/// place where the node failed, an effect whose declaration needs that node is reported not working, blocked by it, and
/// every other effect the plugin declares there is still in effect; no other node of the plugin fails.
///
/// What the app does with the node failed, beyond the report, is a hand-written expectation in the plugin's own test
/// file (`ownTestFiles`), which each app's completeness test finds by the plugin's id.
public enum FailedNodeCheck {
    /// The node ids `plugin`'s report lists in any place, each as the plugin's file names it (the last part of the full
    /// id), once each, in the order first listed.
    public static func nodes(in report: PluginReport) -> [String] {
        var seen = Set<String>()
        return report.places.flatMap(\.nodes).map { localID($0.id) }.filter { seen.insert($0).inserted }
    }

    /// Where `report`, taken with `node` of `plugin` failed, differs from what `plugin`'s declarations state; empty when
    /// it says exactly what they do.
    public static func differences(_ report: PluginReport, of plugin: Plugin, failedNode node: String) -> [String] {
        let title = plugin.descriptor?.title ?? plugin.id
        var found: [String] = []
        let failing = Set(report.failing.map { localID($0.id) })
        if failing != [node] { found.append("\(title): failing nodes \(failing.sorted()), expected [\(node)]") }
        let needing = Set(plugin.declarations.filter { $0.needs == node }.map(\.text))
        for place in report.places where place.failing.contains(where: { localID($0.id) == node }) {
            let where_ = place.realm ?? "the app's root"
            let declared = Set(place.inEffect.map(\.text) + place.notWorking.map(\.effect.text))
            let blocked = Set(place.notWorking.map(\.effect.text))
            if blocked != declared.intersection(needing) {
                found.append("\(title) in \(where_): not working \(blocked.sorted()), expected \(declared.intersection(needing).sorted())")
            }
            if Set(place.inEffect.map(\.text)) != declared.subtracting(needing) {
                found.append("\(title) in \(where_): still in effect \(place.inEffect.map(\.text).sorted()), "
                    + "expected \(declared.subtracting(needing).sorted())")
            }
            for item in place.notWorking where localID(item.node.id) != node {
                found.append("\(title) in \(where_): “\(item.effect.text)” blocked by \(item.node.id), not \(node)")
            }
        }
        if !needing.isEmpty, !report.places.contains(where: { place in place.failing.contains { localID($0.id) == node } }) {
            found.append("\(title): \(node) is not reported failing in any place")
        }
        return found
    }

    /// The plugin ids a folder of a test target's own plugin test files is for: each Swift file in it is named by the
    /// id of the plugin whose hand-written expectations it holds (`comments.swift`, `more-images.swift`).
    public static func ownTestFiles(in folder: URL) -> Set<String> {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return Set(names.filter { $0.hasSuffix(".swift") }.map { String($0.dropLast(".swift".count)) })
    }

    static func localID(_ id: String) -> String { String(id.split(separator: "/").last ?? Substring(id)) }
}
