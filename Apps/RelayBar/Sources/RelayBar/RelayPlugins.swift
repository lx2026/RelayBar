import PreviewSupport
import AppKit
import Composition
import CompositionUI
import ReaderKit
import HouseStyle
import SwiftUI

/// The one plugin catalog: the optional features a person can switch in the Plugins window, RelayBar's and the
/// reader's. The choices are kept with RelayBar's preferences.
enum RelayPlugins {
    static let recovery = PluginDescriptor(
        id: "recovery",
        title: "Reconnect on Wake",
        summary: "Retries waiting tunnels as soon as the Mac wakes or the network returns.",
        symbol: "arrow.clockwise.circle",
        isOnByDefault: true,
        features: ["recovery"]
    )

    static let services = PluginDescriptor(
        id: "services",
        title: PreviewPlugins.websiteTitle,
        summary: PreviewPlugins.websiteSummary,
        symbol: "tag",
        isOnByDefault: false,
        features: ["services"]
    )

    /// The palette's form, for the popover, the windows and the reader's documents. The palette is applied by the
    /// composition before the first window and after every change; the feature puts the plugin on the map.
    static let paperAppearance = PaperAppearance.plugin.mounted(features: ["paper-appearance"])

    /// The reader's plugins, with their features where the reader's subtree is mounted.
    static let promptSearch = mountedInReader(ReaderPlugins.promptSearch)
    static let comments = mountedInReader(ReaderPlugins.comments)
    static let notebook = mountedInReader(ReaderPlugins.notebook)
    static let table = mountedInReader(ReaderPlugins.table)
    static let moreImages = mountedInReader(ReaderPlugins.moreImages)

    static let all = [recovery, services, paperAppearance, moreImages, notebook, table, promptSearch, comments]

    private static func mountedInReader(_ plugin: PluginDescriptor) -> PluginDescriptor {
        let inReader = { (id: String) in "\(RelayBarComposition.readerID)/\(id)" }
        return plugin.mounted(features: plugin.features.map(inReader), reconfigures: plugin.reconfigures.map(inReader))
    }
}

/// The Plugins window. It hosts the shared composer and stays until the app stops.
@MainActor
final class RelayPluginsWindowController {
    let window: NSWindow

    init(composer: PluginComposer) {
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1_180, height: 720),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Plugins"
        window.contentMinSize = NSSize(width: 900, height: 540)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: PluginComposerView(composer: composer))
        window.center()
        window.setFrameAutosaveName("RelayBarPlugins")
    }

    func show() {
        window.makeKeyAndOrderFront(nil)
        NSApplication.shared.activateOverOtherApps()
    }

    func close() {
        window.close()
    }
}
