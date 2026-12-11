/// Where the reader's keys go, one rule for both apps: an action's key at the viewer (`KeyPlace.viewer`), at the
/// document (`KeyPlace.document`), or a shortcut no menu item carries. Each app reads the state of its own screen and
/// asks this rule; neither leaves it to the system to decide which of two takers wins.
///
/// No key of the reader is taken while text is typed, whatever has the focus: a field of the app, the comment editor,
/// the find field, or a field inside a page (`PageTyping`) while that page's web view has the focus: a page keeps its
/// focused field when the focus moves to the list, and the keys are the list's again. A viewer's keys reach only an image or a video on show. A
/// document's keys reach whatever is on show but a web page drawn from a file's own HTML, which takes its own keys,
/// and never a web view other than a document's while it has the focus; the action then says whether it can act.
public struct ReaderKeyRoute: Equatable, Sendable {
    /// What the reader has on show.
    public enum Showing: Equatable, Sendable {
        /// Nothing, or something that is neither a viewer's nor a document's, such as a folder.
        case nothing
        /// An image or a video, which the viewer shows.
        case media
        /// A rendered page, a text file or a PDF.
        case document
        /// A web page drawn from the file's own HTML, which takes its own keys.
        case webPage
    }

    public var showing: Showing
    /// Text input has the focus in the app: a field, the comment editor or the find field.
    public var appTyping: Bool
    /// A field inside the page on show has the page's focus (`PageTyping`).
    public var pageTyping: Bool
    /// The page's web view has the keyboard.
    public var pageFocused: Bool
    /// A web view has the focus: RelayBar's window may show one that is not a document's. Mobile's reader shows none.
    public var webViewFocused: Bool

    public init(showing: Showing, typing: Bool, pageTyping: Bool = false, pageFocused: Bool = false,
                webViewFocused: Bool = false) {
        self.showing = showing; self.appTyping = typing; self.pageTyping = pageTyping; self.pageFocused = pageFocused
        self.webViewFocused = webViewFocused
    }

    /// Text is typed: in the app, or in a field inside the page while its web view has the keyboard.
    public var typing: Bool { appTyping || (pageTyping && pageFocused) }

    /// Whether an action's key at `place` reaches it. The rule names the viewer and the document; the other places
    /// are the Mac window's own, which reach as its tree, grid and list decide, and never while text is typed.
    public func reaches(_ place: KeyPlace) -> Bool {
        guard !typing else { return false }
        switch place {
        case .viewer: return showing == .media && !webViewFocused
        case .document: return showing != .webPage && !(webViewFocused && showing != .document)
        default: return true
        }
    }

    /// Whether a shortcut no menu item carries reaches the screen: never while text is typed.
    public var shortcutsReach: Bool { !typing }
}
