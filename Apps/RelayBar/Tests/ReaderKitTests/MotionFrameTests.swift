import AppKit
import CompositionFixtures
import HouseStyle
import SwiftData
import SwiftUI
import WebKit
import XCTest
@testable import ReaderViews
@testable import ReaderKit

/// How the reader's window moves when a file replaces another, checked off screen, and, opted in with
/// `MOTION_FRAMES_DIR`, recorded frame by frame for the task's verification record (Task 119).
@MainActor
final class MotionFrameTests: XCTestCase {
  private func solidPNG(_ color: NSColor, width: Int = 900, height: Int = 600) throws -> Data {
    let rep = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height,
      bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
      bytesPerRow: 0, bitsPerPixel: 0))
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    color.setFill()
    NSRect(x: 0, y: 0, width: width, height: height).fill()
    NSColor.white.withAlphaComponent(0.35).setFill()
    NSBezierPath(ovalIn: NSRect(x: width / 3, y: height / 4, width: width / 3, height: height / 2)).fill()
    NSGraphicsContext.restoreGraphicsState()
    return try XCTUnwrap(rep.representation(using: .png, properties: [:]))
  }

  private func openLibrary() async throws -> (LibraryStore, ModelContainer) {
    let temporary = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let root = temporary.appendingPathComponent("Field notes")
    addTeardownBlock { try? FileManager.default.removeItem(at: temporary) }
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    try solidPNG(NSColor(srgbRed: 0.25, green: 0.45, blue: 0.7, alpha: 1)).write(to: root.appendingPathComponent("Harbour.png"))
    try solidPNG(NSColor(srgbRed: 0.75, green: 0.45, blue: 0.25, alpha: 1), width: 600, height: 800)
      .write(to: root.appendingPathComponent("Cliff.png"))
    let first = (1...30).map { "Paragraph \($0) of the first notes. The tide came in early and the boats sat high." }
    let second = (1...30).map { "Paragraph \($0) of the second notes. A wind from the west, and the light went grey." }
    try Data(("# First notes\n\n" + first.joined(separator: "\n\n")).utf8).write(to: root.appendingPathComponent("First.md"))
    try Data(("# Second notes\n\n## Weather\n\n" + second.joined(separator: "\n\n")).utf8)
      .write(to: root.appendingPathComponent("Second.md"))
    let model = try ModelContainer(for: LibraryRootRecord.self, FavoriteRecord.self,
      configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    let id = UUID()
    let bookmark = try root.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
    model.mainContext.insert(LibraryRootRecord(id: id, displayName: root.lastPathComponent, bookmarkData: bookmark))
    try model.mainContext.save()
    let suite = "ReaderMotion.\(UUID())"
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

  private func splitViews(in view: NSView) -> [NSSplitView] {
    (view as? NSSplitView).map { [$0] } ?? view.subviews.flatMap(splitViews)
  }

  /// The colour at a point of the window as drawn now, as red, green and blue from 0 to 255.
  private func colour(of host: NSView, at point: NSPoint) throws -> (Int, Int, Int) {
    host.layoutSubtreeIfNeeded()
    let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
    host.cacheDisplay(in: host.bounds, to: bitmap)
    let scale = CGFloat(bitmap.pixelsWide) / host.bounds.width
    let colour = try XCTUnwrap(bitmap.colorAt(x: Int(point.x * scale), y: Int(point.y * scale))?.usingColorSpace(.sRGB))
    return (Int(colour.redComponent * 255), Int(colour.greenComponent * 255), Int(colour.blueComponent * 255))
  }

  /// With motion on, a file replacing another never leaves its place empty: an image stays whole while the next
  /// decodes and fades in over it, and a viewer of the other kind is kept as a picture until the new one is ready.
  func testTheFileBeforeStaysUntilTheNextIsReady() async throws {
    QuietWindow.prepareTestProcess()
    Motion.setting = .full
    addTeardownBlock { @MainActor in Motion.setting = .off }
    // The spinner's wait never ends here, so a slow decode or render cannot bring the spinner in: what is checked is
    // that the file before stays until the next is ready, however long that takes.
    let spinnerWait = Motion.spinnerWait
    // A stream nothing is sent on ends only when the task is cancelled. Not a sleep of the longest length: the
    // runtime of macOS 15 returns from one at once.
    Motion.spinnerWait = { _ in
      for await _ in AsyncStream<Void>(Void.self, { _ in }) {}
      try Task.checkCancellation()
    }
    addTeardownBlock { @MainActor in Motion.spinnerWait = spinnerWait }
    let (store, catalog) = try await openLibrary()
    let host = NSHostingView(rootView: ReaderRootView(store: store, modelContainer: catalog))
    let window = QuietWindow(size: NSSize(width: 1100, height: 680), styleMask: [.titled, .fullSizeContentView])
    window.appearance = NSAppearance(named: .aqua)
    window.contentView = host
    window.orderInOffscreen()
    defer { window.orderOut(nil); window.contentView = nil }
    func photo(_ name: String) throws -> PhotoItem { try XCTUnwrap(store.visiblePhotos.first { $0.name == name }) }
    func settle() async throws { for _ in 0..<10 { host.layoutSubtreeIfNeeded(); try await Task.sleep(for: .milliseconds(60)) } }
    // A point inside both images, in the top-left-origin space of the hosting view.
    let point = NSPoint(x: host.bounds.width * 0.35, y: host.bounds.height * 0.5)
    func isBlue(_ c: (Int, Int, Int)) -> Bool { c.2 > c.0 + 60 }
    func isOrange(_ c: (Int, Int, Int)) -> Bool { c.0 > c.2 + 60 }
    // Paper, or an image so faint over it that the place looks empty.
    func isPaper(_ c: (Int, Int, Int)) -> Bool { min(c.0, c.1, c.2) > 200 }

    store.showFile(try photo("Harbour.png"))
    try await waitUntil(seconds: 30, failing: "the first image is drawn") { isBlue(try colour(of: host, at: point)) }
    try await settle()
    store.showFile(try photo("Cliff.png"))
    var sawGap = false
    try await waitUntil(seconds: 30, every: .milliseconds(10), failing: "the next image arrives") {
      let now = try colour(of: host, at: point)
      if isPaper(now) { sawGap = true }
      return isOrange(now)
    }
    XCTAssertFalse(sawGap, "the image before stays until the next is over it")
    try await settle()

    // The folders column hidden and shown again within its slide ends shown.
    let split = try XCTUnwrap(splitViews(in: host).first)
    store.showsFolderOutline = false
    host.layoutSubtreeIfNeeded()
    try await Task.sleep(for: .milliseconds(60))
    store.showsFolderOutline = true
    host.layoutSubtreeIfNeeded()
    try await waitUntil(seconds: 10, failing: "the folders column comes back") {
      host.layoutSubtreeIfNeeded()
      return !split.isSubviewCollapsed(split.arrangedSubviews[0])
    }

    store.showFile(try photo("First.md"))
    for _ in 0..<5 {
      let now = try colour(of: host, at: point)
      XCTAssertTrue(isOrange(now), "the image stays while the document is prepared: \(now)")
      try await Task.sleep(for: .milliseconds(20))
    }
  }

  func testLibraryIconsKeepTheirDetailOnSelectionAndUsePluginSymbols() throws {
    let names = ["folder", "doc", "doc.text", "doc.richtext", "chevron.left.forwardslash.chevron.right",
                 "photo", "film", "server.rack", "globe", "display", "house", "safari"]
    let sheet = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 72 * names.count, pixelsHigh: 216,
      bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
      bytesPerRow: 0, bitsPerPixel: 0))
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: sheet)
    // NSImage caches its TIFF export. Draw the same instance again as an open row would.
    let original = HousePalette.form
    defer { HousePalette.apply(original) }
    let folder = try XCTUnwrap(LibraryIcon.image("folder"))
    let appearance = try XCTUnwrap(NSAppearance(named: .aqua))
    func redraw(_ form: HouseForm) throws -> Data {
      HousePalette.apply(form)
      let bitmap = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 48, pixelsHigh: 48,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 0))
      NSGraphicsContext.saveGraphicsState()
      defer { NSGraphicsContext.restoreGraphicsState() }
      NSGraphicsContext.current = try XCTUnwrap(NSGraphicsContext(bitmapImageRep: bitmap))
      appearance.performAsCurrentDrawingAppearance {
        NSColor.white.setFill()
        NSRect(origin: .zero, size: bitmap.size).fill()
        folder.draw(in: NSRect(origin: .zero, size: bitmap.size))
      }
      return Data(bytes: try XCTUnwrap(bitmap.bitmapData), count: bitmap.bytesPerRow * bitmap.pixelsHigh)
    }
    let paper = try redraw(.paper)
    XCTAssertNotEqual(paper, try redraw(.standard))
    XCTAssertEqual(paper, try redraw(.paper))

    for (index, name) in names.enumerated() {
      let image = try XCTUnwrap(LibraryIcon.image(name))
      let selected = try XCTUnwrap(LibraryIcon.image(name, selected: true))
      XCTAssertTrue(image === LibraryIcon.image(name))
      XCTAssertTrue(selected === LibraryIcon.image(name, selected: true))
      XCTAssertNotEqual(image.tiffRepresentation, selected.tiffRepresentation, name)
      for row in 0..<3 {
        let area = NSRect(x: index * 72, y: row * 72, width: 72, height: 72)
        let appearance = try XCTUnwrap(NSAppearance(named: row == 1 ? .darkAqua : .aqua))
        let inset: CGFloat = row == 2 ? 8 : 20
        let mark = try XCTUnwrap(LibraryIcon.image(name, size: row == 2 ? 28 : 16, selected: row == 0))
        appearance.performAsCurrentDrawingAppearance {
          (row == 0 ? NSColor.selectedContentBackgroundColor : HousePalette.paper.nsColor).setFill()
          area.fill()
          mark.draw(in: area.insetBy(dx: inset, dy: inset))
        }
        // Both sizes of the mark must keep its contrast at 16 pt in the sidebar and 28 pt in a mobile row.
        let x = Int(area.midX), y = sheet.pixelsHigh - Int(area.midY)
        let radius = Int(36 - inset)
        let samples = stride(from: -radius, through: radius, by: 1)
        let tones = try samples.flatMap { dy in
          try samples.map { dx in
            try XCTUnwrap(sheet.colorAt(x: x + dx, y: y + dy)?.usingColorSpace(.genericGray)).whiteComponent
          }
        }
        let range = try XCTUnwrap(tones.max()) - XCTUnwrap(tones.min())
        XCTAssertGreaterThan(range, 0.25, "\(name) row \(row)")
      }
    }
    XCTAssertTrue(LibraryIcon.image("network") === LibraryIcon.image("globe"))
    XCTAssertTrue(LibraryIcon.image("play.rectangle") === LibraryIcon.image("film"))
    let fallback = try XCTUnwrap(NSImage(systemSymbolName: "music.note", accessibilityDescription: nil))
    XCTAssertEqual(try XCTUnwrap(LibraryIcon.image("music.note")).tiffRepresentation, fallback.tiffRepresentation)
    if let path = ProcessInfo.processInfo.environment["MOTION_FRAMES_DIR"], !path.isEmpty {
      let directory = URL(filePath: path, directoryHint: .isDirectory)
      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
      try sheet.representation(using: .png, properties: [:])?.write(to: directory.appending(path: "artwork.png"))
    }
  }

  func testRecordTheReadersMotion() async throws {
    guard let path = ProcessInfo.processInfo.environment["MOTION_FRAMES_DIR"], !path.isEmpty else {
      throw XCTSkip("Set MOTION_FRAMES_DIR to record the reader's motion.")
    }
    QuietWindow.prepareTestProcess()
    addTeardownBlock { @MainActor in Motion.setting = .off }
    let directory = URL(fileURLWithPath: path, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let (store, catalog) = try await openLibrary()
    let host = NSHostingView(rootView: ReaderRootView(store: store, modelContainer: catalog))
    let window = QuietWindow(size: NSSize(width: 1100, height: 680), styleMask: [.titled, .fullSizeContentView])
    window.contentView = host
    window.orderInOffscreen()
    defer { window.orderOut(nil); window.contentView = nil }

    struct Shot { let millis: Int; let bitmap: NSBitmapImageRep; let pages: [NSRect]; let drawn: Bool }

    func snapshot(_ page: WKWebView) async -> NSImage? {
      await withCheckedContinuation { done in page.takeSnapshot(with: nil) { image, _ in done.resume(returning: image) } }
    }
    func visiblePages() -> [WKWebView] { webViews(in: host).filter { !$0.isHidden && $0.window != nil } }

    /// Frames every `step` from the moment `change` runs, for `span`.
    ///
    /// `cacheDisplay` leaves a page out, so pages are pictured with WebKit and laid in: when `target` names the page
    /// the change asks for, the page before is laid in until `target` reports it drawn, and the new page from then on,
    /// rising over `Motion.content` with the arriving curve, as the reader fades it in. Without a target the page
    /// pictured after the span is laid in at full strength wherever the page was. A page shows only where the frame
    /// has bare paper, so what the window draws over it, such as a notice or the picture held during a swap, stays.
    func record(_ name: String, span: Duration = .milliseconds(480), step: Duration = .milliseconds(30),
                target: (() -> Bool)? = nil, _ change: () -> Void) async throws {
      let before = await visiblePages().first.asyncMap(snapshot)
      let start = ContinuousClock.now
      change()
      var frames: [Shot] = []
      while ContinuousClock.now - start < span {
        let at = ContinuousClock.now - start
        host.layoutSubtreeIfNeeded()
        let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        frames.append(Shot(millis: Int(at.components.seconds * 1000 + at.components.attoseconds / 1_000_000_000_000_000),
                            bitmap: bitmap, pages: visiblePages().map { $0.convert($0.bounds, to: host) },
                            drawn: target?() ?? true))
        try await Task.sleep(until: start + step * frames.count, clock: .continuous)
      }
      let after = await visiblePages().first.asyncMap(snapshot)
      let drawnAt = frames.first(where: \.drawn)?.millis
      for (index, each) in frames.enumerated() {
        var layers: [(NSImage, CGFloat)] = []
        if target != nil, let drawnAt, each.drawn, let after {
          if let before { layers.append((before, 1)) }
          let progress = min(1, Double(each.millis - drawnAt) / (Motion.content * 1000))
          let eased = arriving(progress)
          layers.append((after, CGFloat(eased)))
        } else if target != nil {
          if let before { layers.append((before, 1)) }
        } else if let after {
          layers.append((after, 1))
        }
        // The page goes beneath what the window draws over it: it shows only where the frame has bare paper.
        let paged = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: paged)
        each.bitmap.draw(in: host.bounds)
        for page in each.pages {
          let rect = NSRect(x: page.minX, y: host.isFlipped ? host.bounds.height - page.maxY : page.minY,
                            width: page.width, height: page.height)
          for (picture, alpha) in layers where alpha > 0.01 {
            picture.draw(in: rect, from: .zero, operation: .sourceOver, fraction: alpha)
          }
        }
        NSGraphicsContext.restoreGraphicsState()
        let scale = CGFloat(each.bitmap.pixelsWide) / host.bounds.width
        if let shotBytes = each.bitmap.bitmapData, let pageBytes = paged.bitmapData,
           each.bitmap.bitsPerPixel == paged.bitsPerPixel, each.bitmap.bytesPerRow == paged.bytesPerRow {
          let step = each.bitmap.bitsPerPixel / 8, row = each.bitmap.bytesPerRow
          for page in each.pages {
            let x0 = max(0, Int(page.minX * scale)), x1 = min(each.bitmap.pixelsWide, Int(page.maxX * scale))
            let y0 = max(0, Int(page.minY * scale)), y1 = min(each.bitmap.pixelsHigh, Int(page.maxY * scale))
            guard x1 > x0 + 4, y1 > y0 + 4 else { continue }
            let corner = (y0 + 3) * row + (x0 + 3) * step
            let paper = (shotBytes[corner], shotBytes[corner + 1], shotBytes[corner + 2])
            for y in y0..<y1 {
              for x in x0..<x1 {
                let i = y * row + x * step
                if (shotBytes[i], shotBytes[i + 1], shotBytes[i + 2]) == paper {
                  for c in 0..<min(step, 4) { shotBytes[i + c] = pageBytes[i + c] }
                }
              }
            }
          }
        }
        let data = try XCTUnwrap(each.bitmap.representation(using: .png, properties: [:]))
        try data.write(to: directory.appendingPathComponent(String(format: "%@-%02d-%04dms.png", name, index, each.millis)))
      }
    }

    func settle() async throws {
      for _ in 0..<10 { host.layoutSubtreeIfNeeded(); try await Task.sleep(for: .milliseconds(60)) }
    }

    func photo(_ name: String) throws -> PhotoItem {
      try XCTUnwrap(store.visiblePhotos.first { $0.name == name }, "no \(name) among \(store.visiblePhotos.map(\.name))")
    }

    func waitForPage(_ name: String) async throws {
      let renderer = store.documentRenderer
      for _ in 0..<3_000 {  // 30 seconds or more, which only catch a hang
        if renderer.isShowing(path: store.documentPath(try photo(name)), location: store.documentLocation) { break }
        try await Task.sleep(for: .milliseconds(10))
      }
    }

    let imagesOnly = ProcessInfo.processInfo.environment["MOTION_IMAGES_ONLY"] == "1"
    for (setting, settingName) in [(Motion.Setting.full, "full"), (.reduced, "reduced")] {
      Motion.setting = setting
      for (suffix, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
        window.appearance = NSAppearance(named: appearance)
        let tag = "\(settingName)-\(suffix)"
        store.showFile(try photo("Harbour.png"))
        try await settle()
        try await record("image-\(tag)") { store.showFile(try! photo("Cliff.png")) }
        if imagesOnly { continue }
        try await settle()
        let first = try photo("First.md")
        try await record("kind-\(tag)", span: .milliseconds(900),
                         target: { store.documentRenderer.isShowing(path: store.documentPath(first), location: store.documentLocation) }) {
          store.showFile(first)
        }
        try await waitForPage("First.md")
        try await settle()
        try await record("kindback-\(tag)", span: .milliseconds(900)) { store.showFile(try! photo("Harbour.png")) }
        try await settle()
        store.showFile(try photo("First.md"))
        try await waitForPage("First.md")
        try await settle()
        let second = try photo("Second.md")
        try await record("document-\(tag)", span: .milliseconds(420),
                         target: { store.documentRenderer.isShowing(path: store.documentPath(second), location: store.documentLocation) }) {
          store.showFile(second)
        }
        try await settle()
        try await record("find-\(tag)", span: .milliseconds(360)) { store.documentRenderer.find.open() }
        store.documentRenderer.find.close()
        try await settle()
        try await record("notice-\(tag)", span: .milliseconds(300)) { store.showNotice("Copied the path") }
        try await settle()
        try await record("folders-\(tag)", span: .milliseconds(360)) { store.showsFolderOutline = false }
        store.showsFolderOutline = true
        try await settle()
        store.showFile(try photo("First.md"))
        try await waitForPage("First.md")
        try await settle()
      }
    }
  }
}

/// The arriving curve, `Motion.timing(.arrive)`, at `x` from 0 to 1.
private func arriving(_ x: Double) -> Double {
  var points: [Float] = [0, 0]
  let curve = Motion.timing(.arrive)
  var c1: [Float] = [0, 0], c2: [Float] = [0, 0]
  curve.getControlPoint(at: 1, values: &c1)
  curve.getControlPoint(at: 2, values: &c2)
  points = c1 + c2
  let (x1, y1, x2, y2) = (Double(points[0]), Double(points[1]), Double(points[2]), Double(points[3]))
  func bezier(_ t: Double, _ a: Double, _ b: Double) -> Double { 3 * (1 - t) * (1 - t) * t * a + 3 * (1 - t) * t * t * b + t * t * t }
  var low = 0.0, high = 1.0
  for _ in 0..<40 { let mid = (low + high) / 2; if bezier(mid, x1, x2) < x { low = mid } else { high = mid } }
  return bezier((low + high) / 2, y1, y2)
}

private extension Optional {
  func asyncMap<T>(_ transform: (Wrapped) async -> T?) async -> T? {
    guard let self else { return nil }
    return await transform(self)
  }
}
