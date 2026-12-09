import Combine
import CoreGraphics
import DocumentReview
import Foundation
import SwiftUI

/// A script a page tool runs in the reader's own content world, and the names of the messages it sends back.
public struct PageScript: Sendable {
    public let source: String
    public let messages: [String]
    public init(source: String, messages: [String]) { self.source = source; self.messages = messages }
}

/// A tool on a page, such as Comments: what it attaches to, how it is made and the views it draws.
public struct PageToolContribution: Identifiable, Sendable {
    public let id: String
    public let viewers: Set<ViewerID>
    /// nil: every kind of those viewers whose capabilities include `.comments`.
    public let kinds: (@Sendable (FileKindID) -> Bool)?
    /// For a WebKit host; a host without a web view ignores it.
    public let script: PageScript?
    /// Makes the tool with its views bound to it.
    public let make: @MainActor @Sendable (PageToolContext) -> MadePageTool

    /// A tool of type `Tool` and the views its contribution draws for it, each handed the tool it was made with, so
    /// no view looks the tool up or casts it.
    public init<Tool: PageTool & SendableMetatype>(id: String, viewers: Set<ViewerID>, kinds: (@Sendable (FileKindID) -> Bool)? = nil,
                                script: PageScript? = nil, make: @escaping @MainActor @Sendable (PageToolContext) -> Tool,
                                views: PageToolViews<Tool> = PageToolViews()) {
        self.id = id; self.viewers = viewers; self.kinds = kinds; self.script = script
        self.make = { context in
            let tool = make(context)
            return MadePageTool(tool: tool, overlay: views.overlay.map { view in { view(tool) } },
                                toolbar: views.toolbar.map { view in { view(tool) } },
                                sheet: views.sheet.map { view in { view(tool, $0) } })
        }
    }
}

/// The views a tool's contribution draws, typed to the tool it made.
public struct PageToolViews<Tool: PageTool>: Sendable {
    /// Drawn over the page while the tool's `showsOverlay` is true, such as a comment being written.
    public var overlay: (@MainActor @Sendable (Tool) -> AnyView)?
    /// The tool's control in the top row, drawn in place of its plain toolbar items; it may carry its own popover, as
    /// the Comments button carries the list.
    public var toolbar: (@MainActor @Sendable (Tool) -> AnyView)?
    /// A sheet the tool asks for, by the request it made; mobile presents it.
    public var sheet: (@MainActor @Sendable (Tool, ToolSheet) -> AnyView)?
    public init(overlay: (@MainActor @Sendable (Tool) -> AnyView)? = nil, toolbar: (@MainActor @Sendable (Tool) -> AnyView)? = nil,
                sheet: (@MainActor @Sendable (Tool, ToolSheet) -> AnyView)? = nil) {
        self.overlay = overlay; self.toolbar = toolbar; self.sheet = sheet
    }
}

/// A tool as the host holds it: the tool, and its contribution's views already bound to it.
@MainActor public struct MadePageTool {
    public let tool: any PageTool
    public let overlay: (@MainActor () -> AnyView)?
    public let toolbar: (@MainActor () -> AnyView)?
    public let sheet: (@MainActor (ToolSheet) -> AnyView)?
    public init(tool: any PageTool, overlay: (@MainActor () -> AnyView)? = nil, toolbar: (@MainActor () -> AnyView)? = nil,
                sheet: (@MainActor (ToolSheet) -> AnyView)? = nil) {
        self.tool = tool; self.overlay = overlay; self.toolbar = toolbar; self.sheet = sheet
    }
}

/// A sheet a tool asks the host to present, such as a comment's editor on mobile.
public struct ToolSheet: Identifiable, Hashable, Sendable {
    public let id: String
    public init(id: String) { self.id = id }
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
    /// The contribution's overlay is drawn while this is true.
    var showsOverlay: Bool { get }
    /// The sheet the tool wants presented; the host presents the contribution's sheet for it and calls `dismiss`.
    var sheet: ToolSheet? { get }
    func dismiss(_ sheet: ToolSheet)
    /// nil: the person may leave.
    var leaveGuard: LeaveGuard? { get }
    var editing: EditingFocus? { get }
    var changes: AnyPublisher<Void, Never> { get }
}

public extension PageTool {
    var showsOverlay: Bool { false }
    var sheet: ToolSheet? { nil }
    func dismiss(_ sheet: ToolSheet) {}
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
