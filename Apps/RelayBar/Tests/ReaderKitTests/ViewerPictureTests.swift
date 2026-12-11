import PreviewSupport
import ReaderCore
import AppKit
import AVFoundation
import CompositionFixtures
import SwiftData
import SwiftUI
import WebKit
import XCTest
@testable import ReaderViews
@testable import ReaderKit

/// Pictures of the reader's window showing one file of each kind, light and dark, drawn off screen. Opted in with
/// `READER_SNAPSHOT_DIR`; Task 116 compares them before and after the viewer choice moved to one value.
@MainActor
final class ViewerPictureTests: XCTestCase {
  /// The files pictured, in the order they are shown, and the names their pictures take.
  static let files: [(name: String, picture: String)] = [
    ("Notes.md", "markdown"), ("Page.html", "html"), ("Readme.txt", "text"), ("Study.png", "image"),
    ("Clip.mp4", "video"), ("Cells.ipynb", "notebook"), ("Rows.csv", "table"),
    // A table the shared page refuses, which reads as text as before Task 116 (review of Task 116, finding A).
    ("Quoted.csv", "table-refused")
  ]

  /// Made-up files of each kind in a new folder.
  static func writeFiles(to root: URL) throws {
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let paragraphs = (1...6).map { "Paragraph \($0) of the notes. The tide came in early and the boats sat high." }
    try Data(("# Field notes\n\n## Morning\n\n" + paragraphs.joined(separator: "\n\n") + "\n\n## Evening\n\n- one\n- two\n")
      .utf8).write(to: root.appendingPathComponent("Notes.md"))
    try Data("""
      <!doctype html><title>Page</title><body style="font:15px system-ui;margin:32px"><h1>A plain page</h1>
      <p>Written by hand, with a <b>bold</b> word and a list.</p><ul><li>first</li><li>second</li></ul></body>
      """.utf8).write(to: root.appendingPathComponent("Page.html"))
    try Data("Plain text\nsecond line\n\tindented third line\n".utf8).write(to: root.appendingPathComponent("Readme.txt"))
    try PNGFixture.compressed.data().write(to: root.appendingPathComponent("Study.png"))
    try Data(Self.notebook.utf8).write(to: root.appendingPathComponent("Cells.ipynb"))
    try Data("name,count,note\nalpha,1,\"first, with a comma\"\nbeta,2,second\ngamma,3,third\n".utf8)
      .write(to: root.appendingPathComponent("Rows.csv"))
    try Data("size,label\n\"5\" screen,small\n\"7\" screen,large\n".utf8).write(to: root.appendingPathComponent("Quoted.csv"))
    try Self.writeVideo(to: root.appendingPathComponent("Clip.mp4"))
    for (index, file) in files.enumerated() {
      try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_700_000_000 + Double(index))],
                                            ofItemAtPath: root.appendingPathComponent(file.name).path)
    }
  }

  static let notebook = """
    {"cells": [
      {"cell_type": "markdown", "metadata": {}, "source": ["# Tide table\\n", "\\n", "Heights by hour."]},
      {"cell_type": "code", "metadata": {}, "execution_count": 1, "source": ["heights = [1.2, 2.4, 3.1]\\n", "max(heights)"],
       "outputs": [{"output_type": "execute_result", "execution_count": 1, "metadata": {}, "data": {"text/plain": ["3.1"]}}]},
      {"cell_type": "raw", "metadata": {}, "source": ["raw cell text"]}
    ], "metadata": {"language_info": {"name": "python"}}, "nbformat": 4, "nbformat_minor": 5}
    """

  /// A one-second video of a few solid frames, written with AVFoundation.
  static func writeVideo(to url: URL) throws {
    let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
    let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
      AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 320, AVVideoHeightKey: 180
    ])
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
      kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: 320,
      kCVPixelBufferHeightKey as String: 180
    ])
    writer.add(input)
    guard writer.startWriting() else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
    writer.startSession(atSourceTime: .zero)
    for frame in 0..<10 {
      while !input.isReadyForMoreMediaData { Thread.sleep(forTimeInterval: 0.005) }
      var buffer: CVPixelBuffer?
      CVPixelBufferCreate(nil, 320, 180, kCVPixelFormatType_32BGRA, nil, &buffer)
      guard let buffer else { throw CocoaError(.fileWriteUnknown) }
      CVPixelBufferLockBaseAddress(buffer, [])
      let bytes = CVPixelBufferGetBaseAddress(buffer)!.assumingMemoryBound(to: UInt8.self)
      for i in stride(from: 0, to: CVPixelBufferGetBytesPerRow(buffer) * 180, by: 4) {
        bytes[i] = 180; bytes[i + 1] = UInt8(90 + frame * 8); bytes[i + 2] = 60; bytes[i + 3] = 255
      }
      CVPixelBufferUnlockBaseAddress(buffer, [])
      adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: 10))
    }
    input.markAsFinished()
    let done = DispatchSemaphore(value: 0)
    writer.finishWriting { done.signal() }
    done.wait()
    guard writer.status == .completed else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
  }

  private func openLibrary() async throws -> (LibraryStore, ModelContainer) {
    let temporary = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let root = temporary.appendingPathComponent("Field notes")
    addTeardownBlock { try? FileManager.default.removeItem(at: temporary) }
    try Self.writeFiles(to: root)
    let model = try ModelContainer(for: LibraryRootRecord.self, FavoriteRecord.self,
      configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    let id = UUID()
    let bookmark = try root.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
    model.mainContext.insert(LibraryRootRecord(id: id, displayName: root.lastPathComponent, bookmarkData: bookmark))
    try model.mainContext.save()
    let suite = "ReaderViewers.\(UUID())"
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
    let store = LibraryStore(defaults: defaults, previews: ReaderComposition().startingWith(subfolders: false))
    await store.start(modelContext: model.mainContext)
    addTeardownBlock { await store.shutdown() }
    await store.openRecent(id)
    return (store, model)
  }

  private func webViews(in view: NSView) -> [WKWebView] {
    (view as? WKWebView).map { [$0] } ?? view.subviews.flatMap(webViews)
  }

  func testPictureEachViewer() async throws {
    guard let path = ProcessInfo.processInfo.environment["READER_SNAPSHOT_DIR"], !path.isEmpty else {
      throw XCTSkip("Set READER_SNAPSHOT_DIR to picture each viewer.")
    }
    QuietWindow.prepareTestProcess()
    let directory = URL(fileURLWithPath: path, isDirectory: true).appendingPathComponent("viewers")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let (store, catalog) = try await openLibrary()
    let host = NSHostingView(rootView: ReaderRootView(store: store, modelContainer: catalog))
    let window = QuietWindow(size: NSSize(width: 1100, height: 680), styleMask: [.titled, .fullSizeContentView])
    window.contentView = host
    window.orderInOffscreen()
    defer { window.orderOut(nil); window.contentView = nil }

    func settle() async throws {
      for _ in 0..<10 { host.layoutSubtreeIfNeeded(); try await Task.sleep(for: .milliseconds(60)) }
    }
    /// The window as drawn, with the page on show laid in where it sits: `cacheDisplay` leaves a page out.
    func record(_ name: String) async throws {
      host.layoutSubtreeIfNeeded()
      let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
      host.cacheDisplay(in: host.bounds, to: bitmap)
      let pages = webViews(in: host).filter { !$0.isHidden && $0.window != nil && $0.alphaValue > 0.5 }
      NSGraphicsContext.saveGraphicsState()
      NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
      for page in pages {
        let picture: NSImage? = await withCheckedContinuation { done in
          page.takeSnapshot(with: nil) { image, _ in done.resume(returning: image) }
        }
        guard let picture else { continue }
        let frame = page.convert(page.bounds, to: host)
        picture.draw(in: NSRect(x: frame.minX, y: host.isFlipped ? host.bounds.height - frame.maxY : frame.minY,
                                width: frame.width, height: frame.height))
      }
      NSGraphicsContext.restoreGraphicsState()
      let data = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
      try data.write(to: directory.appendingPathComponent("\(name).png"))
    }

    for (suffix, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
      window.appearance = NSAppearance(named: appearance)
      for file in Self.files {
        let photo = try XCTUnwrap(store.visiblePhotos.first { $0.name == file.name },
                                  "no \(file.name) among \(store.visiblePhotos.map(\.name))")
        store.showFile(photo)
        if PreviewKinds.isPage(photo) {
          let renderer = store.documentRenderer
          try await waitUntil(seconds: 10, failing: "\(file.name) is drawn") {
            renderer.isShowing(path: store.documentPath(photo), location: store.documentLocation)
          }
        } else if file.picture == "video" {
          try await waitUntil(seconds: 10, failing: "the video is ready") { store.playback.player != nil }
        } else {
          try await waitUntil(seconds: 10, failing: "the image is read") { !store.metadata.identity.isEmpty }
        }
        try await settle()
        try await record("\(file.picture)-\(suffix)")
      }
    }
    // With Notebook Preview and Table Preview off, each reads as text as it did before Task 116.
    try await store.previews.setPlugin(PreviewPlugins.notebook, enabled: false)
    try await store.previews.setPlugin(PreviewPlugins.table, enabled: false)
    for (suffix, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
      window.appearance = NSAppearance(named: appearance)
      for file in Self.files where ["notebook", "table"].contains(file.picture) {
        let photo = try XCTUnwrap(store.visiblePhotos.first { $0.name == file.name })
        store.showFile(store.visiblePhotos.first { $0.name == "Notes.md" }!)
        try await settle()
        store.showFile(photo)
        let renderer = store.documentRenderer
        try await waitUntil(seconds: 10, failing: "\(file.name) is drawn as text") {
          renderer.isShowing(path: store.documentPath(photo), location: store.documentLocation)
            && renderer.displayedDocument?.kind == .text
        }
        try await settle()
        try await record("\(file.picture)-off-\(suffix)")
      }
    }
  }
}

/// Which files the reader shows in its page viewer, for the pictures above.
@MainActor
enum PreviewKinds {
  static func isPage(_ photo: PhotoItem) -> Bool { !photo.format.isImage && !photo.format.isVideo }
}
