/// Where the reader's keys go, one rule for both apps: an action's key at the viewer (`KeyPlace.viewer`), at the
/// document (`KeyPlace.document`), or a shortcut no menu item carries. Each app reads the state of its own screen and
/// asks this rule; neither leaves it to the system to decide which of two takers wins.
///
/// No key of the reader is taken while text is typed, whatever has the focus: a field of the app, the comment editor,
/// the find field, or a field inside a page (`PageTyping`). A viewer's keys reach only an image or a video on show. A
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
    /// Text input has the focus, in the app or inside a page.
    public var typing: Bool
    /// A web view has the focus: RelayBar's window may show one that is not a document's. Mobile's reader shows none.
    public var webViewFocused: Bool

    public init(showing: Showing, typing: Bool, webViewFocused: Bool = false) {
        self.showing = showing; self.typing = typing; self.webViewFocused = webViewFocused
    }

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
