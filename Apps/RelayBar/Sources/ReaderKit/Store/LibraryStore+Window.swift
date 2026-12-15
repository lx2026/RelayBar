import DocumentReview
import Foundation

/// The reader's window can close while the reader goes on, as the separate reader app went on after its window closed.
/// Everything the store holds stays: the folder and the file on show, Rendered or Source, the find and library search
/// text, Select mode's selection, the Trash undo history and a comment being written. Work that was running finishes.
extension LibraryStore {
  /// Whether the start page is on show: no folder is open, or one is kept behind it.
  public var showsStartPage: Bool { activeRootID == nil || startPageCoversLibrary }

  /// The window closed. Video and sound pause, a notice waits for the window, a remote document is not polled while
  /// nobody can see it, and the full-screen viewer ends, as it ends whenever its window leaves full screen.
  public func windowDidClose() {
    isWindowShown = false
    fullScreenDidChange(false)
    playback.pause()
    documentRenderer.windowDidClose()
    stopNoticeTimer()
  }

  /// The window is on show again: a waiting notice starts its seven seconds.
  public func windowDidShow() {
    guard !isWindowShown else { return }
    isWindowShown = true
    documentRenderer.windowDidShow()
    startNoticeTimer()
  }

  /// Remote Files… after the window was closed: the start page, with the focus in its field, over the folder that
  /// was on show, which the start page lists first. Opening that folder returns to it as it was left. While a file
  /// operation runs or a comment is being written, nothing changes.
  public func showStartPageKeepingLibrary() {
    guard canLeaveForStartPage else { return }
    if activeRootID != nil { startPageCoversLibrary = true }
    presentOpenChooser()
  }

  /// Whether `library` is the folder kept behind the start page.
  public func isCoveredLibrary(_ library: QuickOpenRow.Library) -> Bool {
    guard startPageCoversLibrary, let key = recentLibraryKey else { return false }
    switch library {
    case .local(let id): return !isRemote && id.uuidString == key
    case .remote(let location): return isRemote && Self.remoteRecentKey(location).isSamePath(key)
    }
  }
}
