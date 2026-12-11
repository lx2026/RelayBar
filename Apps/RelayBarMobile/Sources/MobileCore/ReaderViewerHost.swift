import CoreGraphics
import DocumentReview
import Foundation
import HouseStyle
import ReaderCore
import SwiftUI

/// What the reader screen gives the view of the viewer on show beyond `ViewerChrome`: the file's place and services,
/// the find bar and the tools on the page, links followed and the place read, and the screen gallery's stand-ins.
package struct ReaderViewerHost {
  package let path: String
  package let files: (any RemoteFiles)?
  /// Changes when the host's connection does, so a page is drawn again.
  package let filesGeneration: Int
  package let host: String
  package let find: ReaderFind
  /// Comments on the page on show, told each page as it is drawn.
  package let comments: ReaderComments
  package let typing: PageTyping
  /// The search highlights to draw, while they are not cleared.
  package let marks: ReaderMarks?
  package let form: HouseForm
  /// Whether the host's web pages may load internet resources, and turning that over.
  package let internet: Bool
  package let toggleInternet: () -> Void
  package let scripts: Bool
  package let follow: (ReaderLink) -> Void
  package let save: (ReadingPosition, String?) -> Void
  package let fail: (String) -> Void
  /// "On this page", and whether it has rows to show beside the file.
  package let outline: () -> AnyView
  package let hasOutline: Bool
  /// The video fetched for the player, the bytes fetched so far, fetching it and stopping.
  package let playback: URL?
  package let fetched: Int64?
  package let play: () -> Void
  package let cancel: () -> Void
  package let galleryOutline: Bool
  package let galleryImage: CGImage?
  package let galleryFetched: Int64?
  package init(
    path: String,
    files: (any RemoteFiles)?,
    filesGeneration: Int,
    host: String,
    find: ReaderFind,
    comments: ReaderComments,
    typing: PageTyping,
    marks: ReaderMarks?,
    form: HouseForm,
    internet: Bool,
    toggleInternet: @escaping () -> Void,
    scripts: Bool,
    follow: @escaping (ReaderLink) -> Void,
    save: @escaping (ReadingPosition, String?) -> Void,
    fail: @escaping (String) -> Void,
    outline: @escaping () -> AnyView,
    hasOutline: Bool,
    playback: URL?,
    fetched: Int64?,
    play: @escaping () -> Void,
    cancel: @escaping () -> Void,
    galleryOutline: Bool,
    galleryImage: CGImage?,
    galleryFetched: Int64?
  ) {
    self.path = path
    self.files = files
    self.filesGeneration = filesGeneration
    self.host = host
    self.find = find
    self.comments = comments
    self.typing = typing
    self.marks = marks
    self.form = form
    self.internet = internet
    self.toggleInternet = toggleInternet
    self.scripts = scripts
    self.follow = follow
    self.save = save
    self.fail = fail
    self.outline = outline
    self.hasOutline = hasOutline
    self.playback = playback
    self.fetched = fetched
    self.play = play
    self.cancel = cancel
    self.galleryOutline = galleryOutline
    self.galleryImage = galleryImage
    self.galleryFetched = galleryFetched
  }
}

extension EnvironmentValues {
  @Entry package var readerViewerHost: ReaderViewerHost?
}

package struct ReaderMarks: Hashable {
  package let words: [String]
  package let line: Int
  package init(words: [String], line: Int) { self.words = words; self.line = line }
}

extension EnvironmentValues {
  @Entry package var readerMarks: ReaderMarks?
}
