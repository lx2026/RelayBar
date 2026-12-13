import Combine
import PDFKit

/// The two readers acquire their documents differently. From the moment a PDF opens they share
/// the current page, outline, find lifetime and the restoration of a match on reload.
@MainActor open class PDFController: ObservableObject {
  @Published public private(set) var finder: PDFFind?
  @Published public var page = 0 { didSet { capsule.turn(to: page) } }
  public let capsule: PageCapsule
  public var reading: PDFReading? { finder?.reading }
  public var outline: [PDFOutlineEntry] { reading?.outline ?? [] }
  public var pageCount: Int { reading?.pageCount ?? 0 }
  public var pageLabel: String { PageCapsule.text(page: page, of: pageCount) }
  public var activeEntry: Int? { outline.activeIndex(for: page) }
  public var marks: ((PDFSelection?, [PDFSelection], Bool) -> Void)?
  public var jump: ((PDFOutlineEntry) -> Void)?
  private var pages: AnyCancellable?

  public init(capsule: PageCapsule? = nil) { self.capsule = capsule ?? PageCapsule() }

  public func observe(_ view: PDFView) {
    pages = NotificationCenter.default.publisher(for: .PDFViewPageChanged, object: view)
      .sink { [weak self, weak view] _ in
        if let view { self?.notePage(in: view) }
      }
  }

  public func notePage(in view: PDFView) {
    guard let document = view.document, let current = view.currentPage else { return }
    let index = document.index(for: current)
    if index < document.pageCount && page != index { page = index }
  }

  public func open(_ reading: PDFReading, keepingPlace: Bool, at index: Int) -> PDFFind {
    let position = self.reading?.position ?? 0
    finder?.cancel()
    let next = PDFFind(reading: reading)
    next.show = { [weak self] current, matches, reveal in self?.marks?(current, matches, reveal) }
    if keepingPlace && position > 0 { next.resume = position }
    finder = next
    if !keepingPlace { capsule.close() }
    page = min(max(0, index), reading.pageCount - 1)
    capsule.open(page: page, count: reading.pageCount, quietly: keepingPlace)
    return next
  }

  public func clear() {
    finder?.cancel()
    finder = nil
    capsule.close()
  }

  public func remark() {
    guard let reading, !reading.matches.isEmpty else { return }
    marks?(reading.current, reading.matches, false)
  }

  public func go(_ index: Int) {
    guard outline.indices.contains(index) else { return }
    let entry = outline[index]
    page = entry.page
    jump?(entry)
  }
}
