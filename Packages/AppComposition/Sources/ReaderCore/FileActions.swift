import Composition
import Foundation

/// A menu of an app's menu bar, named by what it holds, in menu bar order. An app without a menu bar draws none.
public enum AppMenu: String, Sendable, CaseIterable { case file, edit, view, media, verification }

/// Where an action is drawn, named by its role. A plugin lists its placements once; each app maps every role to its
/// own surface in one place (RelayBar's `LibraryActionHost`, mobile's `MobileActionHost`), and an app without a
/// surface for a role draws nothing there. Each surface an app draws is one role and nothing else. Which roles each
/// app draws is `AppSurfaces`, and each role below says where each app draws it; a placement at a role an app does not
/// draw is never shown there, as written here, and never dropped otherwise.
///
/// `order` means one thing in every role and both apps: lower comes first among the items of the role, and two items
/// of one order keep the order their actions were given in; in a menu bar menu `group` comes before it. A row's menu
/// also lists the row's `.primary` action, set apart from the ordered items: the Mac lists it first and mobile last,
/// as each always has.
public enum FileActionPlacement: Hashable, Sendable {
    /// A menu of the app's menu bar; a separator falls between groups. RelayBar: its menu bar. Mobile: none, as it has
    /// no menu bar; what it would carry is placed in the viewer's menu too.
    case appMenu(AppMenu, group: Int, order: Int)
    /// What choosing a file or a folder runs: a tap on its row on mobile; on the Mac a double click on its row or its
    /// tile, or Return on its tile. The first action that shows for the target takes it, and a row's menu lists it.
    /// Both apps.
    case primary
    /// A file's or a folder's own menu: a row's right-click or context menu and its accessibility actions. Both apps:
    /// RelayBar's tree rows and tiles, mobile's folder rows.
    case rowMenu(order: Int, separatorBefore: Bool)
    /// Buttons on a file's or a folder's row itself, after its name. Mobile only: RelayBar's tree rows carry no buttons.
    case rowBar(order: Int)
    /// The menu for the whole list of files, such as the Mac's library menu. RelayBar only: mobile's folder screen has
    /// no menu for the whole list.
    case listMenu(order: Int, separatorBefore: Bool)
    /// A pinned place's own menu. Mobile only: RelayBar lists no pinned places.
    case placeMenu(order: Int)
    /// The bar of buttons for the file on show or the files chosen. Both apps.
    case viewerBar(order: Int)
    /// The buttons for the folder on show, such as mobile's folder header and the Go page's folder. Mobile only:
    /// RelayBar's folder is its tree, with no header of buttons.
    case folderBar(order: Int)
    /// The bar's end, after the viewer's menu. Mobile only: RelayBar's bar ends with its More menu.
    case viewerBarEnd(order: Int)
    /// The viewer's More menu. Both apps. An item here draws its action's shortcut where the app draws shortcuts in
    /// it (`AppSurfaces.drawsShortcuts`) and the shortcut reaches it (`ShortcutReach`).
    case viewerMenu(order: Int, separatorBefore: Bool)
    /// Previous and Next through the folder, either side of the file's position. Both apps.
    case navigation(order: Int)
    /// While files are being chosen: Select or Done, and the file's own check. RelayBar only: mobile chooses no files.
    case choosing(order: Int)
    /// The find bar over a document. Both apps.
    case findBar(order: Int)
    /// What the viewer offers instead when it cannot show a file, such as opening it elsewhere. RelayBar only: mobile's
    /// reader says why it cannot show a file and offers nothing to run.
    case unavailable(order: Int)
    /// What a folder that cannot be listed offers instead, such as Unpin; the app goes back once it runs. Mobile only:
    /// RelayBar's tree marks such a folder in place.
    case folderUnavailable(order: Int)
    /// A key of the action's `keys` at its place. Never listed in `placements`: it is the placement a key's context has.
    /// Each app takes keys at the places it has (`AppSurfaces.keyPlaces`).
    case key(KeyPlace)

    /// The role, with its order and its menu set aside.
    public enum Role: Hashable, Sendable {
        case appMenu, primary, rowMenu, rowBar, listMenu, placeMenu, viewerBar, folderBar, viewerBarEnd, viewerMenu, navigation,
             choosing, findBar, unavailable, folderUnavailable, key

        /// Whether its surface is a button drawn by its symbol alone, so an action placed there needs one.
        public var needsSymbol: Bool {
            switch self {
            case .rowBar, .viewerBar, .folderBar, .viewerBarEnd, .navigation, .findBar: true
            default: false
            }
        }
    }

    public var role: Role {
        switch self {
        case .appMenu: .appMenu
        case .primary: .primary
        case .rowMenu: .rowMenu
        case .rowBar: .rowBar
        case .listMenu: .listMenu
        case .placeMenu: .placeMenu
        case .viewerBar: .viewerBar
        case .folderBar: .folderBar
        case .viewerBarEnd: .viewerBarEnd
        case .viewerMenu: .viewerMenu
        case .navigation: .navigation
        case .choosing: .choosing
        case .findBar: .findBar
        case .unavailable: .unavailable
        case .folderUnavailable: .folderUnavailable
        case .key: .key
        }
    }

    /// The order within its place; nil for a place with one item at a time.
    public var order: Int? {
        switch self {
        case .appMenu(_, _, let order), .rowMenu(let order, _), .rowBar(let order), .listMenu(let order, _), .placeMenu(let order),
             .viewerBar(let order), .folderBar(let order), .viewerBarEnd(let order), .viewerMenu(let order, _),
             .navigation(let order), .choosing(let order), .findBar(let order), .unavailable(let order),
             .folderUnavailable(let order): order
        case .primary, .key: nil
        }
    }

    /// The group within a menu; 0 elsewhere.
    public var group: Int { if case .appMenu(_, let group, _) = self { group } else { 0 } }

    /// Whether a separator comes before the item where it is drawn.
    public var separatorBefore: Bool {
        switch self {
        case .rowMenu(_, let separator), .listMenu(_, let separator), .viewerMenu(_, let separator): separator
        default: false
        }
    }

    /// The same place with its order set aside, so items of one place can be found and sorted together.
    public var place: String {
        switch self {
        case .appMenu(let menu, _, _): "appMenu.\(menu.rawValue)"
        case .key(let place): "key.\(place)"
        default: "\(role)"
        }
    }

    /// True for a place of the menu bar.
    public var isAppMenu: Bool { role == .appMenu }
}

public struct KeyModifiers: OptionSet, Hashable, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
    public static let command = Self(rawValue: 1 << 0)
    public static let shift = Self(rawValue: 1 << 1)
    public static let option = Self(rawValue: 1 << 2)
    public static let control = Self(rawValue: 1 << 3)
}

/// A key, the same in both apps; each app translates it to its own events.
public enum Key: Hashable, Sendable {
    /// A letter, digit or punctuation key, by its unshifted character in lower case, such as "f" or "[".
    case character(Character)
    case space, `return`, escape, delete, forwardDelete, up, down, left, right
}

public extension Key {
    /// The character keys either app can tell apart, by their unshifted character on an ANSI keyboard: what a
    /// `.character` key may be. Another character is refused, as no app could take it.
    static let characters: [Character] = Array("abcdefghijklmnopqrstuvwxyz0123456789`-=[]\\;',./")
    /// Every key an action may name.
    static let all: [Key] = characters.map(Key.character) + [.space, .return, .escape, .delete, .forwardDelete, .up, .down, .left, .right]
    /// Whether an app can take it.
    var isTakeable: Bool { if case .character(let character) = self { Self.characters.contains(character) } else { true } }
}

public extension KeyModifiers {
    /// Every set of modifiers, the empty one first.
    static let every: [KeyModifiers] = (0..<16).map { KeyModifiers(rawValue: $0) }
}

/// Where a shortcut reaches besides the menu bar.
public enum ShortcutReach: Hashable, Sendable {
    /// Wherever the app has a keyboard and a file in focus: the plain rule, and every plugin's.
    case everywhere
    /// Only a menu bar item takes it and draws it: an app without a menu bar neither takes nor draws it. A property of
    /// the app's own actions alone, whose shortcut never reached further, as Export's ⇧⌘E and Add Comment's ⌥⌘M on
    /// iPad: a switchable plugin that declares it is refused (`FileActionContribution.refusalFromAPlugin`), as its
    /// shortcut would claim a key and never act where there is no menu bar.
    case appMenu
}

/// A key with its modifiers, such as ⌘F: a menu item's or a button's key equivalent, and where it reaches.
public struct KeyShortcut: Hashable, Sendable {
    public let key: Key
    public let modifiers: KeyModifiers
    public let reach: ShortcutReach
    public init(_ key: Key, modifiers: KeyModifiers = [], reach: ShortcutReach = .everywhere) {
        self.key = key; self.modifiers = modifiers; self.reach = reach
    }
    /// A character key, such as `KeyShortcut("f", modifiers: .command)`.
    public init(_ character: Character, modifiers: KeyModifiers = [], reach: ShortcutReach = .everywhere) {
        self.init(.character(character), modifiers: modifiers, reach: reach)
    }
    /// Whether a press of `key` with exactly `modifiers` is this shortcut, wherever it reaches.
    public func isPressed(_ key: Key, _ modifiers: KeyModifiers) -> Bool { self.key == key && self.modifiers == modifiers }
}

/// Where a key acts. Each app decides which of its views are each place, and takes keys only at the places it has
/// (`AppSurfaces.keyPlaces`): RelayBar has every place; mobile has the viewer and the document, in its reader on iPad
/// with a keyboard. A key at a place an app does not have claims there all the same, so a plugin gets the same answer
/// in both apps.
public enum KeyPlace: Hashable, Sendable {
    /// The window, whatever has the focus, unless text is being typed. RelayBar only: its one window holds the tree, the
    /// grid and the viewer together, and the window's key acts on the tile or the file on show. Mobile shows these as
    /// separate screens, and only the reader has a file in focus, where the viewer's and the document's keys act.
    case window
    /// The viewer with the focus, by an unmodified key. RelayBar: the stage. Mobile: the reader showing an image or a
    /// video.
    case viewer
    /// The document on show, by a key with modifiers, unless text is being typed. RelayBar: wherever the focus is but a
    /// web page or text. Mobile: the reader showing a page or a PDF.
    case document
    /// The list of files with the focus, for its selected row, such as the Mac's sidebar tree. RelayBar only: mobile's
    /// folder rows are buttons that take no keyboard focus the app could read, so no row is in focus there.
    case fileList
    /// The grid of files with the focus, for its current tile. RelayBar only: mobile has no grid of files.
    case fileGrid
    /// An unmodified key nothing with the focus took, such as Escape reaching the window. RelayBar only: mobile hands
    /// a key nothing took to the system.
    case unhandled
}

/// When a key acts, besides its key and modifiers.
public struct KeyConditions: OptionSet, Hashable, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
    /// Only while the viewer shows a file, not the contact sheet.
    public static let viewing = Self(rawValue: 1 << 0)
    /// Only while files are being chosen.
    public static let selecting = Self(rawValue: 1 << 1)
    /// Only on a file, not a folder.
    public static let onFile = Self(rawValue: 1 << 2)
    /// Only while no files are being chosen.
    public static let notSelecting = Self(rawValue: 1 << 3)
}

/// Where on a screen a key press can land, as each app's key handling hands it on.
public enum PressRegion: String, CaseIterable, Sendable {
    /// The viewer has the focus.
    case viewer
    /// A document's own view has the focus, such as a web page.
    case document
    /// The list of files has the focus.
    case fileList
    /// The grid of files has the focus.
    case fileGrid
    /// Text is being typed.
    case typing
    /// Anything else has the focus.
    case elsewhere
}

public extension KeyPlace {
    /// Where a press can land for a key at this place to answer it. The window takes its keys before the focused view,
    /// except in the list of files, a document's own view or while text is typed; the document's keys reach past
    /// everything but typing; a key nothing took can come from anywhere.
    var regions: [PressRegion] {
        switch self {
        case .window: [.viewer, .fileGrid, .elsewhere]
        case .viewer: [.viewer]
        case .document: [.viewer, .document, .fileList, .fileGrid, .elsewhere]
        case .fileList: [.fileList]
        case .fileGrid: [.fileGrid]
        case .unhandled: PressRegion.allCases
        }
    }
}

/// Which roles and places each app draws and takes, as each role and place says, in one table both apps' tests read.
public struct AppSurfaces: Sendable {
    /// The roles the app draws; a placement at another role is not shown in it.
    public let roles: Set<FileActionPlacement.Role>
    /// The places the app takes keys at.
    public let keyPlaces: Set<KeyPlace>
    /// The roles whose items draw their action's shortcut beside them, where it reaches (`ShortcutReach`).
    public let drawsShortcuts: Set<FileActionPlacement.Role>
    /// The roles whose items take their action's shortcut themselves, so the screen does not: RelayBar's menu bar;
    /// mobile's More and find bar. A shortcut no such item takes is the screen's (`FileActionRegistry.screenShortcuts`).
    public let takesShortcuts: Set<FileActionPlacement.Role>

    public static let relayBar = AppSurfaces(
        roles: [.appMenu, .primary, .rowMenu, .listMenu, .viewerBar, .viewerMenu, .navigation, .choosing, .findBar, .unavailable, .key],
        keyPlaces: [.window, .viewer, .document, .fileList, .fileGrid, .unhandled],
        drawsShortcuts: [.appMenu, .viewerMenu], takesShortcuts: [.appMenu])
    public static let mobile = AppSurfaces(
        roles: [.primary, .rowMenu, .rowBar, .placeMenu, .viewerBar, .folderBar, .viewerBarEnd, .viewerMenu, .navigation, .findBar,
                .folderUnavailable, .key],
        keyPlaces: [.viewer, .document],
        drawsShortcuts: [.viewerMenu, .findBar], takesShortcuts: [.viewerMenu, .findBar])

    /// The shortcut an item at `placement` draws beside it, if any.
    public func drawnShortcut(_ action: FileActionContribution, at placement: FileActionPlacement) -> KeyShortcut? {
        guard let shortcut = action.shortcut, drawsShortcuts.contains(placement.role) else { return nil }
        return shortcut.reach == .everywhere || placement.role == .appMenu ? shortcut : nil
    }

    /// Whether an item at `placement` takes its action's shortcut, so the screen leaves it to the item.
    public func takesShortcut(_ placement: FileActionPlacement) -> Bool { takesShortcuts.contains(placement.role) }
}

/// One part of a screen in one state, where a press is answered.
struct PressCell: CustomStringConvertible {
    let region: PressRegion
    let viewing: Bool, selecting: Bool, onFile: Bool
    var description: String {
        "\(region.rawValue) viewing=\(viewing) selecting=\(selecting) onFile=\(onFile)"
    }
    /// Every cell of `regions` in a state `conditions` allow.
    static func cells(_ regions: [PressRegion], _ conditions: KeyConditions) -> [PressCell] {
        var cells: [PressCell] = []
        for region in regions {
            for viewing in [false, true] where viewing || !conditions.contains(.viewing) {
                for selecting in [false, true] where (selecting || !conditions.contains(.selecting))
                    && (!selecting || !conditions.contains(.notSelecting)) {
                    for onFile in [false, true] where onFile || !conditions.contains(.onFile) {
                        cells.append(PressCell(region: region, viewing: viewing, selecting: selecting, onFile: onFile))
                    }
                }
            }
        }
        return cells
    }
}

/// A key an action takes at a place, and when.
public struct ActionKey: Hashable, Sendable {
    public let key: Key
    public let modifiers: KeyModifiers
    public let place: KeyPlace
    public let conditions: KeyConditions
    public init(_ key: Key, modifiers: KeyModifiers = [], at place: KeyPlace, when conditions: KeyConditions = []) {
        self.key = key; self.modifiers = modifiers; self.place = place; self.conditions = conditions
    }
    public init(_ character: Character, modifiers: KeyModifiers = [], at place: KeyPlace, when conditions: KeyConditions = []) {
        self.init(.character(character), modifiers: modifiers, at: place, when: conditions)
    }
}

/// A state of the app that the host answers for a placement, such as whether a library's files are in view.
public struct ActionCondition: Hashable, Sendable {
    public let name: String
    public init(_ name: String) { self.name = name }
    /// The files of a library are in view: not while a start page covers them.
    public static let filesInView = Self("files in view")
    /// The app has no menu bar, so the viewer's menu carries what a menu bar would.
    public static let noAppMenu = Self("no app menu")
}

/// A condition an action asks of the host, at some roles or all, and what it is where the condition does not hold.
public struct ActionRequirement: Hashable, Sendable {
    public enum Otherwise: Hashable, Sendable { case disabled, hidden }
    public let condition: ActionCondition
    public let otherwise: Otherwise
    /// The roles it is asked at; nil for every role.
    public let roles: Set<FileActionPlacement.Role>?
    public init(_ condition: ActionCondition, otherwise: Otherwise, at roles: Set<FileActionPlacement.Role>? = nil) {
        self.condition = condition; self.otherwise = otherwise; self.roles = roles
    }
    func applies(at placement: FileActionPlacement) -> Bool { roles?.contains(placement.role) ?? true }
    /// Disabled while no library's files are in view: what every action is unless it says otherwise.
    public static let filesInView = Self(.filesInView, otherwise: .disabled)
    /// Hidden while no library's files are in view, such as Upload….
    public static let filesInViewOrHidden = Self(.filesInView, otherwise: .hidden)
}

/// Something an action cannot act without, such as a service or the viewer's session. An action whose need is not met
/// is not offered at all.
public struct ActionNeed: Sendable {
    public let name: String
    let isMet: @MainActor @Sendable (FileActionContext) -> Bool
    public init(_ name: String, isMet: @escaping @MainActor @Sendable (FileActionContext) -> Bool) {
        self.name = name; self.isMet = isMet
    }
    /// The session of the viewer on show, which the viewer stage gives the host.
    public static let session = Self("the viewer's session") { $0.host.session != nil }
    /// A service of the host, or one the action brought (`FileActionContribution.using`).
    public static func service<Service>(_ type: Service.Type) -> Self {
        Self(String(describing: type)) { $0.service(Service.self) != nil }
    }
}

/// How a button draws its symbol.
public enum ActionTint: Sendable { case standard, muted, highlighted, destructive }

/// A command the view with the focus carries out, as the system's own menus send it: the view that takes it enables
/// it, and the action's `perform` is not called.
public enum StandardCommand: String, Hashable, Sendable { case close, cut, copy, paste, pasteAndMatchStyle, delete, selectAll }

/// One action on files, defined once: it draws the menu item, the button, the row menu item and the key wherever its
/// placements and keys say, in either app. What it does is asked of the app through `FileActionHost`'s services, so the
/// same value serves both apps.
public struct FileActionContribution: Identifiable, Sendable, ClaimingEntry {
    public enum Role: Sendable { case normal, destructive }
    public let id: String
    public let placements: [FileActionPlacement]
    /// Its shortcut, declared once, with one meaning in both apps. It acts on what is in focus: the file on show, or the
    /// files chosen; where nothing is in focus it does nothing and the app claims nothing for it. Each app takes it
    /// wherever it has a keyboard and a file in focus, while the action shows and is enabled there, unless text is
    /// being typed: RelayBar in the reader's window, wherever the focus is, by the action's menu bar item when it has one
    /// and otherwise by the window; mobile on iPad with a keyboard in the reader, the one screen with a file in focus
    /// (its folder rows take no keyboard focus), by the action's item in More or the find bar when it has one and
    /// otherwise by the reader screen, whether or not the reader's bar is hidden. A placement never switches it on or
    /// off: only `ShortcutReach` narrows where it reaches, and only for the app's own actions. Each app draws it beside
    /// an item at a role where it draws shortcuts (`AppSurfaces.drawnShortcut`).
    public let shortcut: KeyShortcut?
    /// The keys it takes, each at its place, where an app has that place (`KeyPlace`). A key it owns is taken even when
    /// it cannot act now; it then runs only if `keysActWhileDisabled`.
    public private(set) var keys: [ActionKey]
    /// Whether its keys run its work while it is disabled, which then refuses or acts by its own rules. False for any
    /// plugin's action: a disabled action does not run. True only for the app's actions whose keys always did, such as
    /// ⌫, which says why it cannot delete.
    public let keysActWhileDisabled: Bool
    public let role: Role
    /// Conditions the host answers, and what the action is where one does not hold.
    public let requires: [ActionRequirement]
    /// What it cannot act without: an action whose need is not met is not offered.
    public let needs: [ActionNeed]
    /// In a menu bar menu, the separator before its group is hidden while it is hidden.
    public let separatorFollowsVisibility: Bool
    /// A command the view with the focus carries out instead of `perform`, such as Copy.
    public let standardCommand: StandardCommand?
    public let title: @MainActor @Sendable (FileActionContext) -> String
    public let symbol: (@MainActor @Sendable (FileActionContext) -> String)?
    public let tint: (@MainActor @Sendable (FileActionContext) -> ActionTint)?
    public let help: (@MainActor @Sendable (FileActionContext) -> String?)?
    public let accessibilityLabel: (@MainActor @Sendable (FileActionContext) -> String)?
    /// One item for each, such as each companion file to open; nil for one item.
    public let variants: (@MainActor @Sendable (FileActionContext) -> [String])?
    private let visible: @MainActor @Sendable (FileActionContext) -> Bool
    private let enabled: @MainActor @Sendable (FileActionContext) -> Bool
    /// A menu item with a check mark, or a button drawn as on; nil for an item that is not a setting.
    public let isChecked: (@MainActor @Sendable (FileActionContext) -> Bool)?
    /// The one way an action confirms: asked before `perform`, in the app's own way, and nil to run at once. An action
    /// that learns part way that it needs to ask, once it knows what it would replace, asks through `context.confirm`.
    public let confirmation: (@MainActor @Sendable (FileActionContext) -> ActionConfirmation?)?
    public let perform: @MainActor @Sendable (FileActionContext) async throws -> Void
    /// The same work when it finishes at once, as most actions do: a click or a key then acts before it returns, as
    /// menu items always have. Nil for an action whose work waits, such as a download.
    public let act: (@MainActor @Sendable (FileActionContext) throws -> Void)?
    /// Throws once the feature that gave the action has stopped; set by `offered(by:)`.
    public private(set) var stillOffered: @MainActor @Sendable () throws -> Void = {}
    /// Gives the context the services the action brought (`using`).
    private var bind: @MainActor @Sendable (FileActionContext) -> FileActionContext = { $0 }
    /// The claims of the app's own keys (`AppKeys`), for the reservation an app gives; nil for an action.
    private var reserved: Set<String>?
    /// Whether it holds the app's own keys rather than being an action: it is never drawn and never runs.
    public var isReservation: Bool { reserved != nil }

    public init(id: String, placements: [FileActionPlacement], shortcut: KeyShortcut? = nil, keys: [ActionKey] = [],
                keysActWhileDisabled: Bool = false, role: Role = .normal, requires: [ActionRequirement] = [.filesInView], needs: [ActionNeed] = [],
                separatorFollowsVisibility: Bool = false, standardCommand: StandardCommand? = nil,
                title: @escaping @MainActor @Sendable (FileActionContext) -> String,
                symbol: (@MainActor @Sendable (FileActionContext) -> String)? = nil,
                tint: (@MainActor @Sendable (FileActionContext) -> ActionTint)? = nil,
                help: (@MainActor @Sendable (FileActionContext) -> String?)? = nil,
                accessibilityLabel: (@MainActor @Sendable (FileActionContext) -> String)? = nil,
                variants: (@MainActor @Sendable (FileActionContext) -> [String])? = nil,
                isVisible: @escaping @MainActor @Sendable (FileActionContext) -> Bool = { _ in true },
                isEnabled: @escaping @MainActor @Sendable (FileActionContext) -> Bool = { _ in true },
                isChecked: (@MainActor @Sendable (FileActionContext) -> Bool)? = nil,
                confirmation: (@MainActor @Sendable (FileActionContext) -> ActionConfirmation?)? = nil,
                perform: (@MainActor @Sendable (FileActionContext) async throws -> Void)? = nil,
                act: (@MainActor @Sendable (FileActionContext) throws -> Void)? = nil) {
        self.id = id; self.placements = placements; self.shortcut = shortcut; self.keys = keys
        self.keysActWhileDisabled = keysActWhileDisabled; self.role = role; self.requires = requires; self.needs = needs
        self.separatorFollowsVisibility = separatorFollowsVisibility; self.standardCommand = standardCommand
        self.title = title; self.symbol = symbol; self.tint = tint
        self.help = help; self.accessibilityLabel = accessibilityLabel; self.variants = variants; self.visible = isVisible
        self.enabled = isEnabled; self.isChecked = isChecked; self.confirmation = confirmation
        self.act = act
        self.perform = perform ?? { context in try act?(context) }
    }

    /// Whether it shows for `context`: its needs are met, no requirement hides it, and it says it shows.
    @MainActor public func isVisible(_ context: FileActionContext) -> Bool {
        let context = bind(context)
        guard needs.allSatisfy({ $0.isMet(context) }) else { return false }
        for requirement in requires where requirement.otherwise == .hidden && requirement.applies(at: context.placement) {
            if !context.host.holds(requirement.condition, at: context.placement) { return false }
        }
        return visible(context)
    }

    /// Whether it can act for `context` now: no requirement disables it, and it says it can.
    @MainActor public func isEnabled(_ context: FileActionContext) -> Bool {
        let context = bind(context)
        for requirement in requires where requirement.applies(at: context.placement) {
            if !context.host.holds(requirement.condition, at: context.placement) { return false }
        }
        return enabled(context)
    }

    /// The needs not met for `context`, by name: what an action that is not offered is waiting for.
    @MainActor public func unmetNeeds(_ context: FileActionContext) -> [String] {
        let context = bind(context)
        return needs.filter { !$0.isMet(context) }.map(\.name)
    }

    /// What it claims: each key press it could answer, in each part of a screen and each state where it could. Two
    /// actions clash when one press, in one state of one screen, could be answered by both, whatever realm, place or
    /// placement each came from: the kernel refuses the later plugin, as it refuses an id given twice. Each claim reads
    /// as its key, such as ⌘F, with where and when after a unit separator.
    public var claims: Set<String> {
        if let reserved { return reserved }
        var claims = Set<String>()
        for key in keys {
            for cell in PressCell.cells(key.place.regions, key.conditions) { claims.insert(Self.claim(key.key, key.modifiers, cell)) }
        }
        if let shortcut {
            for cell in PressCell.cells(PressRegion.allCases, []) { claims.insert(Self.claim(shortcut.key, shortcut.modifiers, cell)) }
        }
        return claims
    }

    static func claim(_ key: Key, _ modifiers: KeyModifiers, _ cell: PressCell) -> String {
        describe(key, modifiers) + "\u{1F}" + cell.description
    }

    /// The keys the apps keep from any other plugin, as one entry that claims them: each app gives it first, in the
    /// feature that gives its own actions, less what those actions claim, so a plugin that claims one of them is refused
    /// with the same reason as one that claims a key of the app's own action. Both apps reserve the same keys: the
    /// table of keys answered outside any plugin (`AppKeys`) and every key a plugin either app ships declares
    /// (`PluginKeys`), so a plugin gets the same answer in each.
    public static func appKeys(besides actions: [FileActionContribution]) -> Self {
        var reservation = Self(id: "app-keys", placements: [], requires: [], title: { _ in "" }, isVisible: { _ in false },
                               isEnabled: { _ in false })
        reservation.reserved = PluginKeys.reserved.subtracting(actions.flatMap(\.claims))
        return reservation
    }

    /// The same action without its keys, for an app that gives an action whose keys `appKeys` already holds for it.
    public func withoutKeys() -> Self {
        var copy = self
        copy.keys = []
        return copy
    }

    /// Why it cannot be given: placed where a button is drawn by its symbol alone with no symbol, or a key no app can
    /// take as declared: a character no keyboard names the same in both apps, a viewer's or a key nothing took with
    /// modifiers (each takes unmodified keys), or a document's key without (an unmodified key belongs to what has the
    /// focus).
    public var refusal: String? {
        if symbol == nil {
            let roles = Set(placements.map(\.role)).filter(\.needsSymbol).map { "\($0)" }.sorted()
            if !roles.isEmpty { return "it is placed at \(roles.joined(separator: ", ")), where an action is drawn by its symbol, and gives none." }
        }
        if let shortcut, !shortcut.key.isTakeable {
            return "its shortcut \(Self.describe(shortcut.key, shortcut.modifiers)) is not a key either app can take."
        }
        for key in keys {
            let name = Self.describe(key.key, key.modifiers)
            if !key.key.isTakeable { return "its key \(name) is not a key either app can take." }
            switch key.place {
            case .viewer where !key.modifiers.isEmpty, .unhandled where !key.modifiers.isEmpty:
                return "its key \(name) at \(key.place) has modifiers, and that place takes only unmodified keys."
            case .document where key.modifiers.isEmpty:
                return "its key \(name) at the document has no modifiers, and the document takes only modified keys."
            default: continue
            }
        }
        return nil
    }

    /// Why a switchable plugin cannot give it, though the app's own actions may: a shortcut that reaches only a menu bar
    /// (`ShortcutReach.appMenu`), which would claim its key in both apps and act in neither without a menu bar.
    public var refusalFromAPlugin: String? {
        guard let shortcut, shortcut.reach == .appMenu else { return nil }
        return "its shortcut \(Self.describe(shortcut.key, shortcut.modifiers)) reaches only a menu bar, which only the app's own actions may."
    }

    /// A key with its modifiers as a person reads it, such as ⇧⌘F.
    public static func describe(_ key: Key, _ modifiers: KeyModifiers) -> String {
        var text = ""
        if modifiers.contains(.control) { text += "⌃" }
        if modifiers.contains(.option) { text += "⌥" }
        if modifiers.contains(.shift) { text += "⇧" }
        if modifiers.contains(.command) { text += "⌘" }
        switch key {
        case .character(let character): text += String(character).uppercased()
        case .space: text += "Space"
        case .return: text += "↩"
        case .escape: text += "⎋"
        case .delete: text += "⌫"
        case .forwardDelete: text += "⌦"
        case .up: text += "↑"
        case .down: text += "↓"
        case .left: text += "←"
        case .right: text += "→"
        }
        return text
    }

    /// The same action, which once `feature` stops no longer goes on: a step that runs later, such as a removal after
    /// its wait for Undo, asks `context.checkStillOffered()` first.
    public func offered(by feature: FeatureContext) -> Self {
        var copy = self
        copy.stillOffered = { try feature.checkActive() }
        return copy
    }

    /// The same action with `service` found first whenever it asks for a service: a plugin's feature gives the service
    /// its action needs, such as Pinned Places' pins, where the app's host has none.
    public func using(_ service: some Sendable) -> Self {
        let outer = bind
        let bind: @MainActor @Sendable (FileActionContext) -> FileActionContext = { outer($0).serving(service) }
        let (title, symbol, tint, help, label, variants) = (self.title, self.symbol, self.tint, self.help, self.accessibilityLabel,
                                                           self.variants)
        let (visible, enabled, isChecked, confirmation) = (self.visible, self.enabled, self.isChecked, self.confirmation)
        let (perform, act) = (self.perform, self.act)
        var copy = FileActionContribution(
            id: id, placements: placements, shortcut: shortcut, keys: keys, keysActWhileDisabled: keysActWhileDisabled, role: role,
            requires: requires, needs: needs,
            separatorFollowsVisibility: separatorFollowsVisibility, standardCommand: standardCommand,
            title: { @MainActor @Sendable in title(bind($0)) },
            symbol: symbol.map { symbol in { @MainActor @Sendable in symbol(bind($0)) } },
            tint: tint.map { tint in { @MainActor @Sendable in tint(bind($0)) } },
            help: help.map { help in { @MainActor @Sendable in help(bind($0)) } },
            accessibilityLabel: label.map { label in { @MainActor @Sendable in label(bind($0)) } },
            variants: variants.map { variants in { @MainActor @Sendable in variants(bind($0)) } },
            isVisible: { @MainActor @Sendable in visible(bind($0)) },
            isEnabled: { @MainActor @Sendable in enabled(bind($0)) },
            isChecked: isChecked.map { checked in { @MainActor @Sendable in checked(bind($0)) } },
            confirmation: confirmation.map { confirmation in { @MainActor @Sendable in confirmation(bind($0)) } },
            perform: { @MainActor @Sendable in try await perform(bind($0)) },
            act: act.map { act in { @MainActor @Sendable in try act(bind($0)) } })
        copy.stillOffered = stillOffered
        copy.bind = bind
        copy.reserved = reserved
        return copy
    }

    /// Runs the action as a person chose it: asks its confirmation first, if it has one, and runs only on yes.
    @MainActor public func run(_ context: FileActionContext) async throws {
        let context = context.offering(self)
        if let question = confirmation?(context), !(await context.host.confirm(question)) { return }
        try context.checkStillOffered()
        try await perform(context)
    }

    /// Runs the action for a key it owns: as `start` when it is enabled, or when its keys act while it is disabled;
    /// otherwise the key stays its own and nothing happens.
    @MainActor public func press(_ context: FileActionContext) {
        if keysActWhileDisabled || isEnabled(context) { start(context) }
    }

    /// Runs the action from a click or a key: at once when it asks nothing and finishes at once, so the click has
    /// acted when it returns; otherwise in a task. An error goes to the host's report.
    @MainActor public func start(_ context: FileActionContext) {
        if confirmation?(context) == nil, let act {
            let context = context.offering(self)
            do { try context.checkStillOffered(); try act(context) } catch { context.host.report(error) }
            return
        }
        Task { @MainActor in
            do { try await run(context) } catch { context.host.report(error) }
        }
    }
}
/// A question asked before an action goes on, such as replacing files already there or deleting a file.
public struct ActionConfirmation: Hashable, Sendable {
    public let title: String
    public let message: String
    /// What the action is for, shown on its own line, such as the path of the file to delete; empty for none.
    public let subject: String
    /// The button that goes on.
    public let confirm: String
    public let isDestructive: Bool
    public init(title: String, message: String = "", subject: String = "", confirm: String, isDestructive: Bool = false) {
        self.title = title; self.message = message; self.subject = subject; self.confirm = confirm
        self.isDestructive = isDestructive
    }
}

@MainActor public struct FileActionContext {
    public enum Scope: Sendable { case shown, selection, row(ViewerFile), folder(String), library }
    public let scope: Scope
    public let placement: FileActionPlacement
    public let host: any FileActionHost
    /// Which of the action's `variants` the item is for, such as the companion file to open; nil for an action without.
    public private(set) var variant: String?
    private var stillOffered: @MainActor @Sendable () throws -> Void = {}
    /// Services the action brought with it (`FileActionContribution.using`), found before the host's.
    private var services: [any Sendable] = []
    public init(scope: Scope, placement: FileActionPlacement, host: any FileActionHost) {
        self.scope = scope; self.placement = placement; self.host = host
    }

    func offering(_ action: FileActionContribution) -> Self {
        var copy = self
        copy.stillOffered = action.stillOffered
        return copy
    }

    /// The same context for one of the action's variants.
    public func with(variant: String) -> Self {
        var copy = self
        copy.variant = variant
        return copy
    }

    func serving(_ service: any Sendable) -> Self {
        var copy = self
        copy.services.insert(service, at: 0)
        return copy
    }

    /// Throws once the feature that gave the action has stopped, so a step that runs later does nothing.
    public func checkStillOffered() throws { try stillOffered() }

    /// The same action at another place, such as the menu item that runs the row's key.
    public func at(_ placement: FileActionPlacement) -> Self {
        var copy = FileActionContext(scope: scope, placement: placement, host: host)
        copy.stillOffered = stillOffered
        copy.services = services
        copy.variant = variant
        return copy
    }

    /// Asks the person, in the app's own way, and answers true to go on.
    public func confirm(_ question: ActionConfirmation) async -> Bool { await host.confirm(question) }

    /// A service the app gives its actions, such as pinning or opening; nil where the app has none.
    public func service<Service>(_ type: Service.Type) -> Service? {
        for service in services { if let found = service as? Service { return found } }
        return host.service(type)
    }

    /// What the action is for: a row's file or folder, the file on show, or the files chosen; none for the library.
    public var targets: [Target] {
        switch scope {
        case .row(let file): [.file(file)]
        case .folder(let path): [.folder(path)]
        case .shown: host.shownFile.map { [.file($0)] } ?? []
        case .selection: host.targets.map(Target.file)
        case .library: []
        }
    }

    /// The one file or folder the action is for, when it is for exactly one.
    public var target: Target? { targets.count == 1 ? targets[0] : nil }

    public enum Target: Hashable, Sendable {
        case file(ViewerFile)
        case folder(String)
        /// Where it is: the path within its library on this Mac, or on its host.
        public var path: String {
            switch self {
            case .folder(let path): path
            case .file(let file):
                switch file.place {
                case .local(_, _, let path), .host(_, let path): path
                }
            }
        }
        public var isFolder: Bool { if case .folder = self { true } else { false } }
        public var file: ViewerFile? { if case .file(let file) = self { file } else { nil } }
    }
}

/// The viewer sessions of one kind of viewer that are open, typed: the viewer's feature registers each session it
/// makes, and an action that the same plugin contributes reads the one on show without a cast.
@MainActor public final class ViewerSessions<Session: ViewerSession> {
    private var open: [ObjectIdentifier: Session] = [:]
    public init() {}
    /// Registers `session` for as long as `context`'s feature runs.
    public func add(_ session: Session, in context: FeatureContext) throws {
        let key = ObjectIdentifier(session)
        open[key] = session
        do {
            try context.effect("viewer session", cancel: { [weak self] in self?.open[key] = nil }) { [weak self] in
                self?.open[key] = nil
            }
        } catch { open[key] = nil; throw error }
    }
    /// The session the host has on show, if it is one of these.
    public func shown(in host: any FileActionHost) -> Session? {
        guard let shown = host.session else { return nil }
        return open[ObjectIdentifier(shown)]
    }
}

/// What an action may ask of the app, the same in both apps: the files it is for, how to ask and report, and the
/// services the app gives its actions (`FileActionServices`), each found by its protocol.
@MainActor public protocol FileActionHost: AnyObject {
    /// The files chosen: Select mode's or the contact sheet's selection, or the file on show.
    var targets: [ViewerFile] { get }
    var shownFile: ViewerFile? { get }
    var session: (any ViewerSession)? { get }
    var isBusy: Bool { get }
    /// Whether `condition` holds where an action is drawn at `placement`, such as whether a library's files are in view.
    func holds(_ condition: ActionCondition, at placement: FileActionPlacement) -> Bool
    /// Asks the person, in the app's own way: an alert on the Mac, a confirmation dialog or sheet on mobile.
    func confirm(_ question: ActionConfirmation) async -> Bool
    func report(_ error: Error)
    /// A service the app gives its actions, such as `FileOpening`; nil where it has none.
    func service<Service>(_ type: Service.Type) -> Service?
}

/// One item an app draws: an action at one of its placements, with the context it shows and runs in.
public struct PlacedAction: Identifiable {
    public let action: FileActionContribution
    public let placement: FileActionPlacement
    public let context: FileActionContext
    /// Unique at its place: the action's id, with its variant.
    public var id: String { context.variant.map { "\(action.id).\($0)" } ?? action.id }
}

/// Collects the file actions and answers each place's items in order.
@MainActor public struct FileActionRegistry {
    public let actions: [FileActionContribution]
    /// The actions given, without a reservation of the app's own keys, which is never drawn and never runs.
    public init(_ actions: [FileActionContribution]) { self.actions = actions.filter { !$0.isReservation } }

    /// The actions drawn at `placement`'s place, each with its placement there, by group, then order, then
    /// contribution order.
    public func items(for placement: FileActionPlacement) -> [(action: FileActionContribution, placement: FileActionPlacement)] {
        var found: [(Int, Int, Int, FileActionContribution, FileActionPlacement)] = []
        for (index, action) in actions.enumerated() {
            for candidate in action.placements where candidate.place == placement.place {
                found.append((candidate.group, candidate.order ?? 0, index, action, candidate))
            }
        }
        return found.sorted { ($0.0, $0.1, $0.2) < ($1.0, $1.1, $1.2) }.map { ($0.3, $0.4) }
    }

    /// The items that show at `placement`'s place now, in order: one for each variant of an action that has variants.
    public func shown(at placement: FileActionPlacement, context: (FileActionPlacement) -> FileActionContext) -> [PlacedAction] {
        items(for: placement).flatMap { action, placement -> [PlacedAction] in
            let context = context(placement)
            let contexts = action.variants.map { variants in variants(context).map { context.with(variant: $0) } } ?? [context]
            return contexts.filter(action.isVisible).map { PlacedAction(action: action, placement: placement, context: $0) }
        }
    }

    /// The action that takes `.primary` for a target: the first that shows for it.
    public func primary(_ context: (FileActionPlacement) -> FileActionContext) -> PlacedAction? {
        shown(at: .primary, context: context).first
    }

    /// A row's menu: the row's primary action, run from the menu as a menu item, set apart from the items placed at
    /// `.rowMenu`, which follow their order. Each app puts the primary where its row menus always had it.
    public func rowMenu(_ context: (FileActionPlacement) -> FileActionContext) -> (primary: PlacedAction?, items: [PlacedAction]) {
        let place = FileActionPlacement.rowMenu(order: 0, separatorBefore: false)
        let rowContext = context(place)
        let primary = items(for: .primary).first { action, _ in action.isVisible(rowContext) }
            .map { action, _ in PlacedAction(action: action, placement: place, context: rowContext) }
        return (primary, shown(at: place, context: context).filter { $0.action.id != primary?.action.id })
    }

    /// The actions whose shortcut the screen itself takes: those with a shortcut that reaches past the menu bar and
    /// that no item takes in `app` (`AppSurfaces.takesShortcuts`), such as the Mac's menu bar, and that show and can
    /// act for the file on show or the files chosen now. A key press reaches each app's screen first for these.
    public func screenShortcuts(in app: AppSurfaces, context: (FileActionPlacement) -> FileActionContext) -> [PlacedAction] {
        actions.compactMap { action in
            guard let shortcut = action.shortcut, shortcut.reach == .everywhere,
                  !action.placements.contains(where: app.takesShortcut) else { return nil }
            let placement = FileActionPlacement.key(.window)
            let context = context(placement)
            guard action.isVisible(context), action.isEnabled(context) else { return nil }
            return PlacedAction(action: action, placement: placement, context: context)
        }
    }

    /// The actions that own a key at `place`, in contribution order, whatever their conditions: `matches` says
    /// whether an action's key is the one pressed.
    public func owners(at place: KeyPlace, matches: (ActionKey) -> Bool) -> [(action: FileActionContribution, key: ActionKey)] {
        actions.compactMap { action in action.keys.first { $0.place == place && matches($0) }.map { (action, $0) } }
    }

    /// The first action with a key that `matches` takes, at its place, while `conditions` hold, and that shows there.
    /// Whether it is enabled is for the action itself: a key it takes is its own even when it cannot act now, so it
    /// never reaches anything else.
    public func key(holding conditions: KeyConditions, context: (FileActionPlacement) -> FileActionContext,
                    matches: (ActionKey) -> Bool) -> (action: FileActionContribution, context: FileActionContext)? {
        for action in actions {
            guard let key = action.keys.first(where: { matches($0) && conditions.isSuperset(of: $0.conditions) }) else { continue }
            let context = context(.key(key.place))
            guard action.isVisible(context) else { continue }
            return (action, context)
        }
        return nil
    }
}
