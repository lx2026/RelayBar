import Composition
import Foundation

/// The menus of the Mac's menu bar that take reader actions, in menu bar order.
public enum MenuBarMenu: String, Sendable, CaseIterable { case file, edit, view, media, verification }

/// Where an action is drawn. Each case is one surface of one app; an action both apps offer lists a placement in each.
public enum FileActionPlacement: Hashable, Sendable {
    /// A menu of the Mac's menu bar; a separator falls between groups.
    case menu(MenuBarMenu, group: Int, order: Int)
    /// The Mac's top row of file buttons, before the More menu.
    case toolbar(order: Int)
    /// The Mac's top row in Files mode: Previous and Next, either side of the file's position.
    case navigation(order: Int)
    /// The Mac's top row in Files mode while files are being chosen: Done and the file's own check.
    case selection(order: Int)
    /// The Mac's More menu, at the end of the top row.
    case more(order: Int, separatorBefore: Bool)
    /// A sidebar row's menu and its accessibility actions.
    case rowMenu(order: Int, separatorBefore: Bool)
    /// A key the Mac's sidebar tree takes for its selected row.
    case rowKey
    /// A double click on a file's row in the Mac's sidebar.
    case rowDoubleClick
    /// The Mac's sidebar library menu.
    case libraryMenu(order: Int, separatorBefore: Bool)
    /// A key the focused viewer takes (`viewerKeys`).
    case viewerKey
    /// The find bar over a document, in either app.
    case findBar(order: Int)
    /// Mobile's file menu: a row's context menu.
    case mobileFileMenu(order: Int)
    /// A tap on a file's or a folder's row on mobile, which runs the action the app declares for it.
    case mobileRow
    /// Mobile's reader bar, such as Pin on an image.
    case mobileReaderBar(order: Int)
    /// Mobile's reader More menu; `keyed` when the item takes the action's shortcut there, as Find in Document takes ⌘F.
    case mobileReaderMenu(order: Int, keyed: Bool)
    /// Mobile's folder navigation in the reader: Previous and Next beside the position, or in its menu when narrow.
    case mobileNavigation(order: Int)
    /// Mobile's reader bar after its More menu, such as Focus.
    case mobileReaderTrailing(order: Int)

    /// The order within its place; nil for a place with one item at a time.
    public var order: Int? {
        switch self {
        case .menu(_, _, let order), .toolbar(let order), .navigation(let order), .selection(let order),
             .more(let order, _), .rowMenu(let order, _), .libraryMenu(let order, _), .findBar(let order),
             .mobileFileMenu(let order), .mobileReaderBar(let order), .mobileReaderMenu(let order, _),
             .mobileNavigation(let order), .mobileReaderTrailing(let order): order
        case .viewerKey, .mobileRow, .rowKey, .rowDoubleClick: nil
        }
    }

    /// The group within a menu; 0 elsewhere.
    public var group: Int { if case .menu(_, let group, _) = self { group } else { 0 } }

    /// Whether the item takes the action's shortcut where it is drawn on mobile.
    public var isKeyed: Bool { if case .mobileReaderMenu(_, let keyed) = self { keyed } else { false } }

    /// Whether a separator comes before the item where it is drawn.
    public var separatorBefore: Bool {
        switch self {
        case .more(_, let separator), .rowMenu(_, let separator), .libraryMenu(_, let separator): separator
        default: false
        }
    }

    /// The same place with its order set aside, so items of one place can be found and sorted together.
    public var place: String {
        switch self {
        case .menu(let menu, _, _): "menu.\(menu.rawValue)"
        case .toolbar: "toolbar"
        case .navigation: "navigation"
        case .selection: "selection"
        case .more: "more"
        case .rowMenu: "rowMenu"
        case .rowKey: "rowKey"
        case .rowDoubleClick: "rowDoubleClick"
        case .libraryMenu: "libraryMenu"
        case .viewerKey: "viewerKey"
        case .findBar: "findBar"
        case .mobileFileMenu: "mobileFileMenu"
        case .mobileRow: "mobileRow"
        case .mobileReaderBar: "mobileReaderBar"
        case .mobileReaderMenu: "mobileReaderMenu"
        case .mobileNavigation: "mobileNavigation"
        case .mobileReaderTrailing: "mobileReaderTrailing"
        }
    }

    /// True for a place of the menu bar.
    public var isMenuBar: Bool { if case .menu = self { true } else { false } }
}

public struct KeyModifiers: OptionSet, Hashable, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
    public static let command = Self(rawValue: 1 << 0)
    public static let shift = Self(rawValue: 1 << 1)
    public static let option = Self(rawValue: 1 << 2)
    public static let control = Self(rawValue: 1 << 3)
}

/// When a viewer key acts, besides its key and modifiers.
public struct KeyConditions: OptionSet, Hashable, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
    /// Only while the viewer shows a file, not the contact sheet.
    public static let viewing = Self(rawValue: 1 << 0)
    /// Only while files are being chosen.
    public static let selecting = Self(rawValue: 1 << 1)
}

/// A key: as a menu item's or a button's key equivalent, its character and modifiers; as a viewer key, also the key
/// codes the window takes it by and when it acts.
public struct KeyShortcut: Hashable, Sendable {
    /// The character; "\u{F700}" for ↑, " " for Space, "\u{1B}" for Escape. Empty for a key taken by code alone.
    public let key: String
    public let modifiers: KeyModifiers
    /// For viewer keys the window resolves by key code; empty for a key the focused viewer takes by character.
    public let keyCodes: Set<UInt16>
    public let conditions: KeyConditions
    public init(key: String, modifiers: KeyModifiers = [], keyCodes: Set<UInt16> = [], conditions: KeyConditions = []) {
        self.key = key; self.modifiers = modifiers; self.keyCodes = keyCodes; self.conditions = conditions
    }
}

/// What the menu bar does with an action while the start page covers a kept folder: none acts on the folder behind it.
public enum OverStartPage: Sendable {
    /// Shown, and never enabled.
    case disabled
    /// As it is anywhere else, such as Open Quickly….
    case available
    /// Not shown, such as Upload….
    case hidden
}

/// How a button draws its symbol.
public enum ActionTint: Sendable { case standard, muted, highlighted, destructive }

/// One action on files, defined once: it draws the menu item, the button, the row menu item, the key and the mobile
/// button wherever its placements say, in either app. What it does is asked of the app through `FileActionHost`'s
/// services, so the same value serves both apps.
public struct FileActionContribution: Identifiable, Sendable {
    public enum Role: Sendable { case normal, destructive }
    public let id: String
    public let placements: [FileActionPlacement]
    public let shortcut: KeyShortcut?
    /// Unmodified keys in the viewer, never in the menu bar.
    public let viewerKeys: [KeyShortcut]
    public let role: Role
    /// What the menu bar does with it while the start page covers the library.
    public let overStartPage: OverStartPage
    /// In a menu bar menu, the separator before its group is hidden while it is hidden.
    public let separatorFollowsVisibility: Bool
    /// A standard item the menu bar sends along the responder chain, by selector name (`cut:`); the responder that
    /// takes it enables it, and `perform` is not called.
    public let responderAction: String?
    public let title: @MainActor @Sendable (FileActionContext) -> String
    public let symbol: (@MainActor @Sendable (FileActionContext) -> String)?
    public let tint: (@MainActor @Sendable (FileActionContext) -> ActionTint)?
    public let help: (@MainActor @Sendable (FileActionContext) -> String?)?
    public let accessibilityLabel: (@MainActor @Sendable (FileActionContext) -> String)?
    public let isVisible: @MainActor @Sendable (FileActionContext) -> Bool
    public let isEnabled: @MainActor @Sendable (FileActionContext) -> Bool
    /// A menu item with a check mark, such as Show Sidecar Files; nil for an item that is not a setting.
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

    public init(id: String, placements: [FileActionPlacement], shortcut: KeyShortcut? = nil, viewerKeys: [KeyShortcut] = [],
                role: Role = .normal, overStartPage: OverStartPage = .disabled, separatorFollowsVisibility: Bool = false,
                responderAction: String? = nil,
                title: @escaping @MainActor @Sendable (FileActionContext) -> String,
                symbol: (@MainActor @Sendable (FileActionContext) -> String)? = nil,
                tint: (@MainActor @Sendable (FileActionContext) -> ActionTint)? = nil,
                help: (@MainActor @Sendable (FileActionContext) -> String?)? = nil,
                accessibilityLabel: (@MainActor @Sendable (FileActionContext) -> String)? = nil,
                isVisible: @escaping @MainActor @Sendable (FileActionContext) -> Bool = { _ in true },
                isEnabled: @escaping @MainActor @Sendable (FileActionContext) -> Bool = { _ in true },
                isChecked: (@MainActor @Sendable (FileActionContext) -> Bool)? = nil,
                confirmation: (@MainActor @Sendable (FileActionContext) -> ActionConfirmation?)? = nil,
                perform: (@MainActor @Sendable (FileActionContext) async throws -> Void)? = nil,
                act: (@MainActor @Sendable (FileActionContext) throws -> Void)? = nil) {
        self.id = id; self.placements = placements; self.shortcut = shortcut; self.viewerKeys = viewerKeys
        self.role = role; self.overStartPage = overStartPage
        self.separatorFollowsVisibility = separatorFollowsVisibility; self.responderAction = responderAction
        self.title = title; self.symbol = symbol; self.tint = tint
        self.help = help; self.accessibilityLabel = accessibilityLabel; self.isVisible = isVisible
        self.isEnabled = isEnabled; self.isChecked = isChecked; self.confirmation = confirmation
        self.act = act
        self.perform = perform ?? { context in try act?(context) }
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
        let bind: @MainActor @Sendable (FileActionContext) -> FileActionContext = { $0.serving(service) }
        let (title, symbol, tint, help, label) = (self.title, self.symbol, self.tint, self.help, self.accessibilityLabel)
        let (isVisible, isEnabled, isChecked, confirmation) = (self.isVisible, self.isEnabled, self.isChecked, self.confirmation)
        let (perform, act) = (self.perform, self.act)
        var copy = FileActionContribution(
            id: id, placements: placements, shortcut: shortcut, viewerKeys: viewerKeys, role: role, overStartPage: overStartPage,
            separatorFollowsVisibility: separatorFollowsVisibility, responderAction: responderAction,
            title: { @MainActor @Sendable in title(bind($0)) },
            symbol: symbol.map { symbol in { @MainActor @Sendable in symbol(bind($0)) } },
            tint: tint.map { tint in { @MainActor @Sendable in tint(bind($0)) } },
            help: help.map { help in { @MainActor @Sendable in help(bind($0)) } },
            accessibilityLabel: label.map { label in { @MainActor @Sendable in label(bind($0)) } },
            isVisible: { @MainActor @Sendable in isVisible(bind($0)) },
            isEnabled: { @MainActor @Sendable in isEnabled(bind($0)) },
            isChecked: isChecked.map { checked in { @MainActor @Sendable in checked(bind($0)) } },
            confirmation: confirmation.map { confirmation in { @MainActor @Sendable in confirmation(bind($0)) } },
            perform: { @MainActor @Sendable in try await perform(bind($0)) },
            act: act.map { act in { @MainActor @Sendable in try act(bind($0)) } })
        copy.stillOffered = stillOffered
        return copy
    }

    /// Runs the action as a person chose it: asks its confirmation first, if it has one, and runs only on yes.
    @MainActor public func run(_ context: FileActionContext) async throws {
        let context = context.offering(self)
        if let question = confirmation?(context), !(await context.host.confirm(question)) { return }
        try context.checkStillOffered()
        try await perform(context)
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
    /// The start page is over a kept folder.
    var coversLibrary: Bool { get }
    /// Asks the person, in the app's own way: an alert on the Mac, a confirmation dialog or sheet on mobile.
    func confirm(_ question: ActionConfirmation) async -> Bool
    func report(_ error: Error)
    /// A service the app gives its actions, such as `FileOpening`; nil where it has none.
    func service<Service>(_ type: Service.Type) -> Service?
}

/// Collects the file actions and answers each place's items in order.
@MainActor public struct FileActionRegistry {
    public let actions: [FileActionContribution]
    public init(_ actions: [FileActionContribution]) { self.actions = actions }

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

    /// The first action at `place` (`.viewerKey` or `.rowKey`) that shows there and has a key `matches` takes while
    /// `conditions` hold. Whether it is enabled is for the action itself: a key it takes is its own even when it cannot act
    /// now, so it never reaches anything else.
    public func key(at place: FileActionPlacement, holding conditions: KeyConditions, context: (FileActionPlacement) -> FileActionContext,
                    matches: (KeyShortcut) -> Bool) -> (action: FileActionContribution, context: FileActionContext)? {
        for (action, placement) in items(for: place) {
            guard action.viewerKeys.contains(where: { conditions.isSuperset(of: $0.conditions) && matches($0) }) else { continue }
            let context = context(placement)
            guard action.isVisible(context) else { continue }
            return (action, context)
        }
        return nil
    }
}
