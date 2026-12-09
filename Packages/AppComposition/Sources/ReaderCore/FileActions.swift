import Composition
import Foundation

/// The menus of the Mac's menu bar that take reader actions.
public enum MenuBarMenu: String, Sendable { case file, edit, view, media }

/// Where an action is drawn.
public enum FileActionPlacement: Hashable, Sendable {
    case menu(MenuBarMenu, group: Int, order: Int)
    /// The Mac's top row of file buttons.
    case toolbar(order: Int)
    /// The More menu.
    case more(order: Int)
    /// A sidebar row's menu and its accessibility actions.
    case rowMenu(order: Int, separatorBefore: Bool)
    /// The sidebar's library menu.
    case libraryMenu(order: Int, separatorBefore: Bool)
    /// A key the focused viewer takes.
    case viewerKey
    /// Mobile's file menu.
    case mobileFileMenu(order: Int)
    /// Mobile's reader More menu.
    case mobileReaderMenu(order: Int)
    /// Mobile's reader bar, such as Pin on an image.
    case mobileReaderBar(order: Int)
    /// A tap on a file's or a folder's row on mobile, which runs the first action placed here.
    case mobileRow

    /// The order within its place; nil for a viewer key.
    public var order: Int? {
        switch self {
        case .menu(_, _, let order), .toolbar(let order), .more(let order), .rowMenu(let order, _),
             .libraryMenu(let order, _), .mobileFileMenu(let order), .mobileReaderMenu(let order),
             .mobileReaderBar(let order): order
        case .viewerKey, .mobileRow: nil
        }
    }

    /// The same place with its order set aside, so items of one place can be found and sorted together.
    public var place: String {
        switch self {
        case .menu(let menu, _, _): "menu.\(menu.rawValue)"
        case .toolbar: "toolbar"
        case .more: "more"
        case .rowMenu: "rowMenu"
        case .libraryMenu: "libraryMenu"
        case .viewerKey: "viewerKey"
        case .mobileFileMenu: "mobileFileMenu"
        case .mobileReaderMenu: "mobileReaderMenu"
        case .mobileReaderBar: "mobileReaderBar"
        case .mobileRow: "mobileRow"
        }
    }
}

public struct KeyModifiers: OptionSet, Hashable, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
    public static let command = Self(rawValue: 1 << 0)
    public static let shift = Self(rawValue: 1 << 1)
    public static let option = Self(rawValue: 1 << 2)
    public static let control = Self(rawValue: 1 << 3)
}

public struct KeyShortcut: Hashable, Sendable {
    public let key: String
    public let modifiers: KeyModifiers
    /// For viewer keys resolved by key code.
    public let keyCodes: Set<UInt16>
    public init(key: String, modifiers: KeyModifiers = [], keyCodes: Set<UInt16> = []) {
        self.key = key; self.modifiers = modifiers; self.keyCodes = keyCodes
    }
}

/// One action on files, defined once: it draws the menu item, the button, the row menu item, the shortcut and the
/// mobile button wherever its placements say.
public struct FileActionContribution: Identifiable, Sendable {
    public enum Role: Sendable { case normal, destructive }
    public let id: String
    public let placements: [FileActionPlacement]
    public let shortcut: KeyShortcut?
    /// Unmodified keys in the viewer, never in the menu bar.
    public let viewerKeys: [KeyShortcut]
    public let role: Role
    /// Enabled while the start page covers the library.
    public let availableOverStartPage: Bool
    public let title: @MainActor @Sendable (FileActionContext) -> String
    public let symbol: (@MainActor @Sendable (FileActionContext) -> String)?
    public let help: (@MainActor @Sendable (FileActionContext) -> String?)?
    public let accessibilityLabel: (@MainActor @Sendable (FileActionContext) -> String)?
    public let isVisible: @MainActor @Sendable (FileActionContext) -> Bool
    public let isEnabled: @MainActor @Sendable (FileActionContext) -> Bool
    /// A menu item with a check mark, such as Show Sidecar Files; nil for an item that is not a setting.
    public let isChecked: (@MainActor @Sendable (FileActionContext) -> Bool)?
    /// Asked before `perform`; nil runs it at once. A confirmation needed part way, once the action knows what it
    /// would replace, is asked through `FileActionContext.confirm`.
    public let confirmation: (@MainActor @Sendable (FileActionContext) -> ActionConfirmation?)?
    public let perform: @MainActor @Sendable (FileActionContext) async throws -> Void

    public init(id: String, placements: [FileActionPlacement], shortcut: KeyShortcut? = nil, viewerKeys: [KeyShortcut] = [],
                role: Role = .normal, availableOverStartPage: Bool = false,
                title: @escaping @MainActor @Sendable (FileActionContext) -> String,
                symbol: (@MainActor @Sendable (FileActionContext) -> String)? = nil,
                help: (@MainActor @Sendable (FileActionContext) -> String?)? = nil,
                accessibilityLabel: (@MainActor @Sendable (FileActionContext) -> String)? = nil,
                isVisible: @escaping @MainActor @Sendable (FileActionContext) -> Bool = { _ in true },
                isEnabled: @escaping @MainActor @Sendable (FileActionContext) -> Bool = { _ in true },
                isChecked: (@MainActor @Sendable (FileActionContext) -> Bool)? = nil,
                confirmation: (@MainActor @Sendable (FileActionContext) -> ActionConfirmation?)? = nil,
                perform: @escaping @MainActor @Sendable (FileActionContext) async throws -> Void) {
        self.id = id; self.placements = placements; self.shortcut = shortcut; self.viewerKeys = viewerKeys
        self.role = role; self.availableOverStartPage = availableOverStartPage; self.title = title; self.symbol = symbol
        self.help = help; self.accessibilityLabel = accessibilityLabel; self.isVisible = isVisible
        self.isEnabled = isEnabled; self.isChecked = isChecked; self.confirmation = confirmation; self.perform = perform
    }

    /// Runs the action as a person chose it: asks its confirmation first, if it has one, and runs only on yes.
    @MainActor public func run(_ context: FileActionContext) async throws {
        if let question = confirmation?(context), !(await context.host.confirm(question)) { return }
        try await perform(context)
    }
}

/// A question asked before an action goes on, such as replacing files already there.
public struct ActionConfirmation: Hashable, Sendable {
    public let title: String
    public let message: String
    /// The button that goes on.
    public let confirm: String
    public let isDestructive: Bool
    public init(title: String, message: String = "", confirm: String, isDestructive: Bool = false) {
        self.title = title; self.message = message; self.confirm = confirm; self.isDestructive = isDestructive
    }
}

@MainActor public struct FileActionContext {
    public enum Scope: Sendable { case shown, selection, row(ViewerFile), folder(String), library }
    public let scope: Scope
    public let placement: FileActionPlacement
    public let host: any FileActionHost
    public init(scope: Scope, placement: FileActionPlacement, host: any FileActionHost) {
        self.scope = scope; self.placement = placement; self.host = host
    }

    /// Asks the person, in the app's own way, and answers true to go on.
    public func confirm(_ question: ActionConfirmation) async -> Bool { await host.confirm(question) }

    /// The one file or folder the action is for: a row's, a folder's, or the file on show; nil for a selection or the
    /// library.
    public var target: Target? {
        switch scope {
        case .row(let file): .file(file)
        case .folder(let path): .folder(path)
        case .shown: host.shownFile.map(Target.file)
        case .selection, .library: nil
        }
    }
    public enum Target {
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

/// What an action may ask of the app. Each app's store implements it.
@MainActor public protocol FileActionHost: AnyObject {
    var targets: [ViewerFile] { get }
    var shownFile: ViewerFile? { get }
    var session: (any ViewerSession)? { get }
    var isBusy: Bool { get }
    /// The start page is over a kept folder.
    var coversLibrary: Bool { get }
    /// Asks the person, in the app's own way: an alert on the Mac, a confirmation dialog on mobile.
    func confirm(_ question: ActionConfirmation) async -> Bool
    func report(_ error: Error)
    /// Opens what an action is for as a tap on it would: a file in its viewer, a folder's listing.
    func open(_ target: FileActionContext.Target)
    /// Shows a file in another page the app has under `page`, such as mobile's page that follows a growing log.
    func show(_ file: ViewerFile, page: String)
    /// Whether the place can remove what an action is for.
    func canRemove(_ target: FileActionContext.Target) -> Bool
    /// Removes it in the app's own way once the person agrees; mobile asks, then gives five seconds to undo. `commit`
    /// runs once they agree and before anything is removed, and an error from it stops the removal.
    func remove(_ target: FileActionContext.Target, commit: @escaping @MainActor @Sendable () throws -> Void)
}

/// Collects the file actions and answers each place's items in order.
@MainActor public struct FileActionRegistry {
    public let actions: [FileActionContribution]
    public init(_ actions: [FileActionContribution]) { self.actions = actions }

    /// The actions drawn at `placement`'s place, each with its placement there, by order then contribution order.
    public func items(for placement: FileActionPlacement) -> [(action: FileActionContribution, placement: FileActionPlacement)] {
        var found: [(Int, Int, FileActionContribution, FileActionPlacement)] = []
        for (index, action) in actions.enumerated() {
            for candidate in action.placements where candidate.place == placement.place {
                if case .menu(let menu, _, _) = placement, case .menu(let other, _, _) = candidate, menu != other { continue }
                found.append((candidate.order ?? 0, index, action, candidate))
            }
        }
        return found.sorted { ($0.0, $0.1) < ($1.0, $1.1) }.map { ($0.2, $0.3) }
    }
}
