import Combine
import Foundation

/// The find bar's state in both apps: whether it is open, the query, the count and position the viewer on show
/// answered, whether a search is under way, and which viewer has the bar. One query or step is asked at a time; a reply
/// is taken only while it is the latest asked of the viewer that still has the bar. Each app keeps its own field, focus
/// and keys; where the two bars differ, `Rules` says how.
@MainActor open class FindController: ObservableObject {
  /// Where RelayBar's bar and the mobile app's differ.
  public struct Rules: Sendable {
    /// When a step is taken.
    public enum Steps: Sendable {
      /// While the bar is open with a query that has not been answered "no matches" (RelayBar).
      case whileOpenWithMatches
      /// While there are matches or a search is under way, open or not (the mobile app).
      case whileCountedOrSearching
    }
    /// What a viewer that has just taken the bar is asked.
    public enum Attach: Sendable {
      /// The query, when the bar is open and has one (RelayBar).
      case findsOpenQuery
      /// The query, always, an empty one included, so the viewer clears its marks (the mobile app).
      case findsAlways
    }
    public var steps: Steps
    public var attach: Attach
    /// Whether setting the query it already has asks the viewer again, back at the first match (the mobile app), or
    /// changes nothing (RelayBar).
    public var asksAgainForTheSameQuery: Bool
    /// A page the viewer cannot count in: asked whether `query` occurs at all, stepping backwards or not, and answers
    /// whether it found it. Nil leaves the count as it is.
    public var uncounted: (@MainActor @Sendable (_ query: String, _ backwards: Bool, _ found: @escaping @MainActor (Bool) -> Void) -> Void)?
    public init(steps: Steps, attach: Attach, asksAgainForTheSameQuery: Bool = false,
                uncounted: (@MainActor @Sendable (String, Bool, @escaping @MainActor (Bool) -> Void) -> Void)? = nil) {
      self.steps = steps; self.attach = attach; self.asksAgainForTheSameQuery = asksAgainForTheSameQuery
      self.uncounted = uncounted
    }
    /// The mobile app's bar.
    public static let mobile = Rules(steps: .whileCountedOrSearching, attach: .findsAlways, asksAgainForTheSameQuery: true)
  }

  @Published public var isOpen = false
  /// The mobile app's name for `isOpen`.
  public var presented: Bool {
    get { isOpen }
    set { isOpen = newValue }
  }
  /// Raised each time the bar is opened, for a field to take focus.
  @Published public private(set) var focusRequest = 0
  /// Setting it asks the viewer on show again.
  @Published public var query = "" {
    didSet { if query != oldValue || rules.asksAgainForTheSameQuery { find() } }
  }
  /// How many matches, at most `FindTally.limit`; nil until the viewer answers, or when it could not count.
  @Published public private(set) var count: Int?
  /// The current match, from 1; 0 when there is none.
  @Published public private(set) var position = 0
  /// True from a query or a step until the viewer answers it.
  @Published public private(set) var searching = false

  public let rules: Rules
  /// The viewer that has the bar, or nil.
  public private(set) var viewer: (any FindableViewer)?
  private var literal = false
  private var request = 0

  public init(rules: Rules = .mobile) { self.rules = rules }

  /// "3 of 12", "1 of 5,000+", "No matches", or nothing while there is no count.
  public var status: String {
    guard !query.isEmpty, let count else { return "" }
    if count == 0 { return "No matches" }
    let total = count == FindTally.limit ? "5,000+" : count.formatted()
    return "\(position.formatted()) of \(total)"
  }

  public var canStep: Bool {
    switch rules.steps {
    case .whileOpenWithMatches: isOpen && !query.isEmpty && count != 0
    case .whileCountedOrSearching: (count ?? 0) > 0 || searching
    }
  }

  open func open() {
    isOpen = true
    focusRequest += 1
  }

  open func close() {
    isOpen = false
    query = ""
  }

  public func setQuery(_ value: String) { query = value }

  public func step(_ delta: Int) {
    guard canStep else { return }
    ask(step: delta < 0 ? -1 : 1)
  }

  /// Hands the bar to `viewer`, or to none with nil; `literal` matches a plain text page's own text. What the viewer
  /// is asked follows `rules.attach`; with `asks` false it is asked nothing until the next query, as RelayBar's bar
  /// when it hands a page back.
  public func attach(_ viewer: (any FindableViewer)?, literal: Bool = false, asks: Bool = true) {
    self.viewer = viewer
    self.literal = literal
    request += 1
    count = nil
    position = 0
    searching = false
    guard asks else { return }
    switch rules.attach {
    case .findsAlways: find()
    case .findsOpenQuery: if viewer != nil, isOpen, !query.isEmpty { ask(step: nil) }
    }
  }

  /// What marking a library search's words gave.
  public enum LibraryMarks: Equatable, Sendable {
    /// The page was left, or the marking cancelled, before the words were marked.
    case notWanted
    /// How many the page marked: `-1` when it cannot mark, nil with no answer (`FindableViewer.markLibrary`).
    case marked(Int?)
  }

  /// Marks the words a library search found in `viewer`, nearest the file's `line`. With `source`, the file line is
  /// first mapped to the page's own line off the main actor, for a page whose blocks do not follow the file line for
  /// line. Both apps open a search hit through this.
  public static func markLibrary(words: [String], line: Int, source: (text: String, kind: CommentPageKind)?, literal: Bool,
                                 scroll: Bool, in viewer: any FindableViewer,
                                 stillWanted: @MainActor () -> Bool) async -> LibraryMarks {
    var hint = line
    if let source {
      let text = source.text, kind = source.kind
      hint = await Task.detached {
        CommentLineMapper(text: text, kind: kind).pageLine(forFileLine: line) ?? line
      }.value
    }
    guard !Task.isCancelled, stillWanted() else { return .notWanted }
    return .marked(await viewer.markLibrary(words: words, line: hint, literal: literal, scroll: scroll))
  }

  private func find() {
    count = nil
    position = 0
    request += 1
    searching = viewer != nil && !query.isEmpty
    guard viewer != nil else { return }
    ask(step: nil, counted: false)
  }

  private func ask(step: Int?, counted: Bool = true) {
    guard let viewer else { return }
    if counted { request += 1 }
    let token = request
    let answer: @MainActor (FindReply) -> Void = { [weak self] reply in
      guard let self, self.request == token else { return }
      self.searching = false
      switch reply {
      case .tally(let tally):
        self.count = tally.count
        self.position = tally.position
      case .uncounted:
        guard let uncounted = self.rules.uncounted else { return }
        let query = self.query
        uncounted(query, (step ?? 1) < 0) { [weak self] found in
          guard let self, self.request == token else { return }
          self.count = found || query.isEmpty ? nil : 0
        }
      case .none: break
      }
    }
    if let step { viewer.step(step, reply: answer) } else { viewer.find(query, literal: literal, reply: answer) }
  }
}
