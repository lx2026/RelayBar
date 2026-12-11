import DocumentReview
import AppKit
import Foundation
import PreviewSupport
import WebKit

/// The document WebKit committed, with the bytes it was drawn from, for the comments layer.
public struct DisplayedDocument: Equatable, Sendable {
  /// Changes with every page load, so a reload of the same file is told apart.
  public let id: UUID
  public let location: DocumentLocation
  public let path: String
  public let data: Data
  public let kind: CommentPageKind
  /// A notebook or a table its plugin renders, shown rendered or behind Source; false when it reads as text.
  public let rendersStructured: Bool

  /// `formattedJSON`: the page shows the JSON re-indented, so a passage is placed by its words, as on an HTML page.
  init(location: DocumentLocation, path: String, data: Data, showsSource: Bool, positioned: String?, formattedJSON: Bool = false,
       rendersStructured: Bool = false) {
    id = UUID(); self.location = location; self.path = path; self.data = data
    self.rendersStructured = rendersStructured
    let ext = (path as NSString).pathExtension.lowercased()
    if let positioned, !showsSource { kind = .markdown(positioned: positioned) }
    else if !showsSource, PreviewFileTypes.html.contains(ext) || formattedJSON { kind = .html }
    else { kind = .text }
  }

  /// The view a comment made on this page records: text and Source show the file's own text.
  public var view: CommentView { kind == .text ? .source : .rendered }
}

/// The renderer's web view. Its page menu can carry items of the reader's own, such as Add Comment.
final class ReaderDocumentWebView: WKWebView {
  var extraMenuItems: (() -> [NSMenuItem])?
  override func willOpenMenu(_ menu: NSMenu, with event: NSEvent) {
    super.willOpenMenu(menu, with: event)
    guard let items = extraMenuItems?(), !items.isEmpty else { return }
    if !menu.items.isEmpty { menu.insertItem(.separator(), at: 0) }
    for item in items.reversed() { menu.insertItem(item, at: 0) }
  }

  /// The menu bar, for a test to give its own.
  var commandMenu: () -> NSMenu? = { NSApp.mainMenu }

  /// A shortcut of one of the app's own commands, pressed while the page has the focus, goes to the menu bar at once.
  /// WebKit sends every key to the page's process first and acts on a shortcut only when the answer is back; letters
  /// typed meanwhile go the same way and are lost, as after Find…, which holds letters for its field only once it has
  /// run. Copy, Select All and the other editing keys have no target of their own and stay WebKit's.
  override func performKeyEquivalent(with event: NSEvent) -> Bool {
    if window?.firstResponder === self, let menu = commandMenu(), Self.hasOwnCommand(for: event, in: menu),
       menu.performKeyEquivalent(with: event) { return true }
    return super.performKeyEquivalent(with: event)
  }

  private static func hasOwnCommand(for event: NSEvent, in menu: NSMenu) -> Bool {
    let key = event.charactersIgnoringModifiers?.lowercased()
    return menu.items.contains { item in
      if let submenu = item.submenu { return hasOwnCommand(for: event, in: submenu) }
      return item.target != nil && !item.keyEquivalent.isEmpty && item.keyEquivalent.lowercased() == key
    }
  }
}
