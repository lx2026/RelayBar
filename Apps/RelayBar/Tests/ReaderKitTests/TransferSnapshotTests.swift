import AppKit
import SwiftUI
import XCTest
@testable import ReaderViews
@testable import ReaderKit

/// The one operation strip while a file goes up, while a folder comes down and after a failure, and the notice with
/// Undo while a remote Delete waits. The rows are checked always; PNGs, light and dark, only when
/// `READER_SNAPSHOT_DIR` is set.
@MainActor
final class TransferSnapshotTests: XCTestCase {
  func testStripAndUndoNotice() async throws {
    let store = makeRemoteStore()
    addTeardownBlock { await store.shutdown() }
    let cases: [(String, FileTransfer?, String?)] = [
      ("uploading", FileTransfer(kind: .upload, name: "report.pdf",
                                 progress: RemoteTransferProgress(completed: 1_400_000, total: 3_200_000)), nil),
      ("downloading", FileTransfer(kind: .download, name: "photos",
                                   progress: RemoteTransferProgress(completed: 48_000_000, total: nil)), nil),
      ("failed", FileTransfer(kind: .upload, name: "report.pdf", progress: RemoteTransferProgress(completed: 0, total: 3_200_000),
                              phase: .failed("Permission denied")), nil),
      ("undo", nil, "Deleting 2 files…"),
    ]
    let expected = ["uploading": "Uploading report.pdf 43% · 1.4 MB of 3.2 MB", "downloading": "Downloading photos 48 MB",
                    "failed": "Couldn’t upload report.pdf · Permission denied"]
    for (name, transfer, notice) in cases {
      store.transfers.transfer = transfer
      if let notice { store.showNotice(notice, action: "Undo") } else { store.dismissNotice() }
      if let transfer {
        let shown = transfer.failure.map { "\(transfer.title) · \($0)" } ?? "\(transfer.title) \(transfer.bytes)"
        XCTAssertEqual(shown, expected[name])
      } else {
        XCTAssertEqual(store.notice?.actionTitle, "Undo")
      }
      let view = ZStack(alignment: .bottom) {
        VStack(spacing: 0) {
          Spacer()
          if store.transfers.transfer != nil { OperationStrip(store: store) }
        }
        if let notice = store.notice {
          NoticeView(notice: notice, store: store).padding(.bottom, 16).padding(.horizontal, ReaderMetrics.inset)
        }
      }
      .frame(width: 640, height: 160).background(ReaderPalette.paper).observingParts(of: store)
      let window = QuietWindow(size: NSSize(width: 640, height: 160))
      let host = NSHostingView(rootView: view)
      window.contentView = host
      window.orderInOffscreen()
      defer { window.orderOut(nil); window.contentView = nil }
      try await record(host, window, name)
    }
  }

  private func record(_ view: NSView, _ window: NSWindow, _ name: String) async throws {
    guard let path = ProcessInfo.processInfo.environment["READER_SNAPSHOT_DIR"], !path.isEmpty else { return }
    let directory = URL(fileURLWithPath: path)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    for (label, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
      window.appearance = NSAppearance(named: appearance)
      try await Task.sleep(for: .milliseconds(200))
      view.layoutSubtreeIfNeeded()
      let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
      view.cacheDisplay(in: view.bounds, to: bitmap)
      try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
        .write(to: directory.appendingPathComponent("reader-100-strip-\(name)-\(label).png"))
      XCTAssertFalse(window.isKeyWindow)
      XCTAssertLessThan(window.frame.maxX, -50_000)
    }
  }
}
