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
        group: "Network"
    )

    /// Website Labels, with the id the mobile app gives it. A choice saved under its former id is read as this one.
    static let services = PreviewPlugins.websiteLabels

    /// The palette's form, for the popover, the windows and the reader's documents.
    static let paperAppearance = PaperAppearance.plugin

    static let promptSearch = ReaderPlugins.promptSearch
    static let comments = ReaderPlugins.comments
    static let notebook = ReaderPlugins.notebook
    static let table = ReaderPlugins.table
    static let moreImages = ReaderPlugins.moreImages

    static let all = [recovery, services, paperAppearance, moreImages, notebook, table, promptSearch, comments]
}

/// The Plugins window. It hosts the shared composer and stays until the app stops.
@MainActor
final class RelayPluginsWindowController {
    let window: NSWindow

    /// `makeWindow` is the app shell's, so a test's Plugins window stays off screen.
    init(composer: PluginComposer, makeWindow: @MainActor (NSRect, NSWindow.StyleMask) -> NSWindow) {
        window = makeWindow(NSRect(x: 0, y: 0, width: 1_180, height: 720), [.titled, .closable, .miniaturizable, .resizable])
        window.title = "Plugins"
        window.contentMinSize = NSSize(width: 900, height: 540)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: PluginComposerView(composer: composer))
        window.center()
        window.setFrameAutosaveName("RelayBarPlugins")
    }

    func show() {
        ScreenEffects.bringForward(window)
        ScreenEffects.activate()
    }

    func close() {
        window.close()
    }
}
