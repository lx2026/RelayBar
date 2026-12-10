import Combine
import Foundation
import SwiftUI

/// A script a page tool runs in the reader's own content world of each page that takes tools, and the name of the
/// message it sends back. The page's own scripts never see either.
public struct PageScript: Sendable {
    public let source: String
    public let message: String
    public init(source: String, message: String) { self.source = source; self.message = message }
}

/// A tool on a page, such as Comments, as its plugin declares it in its reader part (`ReaderExtension.pageTools`): the
/// script it runs in the page and how the reader screen makes it. Its views are its app's own
/// (`PageToolViewContribution`), as a viewer's are.
public struct PageToolDefinition: Identifiable, Sendable {
    public let id: String
    public let script: PageScript?
    public let make: @MainActor @Sendable (PageToolContext) -> any PageTool
    public init(id: String, script: PageScript?, make: @escaping @MainActor @Sendable (PageToolContext) -> any PageTool) {
        self.id = id; self.script = script; self.make = make
    }
}

/// What a tool is given when it is made: the app's services it may ask for, each found by its type.
@MainActor public struct PageToolContext {
    public let services: [Any]
    public init(services: [Any] = []) { self.services = services }
    public func service<Service>(_ type: Service.Type) -> Service? { services.lazy.compactMap { $0 as? Service }.first }
}

/// A tool while the reader screen holds it. The screen tells it the file on show and routes its script's messages to
/// it; the tool draws on the page through its app's page.
@MainActor public protocol PageTool: AnyObject {
    /// The file on show in a viewer whose capabilities include `.pageTools` for its kind; nil while there is none.
    func show(_ file: ViewerFile?)
    /// A message the tool's script sent from the page on show.
    func receive(_ body: [String: Any])
    /// The file on show may have changed outside the reader: what the tool keeps for it is read again.
    func refresh() async
    /// Asked as a table or notebook opens rendered: started then, it answers, once the file's bytes are read, whether
    /// the file opens as its text instead. nil: the tool has no wish.
    func opening() -> (@MainActor @Sendable (_ data: Data, _ extension: String, _ text: String) async -> Bool)?
    /// Added to the top of the page's context menu.
    var contextMenu: [ToolMenuItem] { get }
    /// False while leaving the file on show would lose what the tool is doing, such as a comment being written.
    var mayLeave: Bool { get }
    /// A text field of the tool has the keyboard: Undo means Undo Typing.
    var isTyping: Bool { get }
    /// Its row above the page is shown, such as why the tool cannot work there; the page makes room for it.
    var hasNotice: Bool { get }
    /// Anything the screen asks of the tool changed.
    var changes: AnyPublisher<Void, Never> { get }
}

public extension PageTool {
    func refresh() async {}
    func opening() -> (@MainActor @Sendable (_ data: Data, _ extension: String, _ text: String) async -> Bool)? { nil }
    var contextMenu: [ToolMenuItem] { [] }
    var mayLeave: Bool { true }
    var isTyping: Bool { false }
    var hasNotice: Bool { false }
    var changes: AnyPublisher<Void, Never> { Empty().eraseToAnyPublisher() }
}

public extension PageTool where Self: ObservableObject, ObjectWillChangePublisher == ObservableObjectPublisher {
    var changes: AnyPublisher<Void, Never> { objectWillChange.eraseToAnyPublisher() }
}

public struct ToolMenuItem: Identifiable, Sendable {
    public let id: String
    public let title: String
    public let symbol: String?
    public let enabled: Bool
    public let perform: @MainActor @Sendable () -> Void
    public init(id: String, title: String, symbol: String? = nil, enabled: Bool, perform: @escaping @MainActor @Sendable () -> Void) {
        self.id = id; self.title = title; self.symbol = symbol; self.enabled = enabled; self.perform = perform
    }
}

/// The views an app draws for a tool, by the tool's id: its button in the top row with the panels it opens, what it
/// draws over the page, and a row above the page. Each is handed the tool the screen made.
public struct PageToolViewContribution: Identifiable, Sendable {
    public let id: String
    public let button: @MainActor @Sendable (any PageTool) -> AnyView
    public let overlay: (@MainActor @Sendable (any PageTool) -> AnyView)?
    public let notice: (@MainActor @Sendable (any PageTool) -> AnyView)?
    public init(id: String, button: @escaping @MainActor @Sendable (any PageTool) -> AnyView,
                overlay: (@MainActor @Sendable (any PageTool) -> AnyView)? = nil,
                notice: (@MainActor @Sendable (any PageTool) -> AnyView)? = nil) {
        self.id = id; self.button = button; self.overlay = overlay; self.notice = notice
    }
}

/// The tools on the pages a reader screen shows, one of each the mounted plugins declare, made once for the screen. The
/// screen and its page viewer ask these, never a tool by name.
@MainActor public final class PageTools: ObservableObject {
    public struct Made {
        public let definition: PageToolDefinition
        public let tool: any PageTool
    }
    public let made: [Made]
    private var observations: [AnyCancellable] = []

    /// It publishes whenever a tool changes.
    public init(_ definitions: [PageToolDefinition], services: [Any] = []) {
        let context = PageToolContext(services: services)
        made = definitions.map { Made(definition: $0, tool: $0.make(context)) }
        observations = made.map { $0.tool.changes.sink { [weak self] in self?.objectWillChange.send() } }
    }

    /// The scripts a page that takes tools runs.
    public var scripts: [PageScript] { made.compactMap(\.definition.script) }
    public func receive(_ message: String, body: [String: Any]) {
        for made in made where made.definition.script?.message == message { made.tool.receive(body) }
    }
    public func show(_ file: ViewerFile?) { for made in made { made.tool.show(file) } }
    public func refresh() async { for made in made { await made.tool.refresh() } }
    public var contextMenu: [ToolMenuItem] { made.flatMap(\.tool.contextMenu) }
    public var mayLeave: Bool { made.allSatisfy(\.tool.mayLeave) }
    public var isTyping: Bool { made.contains { $0.tool.isTyping } }
    public var hasNotice: Bool { made.contains { $0.tool.hasNotice } }
    /// The tools' wishes for a table or notebook being opened: it opens as text when any tool wishes so.
    public func opening() -> (@MainActor @Sendable (Data, String, String) async -> Bool)? {
        let wishes = made.compactMap { $0.tool.opening() }
        guard !wishes.isEmpty else { return nil }
        return { data, ext, text in
            for wish in wishes where await wish(data, ext, text) { return true }
            return false
        }
    }
    /// The first tool that is also a `Service`, such as the one that adds a comment for a file action.
    public func first<Service>(_ type: Service.Type) -> Service? { made.lazy.compactMap { $0.tool as? Service }.first }
    /// Each tool with its app's views, in the order the plugins are mounted.
    public func views(_ views: [PageToolViewContribution]) -> [(tool: any PageTool, views: PageToolViewContribution)] {
        made.compactMap { made in views.first { $0.id == made.definition.id }.map { (made.tool, $0) } }
    }
}

/// A text field the keyboard guard knows by its identifier, and the keys that leave it.
public struct TypingField: Hashable, Sendable {
    public let identifier: String
    public let leavesOn: Set<UInt16>
    public init(identifier: String, leavesOn: Set<UInt16>) { self.identifier = identifier; self.leavesOn = leavesOn }
}

/// A typing field as a contribution.
public struct TypingFieldEntry: Identifiable, Sendable {
    public var id: String { field.identifier }
    public let field: TypingField
    public init(_ field: TypingField) { self.field = field }
}
