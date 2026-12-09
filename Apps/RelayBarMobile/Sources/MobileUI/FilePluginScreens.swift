import Composition
import HouseStyle
import MobileCore
import ReaderCore
import SwiftUI

struct DeletePanel: View {
  let path: String
  let submitted: Bool
  let undo: () -> Void
  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      Label(submitted ? "Deleting file…" : "Will delete in five seconds", systemImage: "trash")
        .font(.headline)
      Text(path).font(.footnote.monospaced())
      if !submitted {
        Button("Undo", action: undo).frame(minHeight: 44).foregroundStyle(MobileAccent.link)
      }
    }.padding().frame(maxWidth: .infinity, alignment: .leading).card()
  }
}

struct LogPage: View {
  let path: String
  @ObservedObject var files: ServicePort<any RemoteFiles>
  let record: (FileStamp) throws -> Void
  @State private var paused = false
  @State private var content = ""
  @State private var error = ""
  var body: some View {
    LogContent(path: path, content: content, status: error, paused: $paused)
      .task(id: files.generation) {
        guard let service = files.value else { return }
        var cursor = LogCursor()
        var recorded = false
        do {
          while !Task.isCancelled {
            if !paused {
              try await cursor.poll(path, files: service)
              if !recorded {
                let stamp = try await service.stat(path)
                try Task.checkCancellation()
                try record(stamp)
                recorded = true
              }
              if !paused { content = cursor.text }
              error = ""
            }
            try await Task.sleep(for: .seconds(1))
          }
        } catch { if !Task.isCancelled { self.error = error.localizedDescription } }
      }
  }
}
struct LogContent: View {
  let path: String
  let content: String
  var status = ""
  @Binding var paused: Bool
  @State private var scrolling = false
  var body: some View {
    VStack(alignment: .leading) {
      HStack {
        VStack(alignment: .leading) {
          Text((path as NSString).lastPathComponent).font(.title2.bold())
          Text(paused ? "Paused" : "Following").secondaryText()
        }
        Spacer()
        Button(paused ? "Resume" : "Pause") { paused.toggle() }
      }
      if !status.isEmpty { Text(status) }
      ScrollViewReader { proxy in
        ScrollView {
          Text(content).font(.footnote.monospaced()).frame(maxWidth: .infinity, alignment: .leading)
          Color.clear.frame(height: 1).id("end")
        }
        #if os(iOS)
          .onScrollPhaseChange { _, phase in
            scrolling = phase == .interacting || phase == .decelerating
          }
          .onScrollGeometryChange(for: CGFloat.self) {
            $0.contentOffset.y
          } action: { old, new in
            if scrolling && new < old && new >= 0 { paused = true }
          }
        #else
          .simultaneousGesture(
            DragGesture().onChanged { if $0.translation.height > 4 { paused = true } })
        #endif
        .onChange(of: content) { if !paused { proxy.scrollTo("end", anchor: .bottom) } }
        .onChange(of: paused) { if !paused { proxy.scrollTo("end", anchor: .bottom) } }
      }
    }.padding().background(HouseColor.paper)
  }
}

/// A screen's side of ReaderCore's `FileActionHost` for the file or folder its actions are for: how it asks, and the
/// services the screen gives its actions there, such as opening a row or stepping through the folder. This is where the
/// mobile app maps each role to its own surfaces: a row's tap (`.primary`) and context menu, the reader's bar, its More
/// menu, its navigation and its find bar, and a pinned place's menu. It has no menu bar.
@MainActor final class MobileActionHost: FileActionHost {
  var targets: [ViewerFile] { shownFile.map { [$0] } ?? [] }
  let shownFile: ViewerFile?
  /// The viewer stage gives the session of the viewer on show; until it does, an action that needs one is not offered.
  var session: (any ViewerSession)? { nil }
  var isBusy: Bool { false }
  /// A host's files are always in view; there is no menu bar, so the viewer's menu carries what one would.
  func holds(_ condition: ActionCondition, at placement: FileActionPlacement) -> Bool {
    switch condition {
    case .filesInView, .noAppMenu: true
    default: false
    }
  }
  private let services: [Any]
  /// Where its actions ask first: the questions the screen that made it shows.
  let questions: ActionQuestions
  private let failure: (String) -> Void
  init(shown: ViewerFile? = nil, questions: ActionQuestions, services: [Any] = [], failure: @escaping (String) -> Void) {
    shownFile = shown; self.questions = questions; self.services = services; self.failure = failure
  }
  func confirm(_ question: ActionConfirmation) async -> Bool { await questions.ask(question) }
  func report(_ error: Error) { failure(error.localizedDescription) }
  func service<Service>(_ type: Service.Type) -> Service? {
    for service in services { if let found = service as? Service { return found } }
    return nil
  }

  /// Runs `action` as a person chose it at `placement`, reporting what goes wrong.
  func run(_ action: FileActionContribution, _ scope: FileActionContext.Scope, at placement: FileActionPlacement) {
    action.start(FileActionContext(scope: scope, placement: placement, host: self))
  }

  /// The actions at `place` that show for `scope` now, each with its placement and context, one for each variant.
  static func shown(_ registry: FileActionRegistry, at place: FileActionPlacement, _ scope: FileActionContext.Scope,
                    host: MobileActionHost) -> [PlacedAction] {
    registry.shown(at: place) { FileActionContext(scope: scope, placement: $0, host: host) }
  }

  /// A row's menu as the app draws it: the items in order, with the action a tap runs last.
  static func rowMenu(_ registry: FileActionRegistry, _ scope: FileActionContext.Scope, host: MobileActionHost) -> [PlacedAction] {
    let menu = registry.rowMenu { FileActionContext(scope: scope, placement: $0, host: host) }
    return menu.items + (menu.primary.map { [$0] } ?? [])
  }

  /// The action a tap on a row runs: the first that takes `.primary` for it.
  static func primary(_ registry: FileActionRegistry, _ scope: FileActionContext.Scope, host: MobileActionHost) -> PlacedAction? {
    registry.primary { FileActionContext(scope: scope, placement: $0, host: host) }
  }

  /// A file of a host as an action sees it.
  static func file(_ path: String, kinds: KindCatalog, host: UUID, size: UInt64? = nil, modified: UInt32? = nil) -> ViewerFile {
    let name = (path as NSString).lastPathComponent
    return ViewerFile(
      id: path, name: name, kind: kinds.facts(forName: name).id, place: .host(source: host.uuidString, path: path),
      size: Int64(clamping: size ?? 0), modified: modified.map { Date(timeIntervalSince1970: TimeInterval($0)) },
      stamp: "\(size ?? 0)|\(modified ?? 0)")
  }
}

/// The question an action asks before it goes on, shown as a confirmation dialog.
@MainActor final class ActionQuestions: ObservableObject {
  @Published var question: ActionConfirmation?
  private var answer: CheckedContinuation<Bool, Never>?
  func ask(_ question: ActionConfirmation) async -> Bool {
    answer?.resume(returning: false)
    self.question = question
    return await withCheckedContinuation { answer = $0 }
  }
  func reply(_ yes: Bool) {
    question = nil
    answer?.resume(returning: yes)
    answer = nil
  }
  /// The screen that asks has gone: a question still open is answered no, so the action waiting on it ends rather than
  /// waiting for ever with the screen's host.
  func dismissed() { if answer != nil { reply(false) } }

  private static var workspaces: [UUID: ActionQuestions] = [:]
  /// The questions of a host's workspace, one for each host: what its places' menus, the folder's bar and a folder that
  /// failed ask, which the workspace shows.
  static func workspace(_ host: UUID) -> ActionQuestions {
    if let questions = workspaces[host] { return questions }
    let questions = ActionQuestions()
    workspaces[host] = questions
    return questions
  }
}
/// Asks an action's question: a confirmation dialog, or for a question about one file or folder, named on its own line,
/// a sheet that shows it, as Delete… asks.
struct ActionQuestionDialog: ViewModifier {
  @ObservedObject var questions: ActionQuestions
  func body(content: Content) -> some View {
    content.confirmationDialog(
      questions.question?.title ?? "",
      isPresented: Binding(
        get: { questions.question.map { $0.subject.isEmpty } ?? false }, set: { if !$0 { questions.reply(false) } }),
      titleVisibility: .visible, presenting: questions.question
    ) { question in
      Button(question.confirm, role: question.isDestructive ? .destructive : nil) { questions.reply(true) }
      Button("Cancel", role: .cancel) { questions.reply(false) }
    } message: { question in
      if !question.message.isEmpty { Text(question.message) }
    }
    .sheet(isPresented: Binding(
      get: { questions.question.map { !$0.subject.isEmpty } ?? false }, set: { if !$0 { questions.reply(false) } })
    ) {
      if let question = questions.question {
        DeleteConfirmation(question: question, cancel: { questions.reply(false) }) { questions.reply(true) }
          .presentationDetents([.medium])
      }
    }
    .onDisappear { questions.dismissed() }
  }
}

/// The file actions a row's menu offers, in order.
struct FileActionButtons: View {
  let registry: Contributions<FileActionContribution>
  let scope: FileActionContext.Scope
  let host: MobileActionHost
  var body: some View {
    Entries(registry: registry) { entries in
      let items = MobileActionHost.rowMenu(FileActionRegistry(entries), scope, host: host)
      ForEach(items) { item in
        Button(item.action.title(item.context), role: item.action.role == .destructive ? .destructive : nil) {
          item.action.start(item.context)
        }.disabled(!item.action.isEnabled(item.context))
      }
    }
  }
}

/// A row Delete… was confirmed for, waiting its five seconds to undo.
struct RemovalTarget: Identifiable {
  let path: String
  /// The action's own check, run once the wait is over and before the file is removed: it throws once the plugin that
  /// gave Delete has stopped.
  let commit: @MainActor () throws -> Void
  let row: FileRow
  var id: String { path }
}

/// A folder's rows' side of Delete with Undo: what it asks, and the removal it starts once the person agrees.
@MainActor struct RowRemoval: FileRemoval {
  let path: String
  let row: FileRow
  let start: (RemovalTarget) -> Void
  func verb(_ context: FileActionContext) -> String { "Delete" }
  /// Delete… asks first, with five seconds to undo after.
  func removalTitle(_ context: FileActionContext) -> String { "Delete…" }
  func offersRemoval(_ context: FileActionContext) -> Bool { context.target != nil }
  func canRemove(_ context: FileActionContext) -> Bool { true }
  func isChoosing(_ context: FileActionContext) -> Bool { false }
  func removalHelp(_ context: FileActionContext) -> String? { nil }
  func confirmation(_ context: FileActionContext) -> ActionConfirmation? { Self.question(path) }
  /// What Delete… asks about the file at `path`.
  static func question(_ path: String) -> ActionConfirmation {
    ActionConfirmation(
      title: "Delete this file?", message: "You have five seconds to undo before the file is removed from the host.",
      subject: path, confirm: "Delete file", isDestructive: true)
  }
  func remove(_ context: FileActionContext) throws {
    start(RemovalTarget(path: path, commit: { try context.checkStillOffered() }, row: row))
  }
}

/// A folder's rows' side of opening: a tap or Open shows the row, Follow log shows it in its page, and Open <companion>
/// shows a companion beside it.
@MainActor struct RowOpening: FileOpening, PageShowing, CompanionOpening {
  let open: () -> Void
  let page: (String) -> Void
  var companions: [String] = []
  var openCompanion: (String) -> Void = { _ in }
  func openTitle(_ context: FileActionContext) -> String { context.target?.isFolder == true ? "Open Folder" : "Open" }
  func canOpen(_ context: FileActionContext) -> Bool { true }
  func companions(_ context: FileActionContext) -> [String] { companions }
  func openCompanion(_ name: String, _ context: FileActionContext) { openCompanion(name) }
  func open(_ context: FileActionContext) { open() }
  func show(_ file: ViewerFile, page: String) { self.page(page) }
}

/// Gives a confirmed Delete its five seconds to undo, with the panel that offers Undo, then removes the file.
struct RemovalPrompt: ViewModifier {
  @Environment(\.scenePhase) private var phase
  @Binding var target: RemovalTarget?
  @State private var pending: RemovalTarget?
  @StateObject private var removal = PendingRemoval()
  let completed: (String) -> Void
  let failure: (String) -> Void
  func body(content: Content) -> some View {
    content.disabled(pending != nil)
      .onChange(of: target?.id) {
        guard let selection = target else { return }
        target = nil
        guard pending == nil, let remove = selection.row.remove else { return }
        pending = selection
        removal.schedule {
          try selection.commit()
          try await remove()
        } finish: { error in
          pending = nil
          if let error { failure(error) } else { completed(selection.row.id) }
        }
      }
      .safeAreaInset(edge: .bottom) {
        if let pending {
          DeletePanel(path: pending.path, submitted: removal.submitted) {
            removal.undo()
            self.pending = nil
          }
        }
      }.onChange(of: phase) {
        if phase != .active && !removal.submitted {
          removal.undo()
          pending = nil
        }
      }
      .onDisappear {
        removal.undo()
        pending = nil
      }
  }
}

/// The question Delete… asks, about the one file it names.
struct DeleteConfirmation: View {
  let question: ActionConfirmation
  let cancel: () -> Void
  let confirm: () -> Void
  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      Text(question.title).font(.title2.bold())
      Text(question.subject).font(.body.monospaced())
      Text(question.message)
        .secondaryText()
      Button(question.confirm, role: .destructive, action: confirm).frame(minHeight: 44)
      Button("Cancel", action: cancel).frame(minHeight: 44)
    }.padding(20).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading).background(
      HouseColor.panel)
  }
}
