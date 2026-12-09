import DocumentReview
import HouseStyle
import MobileCore
import PDFKit
import SwiftUI

/// A PDF in the reader (Task 118): PDFKit's view of continuous vertical pages with pinch zoom, on the reader's paper,
/// with no toolbar or thumbnails. A locked or damaged file says so in place of the pages, and the reader's Share and
/// Save to Files stay in its menu.
struct PDFPane: View {
  @ObservedObject var model: ReaderPDF
  let form: HouseForm
  let follow: (ReaderLink) -> Void
  /// Told when the first page is drawn, so the file before can give way to it (Task 119).
  let shown: () -> Void

  var body: some View {
    if let failure = model.failure {
      Text(failure).padding(20).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onAppear(perform: shown)
    } else if let reading = model.reading {
      #if os(iOS)
        PDFPages(model: model, form: form, follow: follow)
          .accessibilityValue(model.capsule.value ?? "")
          .overlay { PageCapsuleView(model.capsule, font: .footnote) }
          // Ready once PDFKit has drawn the first page, or after the spinner's wait at most, so the file before
          // never gives way to blank paper (Task 119).
          .task(id: ObjectIdentifier(reading)) {
            if let first = reading.document.page(at: 0) {
              _ = await reading.waitUntilDrawn(first, timeout: .milliseconds(Int(Motion.spinnerDelay * 1000)))
            }
            if !Task.isCancelled { shown() }
          }
      #else
        PDFPictures(model: model).onAppear(perform: shown)
          .overlay { PageCapsuleView(model.capsule, font: .footnote) }
      #endif
    }
  }
}

#if os(iOS)
  /// PDFKit's view with the reader's paper around the pages; a link is followed only as a link in a host's page is.
  private struct PDFPages: UIViewRepresentable {
    @ObservedObject var model: ReaderPDF
    let form: HouseForm
    let follow: (ReaderLink) -> Void

    func makeCoordinator() -> Links { Links() }

    func makeUIView(context: Context) -> ReaderPagesView {
      let view = ReaderPagesView()
      view.delegate = context.coordinator
      view.document = model.reading?.document
      context.coordinator.observe(view, model: model)
      model.marks = { [weak view] current, matches, reveal in
        guard let view else { return }
        for match in matches { match.color = UIColor.systemYellow.withAlphaComponent(0.45) }
        let place = reveal ? nil : PDFPlace(view, fit: view.fit)
        view.highlightedSelections = matches.isEmpty ? nil : matches
        view.currentSelection = current
        if let current, reveal { view.go(to: current) }
        place?.restore(in: view)
      }
      model.jump = { [weak view] entry in
        guard let view, let page = view.document?.page(at: entry.page) else { return }
        if let point = entry.point { view.go(to: PDFDestination(page: page, at: point)) } else { view.go(to: page) }
      }
      return view
    }

    func updateUIView(_ view: ReaderPagesView, context: Context) {
      context.coordinator.follow = follow
      view.backgroundColor = HousePalette.paper.uiColor(in: form)
      if view.document !== model.reading?.document {
        // The same file read again after it changed keeps its page and zoom.
        let place = model.keepsPlace ? PDFPlace(view, fit: view.fit) : nil
        view.document = model.reading?.document
        place?.restore(in: view)
        model.remark()
      }
    }

    /// PDFKit's view of continuous vertical pages, each PDF opened fitted to the width and fitted again as the width
    /// changes until the person pinches it (`PDFFit`), as in RelayBar.
    final class ReaderPagesView: PDFView {
      let fit = PDFFit(margins: nil)
      private var fittedWidth: CGFloat = 0
      private var opening = false

      override init(frame: CGRect) {
        super.init(frame: frame)
        displayMode = .singlePageContinuous
        displayDirection = .vertical
        displaysPageBreaks = true
        // PDFKit makes a page's view as it scrolls into sight; its long press is switched off there too. The centre
        // drops the observation when this view goes.
        NotificationCenter.default.addObserver(
          self, selector: #selector(pagesShown), name: .PDFViewVisiblePagesChanged, object: self)
      }

      @objc private func pagesShown() { Self.quietenLongPress(in: self) }

      /// A long press that would start on a link is refused, whatever PDFKit names it: PDFView is its own gesture
      /// recognizers' delegate, and the view a recognizer is on is asked too. A tap on a link still reaches `Links`.
      override func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
        if recognizer is UILongPressGestureRecognizer, isOnLink(recognizer.location(in: self)) { return false }
        return super.gestureRecognizerShouldBegin(recognizer)
      }

      private func isOnLink(_ point: CGPoint) -> Bool {
        guard let page = page(for: point, nearest: false) else { return false }
        return PDFReading.isLink(at: convert(point, to: page), on: page)
      }

      required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

      override var document: PDFDocument? {
        didSet {
          guard document !== oldValue else { return }
          opening = document != nil
          fittedWidth = 0
          fitToWidth()
        }
      }

      override func layoutSubviews() {
        super.layoutSubviews()
        fitToWidth()
        Self.quietenLongPress(in: self)
      }

      /// PDFKit on iOS has a long press of its own on a page's annotations, links among them
      /// (`_PDFKitGestureNameAnnotationLongPress`), which does not go through the delegate a tap does. A PDF from a host
      /// is untrusted, so the press is switched off wherever PDFKit adds it; a tap on a link still reaches `Links`.
      static func quietenLongPress(in view: UIView) {
        for recognizer in view.gestureRecognizers ?? [] where recognizer.isEnabled {
          if recognizer.name?.contains("AnnotationLongPress") == true { recognizer.isEnabled = false }
        }
        for child in view.subviews { quietenLongPress(in: child) }
      }

      private func fitToWidth() {
        guard document != nil else { return }
        let width = bounds.width
        guard opening || abs(width - fittedWidth) > 0.5 else { return }
        guard opening ? fit.reset(self, width: width) : fit.refit(self, width: width) else { return }
        fittedWidth = width
        if opening {
          opening = false
          // The top of the column, with the paper above the first page on show.
          if let scroll = subviews.lazy.compactMap({ $0 as? UIScrollView }).first {
            scroll.layoutIfNeeded()
            let inset = scroll.adjustedContentInset
            scroll.setContentOffset(CGPoint(x: -inset.left, y: -inset.top), animated: false)
          } else if let first = document?.page(at: 0) {
            go(to: PDFDestination(page: first, at: CGPoint(x: 0, y: first.bounds(for: displayBox).maxY)))
          }
        }
      }
    }

    @MainActor final class Links: NSObject, PDFViewDelegate {
      var follow: (ReaderLink) -> Void = { _ in }
      private weak var model: ReaderPDF?

      /// Keeps the page being read up to date; the centre drops the observation when this object goes.
      func observe(_ view: PDFView, model: ReaderPDF) {
        self.model = model
        NotificationCenter.default.addObserver(
          self, selector: #selector(pageChanged(_:)), name: .PDFViewPageChanged, object: view)
      }

      @objc private func pageChanged(_ note: Notification) {
        guard let view = note.object as? PDFView, let document = view.document, let page = view.currentPage else {
          return
        }
        model?.page = document.index(for: page)
      }

      nonisolated func pdfViewWillClick(onLink sender: PDFView, with url: URL) {
        MainActor.assumeIsolated { follow(ReaderPDF.link(url)) }
      }
    }
  }
#else
  /// The pages as pictures, with the find's marks, for the screen gallery, which runs on the Mac.
  struct PDFPictures: View {
    @ObservedObject var model: ReaderPDF

    var body: some View {
      ScrollView {
        VStack(spacing: 12) {
          if let document = model.reading?.document {
            ForEach(0..<document.pageCount, id: \.self) { index in
              if let page = document.page(at: index), let picture = PDFReading.picture(page, maxPixels: 1100) {
                let bounds = page.bounds(for: .cropBox)
                Image(decorative: picture, scale: 1).resizable().aspectRatio(contentMode: .fit)
                  .overlay {
                    GeometryReader { geo in
                      let scale = geo.size.width / bounds.width
                      let current = model.reading?.current
                      ForEach(Array((model.reading?.matches ?? []).enumerated()), id: \.offset) { _, match in
                        let box = match.bounds(for: page)
                        if !box.isEmpty {
                          Rectangle().fill(Color.yellow.opacity(match === current ? 0.6 : 0.35))
                            .frame(width: box.width * scale, height: box.height * scale)
                            .position(
                              x: (box.midX - bounds.minX) * scale,
                              y: (bounds.maxY - box.midY) * scale)
                        }
                      }
                    }
                  }
              }
            }
          }
        }.padding(16)
      }
      .background(HouseColor.paper)
    }
  }
#endif
