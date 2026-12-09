import PreviewSupport
import AppKit
import Composition
import CompositionUI
import ReaderKit
import HouseStyle
import SwiftUI

/// The names of RelayBar's own plugins. Each is declared in its plugin's own file (`RelayBar/Plugins`); the app's one
/// list is `RelayBarComposition.plugins`.
enum RelayPlugins {}

/// The Plugins window. It hosts the Plugins screen both apps share, in its window layout, and stays until the app stops.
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
        window.contentView = NSHostingView(rootView: PluginsWorkspace(composer: composer, layout: .window))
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
