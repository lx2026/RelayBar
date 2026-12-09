import Combine
import CoreGraphics
import DocumentReview
import Foundation

/// A script a page tool runs in the reader's own content world, and the names of the messages it sends back.
public struct PageScript: Sendable {
    public let source: String
    public let messages: [String]
    public init(source: String, messages: [String]) { self.source = source; self.messages = messages }
}

/// A tool on a page, such as Comments: what it attaches to and how it is made.
public struct PageToolContribution: Identifiable, Sendable {
    public let id: String
    public let viewers: Set<ViewerID>
    /// nil: every kind of those viewers whose capabilities include `.comments`.
    public let kinds: (@Sendable (FileKindID) -> Bool)?
    /// For a WebKit host; a host without a web view ignores it.
    public let script: PageScript?
    public let make: @MainActor @Sendable (PageToolContext) -> any PageTool
    public init(id: String, viewers: Set<ViewerID>, kinds: (@Sendable (FileKindID) -> Bool)? = nil, script: PageScript? = nil,
                make: @escaping @MainActor @Sendable (PageToolContext) -> any PageTool) {
        self.id = id; self.viewers = viewers; self.kinds = kinds; self.script = script; self.make = make
    }
}

/// What a tool is given when it is made.
@MainActor public struct PageToolContext {
    public let actions: any FileActionHost
    public let report: @MainActor (Error) -> Void
    public init(actions: any FileActionHost, report: @escaping @MainActor (Error) -> Void) {
        self.actions = actions; self.report = report
    }
}

/// The page on show, as a tool sees it.
public struct ShownPage: Hashable, Sendable {
    public let file: ViewerFile
    /// The text the page was drawn from.
    public let text: String?
    public let view: CommentView
    public init(file: ViewerFile, text: String?, view: CommentView) { self.file = file; self.text = text; self.view = view }
}

/// The person's selection on the page.
public struct PageSelection {
    public let selection: CommentPageReport.Selection
    public init(_ selection: CommentPageReport.Selection) { self.selection = selection }
}

/// A tool's wish about how a file opens, such as a table whose open comment only its text holds.
public enum OpeningHint: Sendable { case asText }

/// Finds a tool's marks on the page, whatever draws it: WebKit or PDFKit.
@MainActor public protocol CommentAnchoring: AnyObject {
    func selection() async -> CommentPageReport.Selection?
    /// Finds each comment on the page by the shared rule and marks it; returns where each one is.
    func locate(_ comments: [ReaderComment], shown: CommentView) async -> [String: CommentPageReport.Geometry]
    func clearMarks()
    /// The lines of the document's own source a passage spans, where it has source lines.
    func lines(for place: PagePlace, quote: String) -> CommentLineRange?
}

/// Where page tools attach: the page viewer, and any viewer with a page of its own.
@MainActor public protocol PageToolHost: AnyObject {
    var shownPage: ShownPage? { get }
    var pageChanges: AnyPublisher<ShownPage?, Never> { get }
    var selection: PageSelection? { get }
    var anchoring: any CommentAnchoring { get }
    /// Calls into the tool's script for the page on show; a reply for an earlier page is dropped.
    func call(tool: String, _ body: String, arguments: [String: Any]) async -> Any?
    /// Asked as a file opens.
    var openingHint: (@MainActor (ShownPage) -> Task<OpeningHint?, Never>?)? { get set }
}

/// A button a tool adds to the top row.
public struct ToolbarItemModel: Identifiable, Sendable {
    public let id: String
    public let symbol: String
    public let count: Int?
    public let help: String
    public let action: @MainActor @Sendable () -> Void
    public init(id: String, symbol: String, count: Int? = nil, help: String, action: @escaping @MainActor @Sendable () -> Void) {
        self.id = id; self.symbol = symbol; self.count = count; self.help = help; self.action = action
    }
}

/// A view a tool draws over the page, by the id of the app's view contributed with the tool.
public struct ToolOverlay: Hashable, Sendable {
    public let viewID: String
    public init(viewID: String) { self.viewID = viewID }
}

/// A text field of a tool has the focus: Undo means Undo Typing.
public struct EditingFocus: Hashable, Sendable {
    public let field: TypingField
    public let canRedo: Bool
    public init(field: TypingField, canRedo: Bool) { self.field = field; self.canRedo = canRedo }
}

@MainActor public protocol PageTool: AnyObject {
    func attach(_ host: any PageToolHost)
    func detach()
    func receive(_ message: String, body: [String: Any])
    /// Added to the top of the page's context menu.
    var contextMenu: [ToolMenuItem] { get }
    var toolbar: [ToolbarItemModel] { get }
    var overlay: ToolOverlay? { get }
    /// nil: the person may leave.
    var leaveGuard: LeaveGuard? { get }
    var editing: EditingFocus? { get }
    var changes: AnyPublisher<Void, Never> { get }
}

public struct LeaveGuard: Sendable {
    public let mayLeave: Bool
    public init(mayLeave: Bool) { self.mayLeave = mayLeave }
}

public struct ToolMenuItem: Identifiable, Sendable {
    public let id: String
    public let title: String
    public let enabled: Bool
    public let perform: @MainActor @Sendable () -> Void
    public init(id: String, title: String, enabled: Bool, perform: @escaping @MainActor @Sendable () -> Void) {
        self.id = id; self.title = title; self.enabled = enabled; self.perform = perform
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
