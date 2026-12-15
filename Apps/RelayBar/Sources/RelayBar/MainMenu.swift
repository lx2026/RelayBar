import AppKit
import ReaderKit
import ReaderViews

/// RelayBar's menu bar while the reader's window is open: the app menu with Services, the reader's File, Edit, View and Media
/// menus, and the standard Window and Help menus. RelayBar runs in the menu bar only otherwise, so it has no menu bar
/// of its own before this.
///
/// The menu is built with AppKit and installed as the app's main menu when the reader opens; `MainMenuKeeper` puts it
/// back whenever anything else sets one, so the reader's key equivalents always work.
@MainActor
final class RelayBarMainMenu: NSObject {
    /// The menu bar's titles in order, as `--check-interface` expects them.
    #if DEBUG
    static let expectedTitles = ["RelayBar", "File", "Edit", "View", "Media", "Verification", "Window", "Help"]
    #else
    static let expectedTitles = ["RelayBar", "File", "Edit", "View", "Media", "Window", "Help"]
    #endif
    let menu = NSMenu(title: "Main Menu")
    let windows = NSMenu(title: "Window")
    /// AppKit fills these once they are the app's Services and Help menus: Services with what other apps offer, Help
    /// with the search field that finds menu items.
    let services = NSMenu(title: "Services")
    let help = NSMenu(title: "Help")
    /// The app menu, its Services item and its items as built; `MainMenuKeeper` puts them back if anything replaces
    /// them, so RelayBar ▸ Services is always the menu AppKit fills.
    let appMenu = NSMenu(title: "RelayBar")
    let servicesItem = NSMenuItem(title: "Services", action: nil, keyEquivalent: "")
    private(set) var appItems: [NSMenuItem] = []
    /// The menu bar's own items, in order, as built, with the submenu each holds; `MainMenuKeeper` puts them back if
    /// anything replaces them.
    private(set) var tops: [NSMenuItem] = []
    private(set) var submenus: [NSMenu?] = []
    private let about: @MainActor () -> Void
    private let settings: @MainActor () -> Void
    private let plugins: @MainActor () -> Void
    private let quit: @MainActor () -> Void

    let isScreenMenu: Bool

    init(reader: ReaderMenus?, about: @escaping @MainActor () -> Void, settings: @escaping @MainActor () -> Void,
         plugins: @escaping @MainActor () -> Void, quit: @escaping @MainActor () -> Void) {
        isScreenMenu = reader == nil
        self.about = about; self.settings = settings; self.plugins = plugins; self.quit = quit
        super.init()
        let app = appMenu
        app.addItem(item("About RelayBar", #selector(showAbout(_:))))
        app.addItem(.separator())
        app.addItem(item("Settings…", #selector(showSettings(_:)), ","))
        app.addItem(item("Plugins…", #selector(showPlugins(_:))))
        app.addItem(.separator())
        servicesItem.submenu = services
        app.addItem(servicesItem)
        app.addItem(.separator())
        app.addItem(standard(.hide, "Hide RelayBar", "h"))
        app.addItem(standard(.hideOthers, "Hide Others", "h", [.command, .option]))
        app.addItem(standard(.showAll, "Show All", ""))
        app.addItem(.separator())
        app.addItem(item("Quit RelayBar", #selector(quitRelayBar(_:)), "q"))
        appItems = app.items
        add(app, title: "RelayBar")
        if let reader {
            for top in reader.menus() { menu.addItem(top) }
        } else {
            let file = NSMenu(title: "File")
            file.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
            add(file, title: "File")
            let edit = NSMenu(title: "Edit")
            for (title, selector, key) in [
                ("Undo", "undo:", "z"), ("Redo", "redo:", "Z"), ("Cut", "cut:", "x"),
                ("Copy", "copy:", "c"), ("Paste", "paste:", "v"), ("Select All", "selectAll:", "a")
            ] {
                edit.addItem(withTitle: title, action: NSSelectorFromString(selector), keyEquivalent: key)
            }
            add(edit, title: "Edit")
        }
        windows.addItem(standard(.minimize, "Minimize", "m"))
        windows.addItem(standard(.zoom, "Zoom", ""))
        windows.addItem(.separator())
        windows.addItem(standard(.bringAllToFront, "Bring All to Front", ""))
        add(windows, title: "Window")
        add(help, title: "Help")
        tops = menu.items
        submenus = tops.map(\.submenu)
    }

    private func add(_ submenu: NSMenu, title: String) {
        let top = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        top.submenu = submenu
        menu.addItem(top)
    }

    private func item(_ title: String, _ action: Selector, _ key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        return item
    }

    private func standard(_ item: ScreenEffects.StandardItem, _ title: String, _ key: String,
                          _ modifiers: NSEvent.ModifierFlags = .command) -> NSMenuItem {
        ScreenEffects.standardItem(item, title: title, key: key, modifiers: modifiers)
    }

    @objc func showAbout(_ sender: Any?) { about() }
    @objc func showSettings(_ sender: Any?) { settings() }
    @objc func showPlugins(_ sender: Any?) { plugins() }
    @objc func quitRelayBar(_ sender: Any?) { quit() }
}
