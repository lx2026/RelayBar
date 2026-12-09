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

/// A screen's side of ReaderCore's `FileActionHost` for the file or folder its actions are for: what opening, following
/// and removing do there, and how it asks.
@MainActor final class MobileActionHost: FileActionHost {
  var targets: [ViewerFile] { shownFile.map { [$0] } ?? [] }
  let shownFile: ViewerFile?
  var session: (any ViewerSession)? { nil }
  var isBusy: Bool { false }
  var coversLibrary: Bool { false }
  private let opens: (FileActionContext.Target) -> Void
  private let shows: (ViewerFile, String) -> Void
  private let removal: ((FileActionContext.Target, @escaping @MainActor @Sendable () throws -> Void) -> Void)?
  private let questions: ActionQuestions
  private let failure: (String) -> Void
  init(shown: ViewerFile? = nil, questions: ActionQuestions, open: @escaping (FileActionContext.Target) -> Void = { _ in },
       show: @escaping (ViewerFile, String) -> Void = { _, _ in },
       remove: ((FileActionContext.Target, @escaping @MainActor @Sendable () throws -> Void) -> Void)? = nil,
       failure: @escaping (String) -> Void) {
    shownFile = shown; self.questions = questions; opens = open; shows = show; removal = remove; self.failure = failure
  }
  func confirm(_ question: ActionConfirmation) async -> Bool { await questions.ask(question) }
  func report(_ error: Error) { failure(error.localizedDescription) }
  func open(_ target: FileActionContext.Target) { opens(target) }
  func show(_ file: ViewerFile, page: String) { shows(file, page) }
  func canRemove(_ target: FileActionContext.Target) -> Bool { removal != nil }
  func remove(_ target: FileActionContext.Target, commit: @escaping @MainActor @Sendable () throws -> Void) {
    removal?(target, commit)
  }

  /// Runs `action` as a person chose it at `placement`, reporting what goes wrong.
  func run(_ action: FileActionContribution, _ scope: FileActionContext.Scope, at placement: FileActionPlacement) {
    let context = FileActionContext(scope: scope, placement: placement, host: self)
    Task { @MainActor in
      do { try await action.run(context) } catch { report(error) }
    }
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
}
struct ActionQuestionDialog: ViewModifier {
  @ObservedObject var questions: ActionQuestions
  func body(content: Content) -> some View {
    content.confirmationDialog(
      questions.question?.title ?? "",
      isPresented: Binding(get: { questions.question != nil }, set: { if !$0 { questions.reply(false) } }),
      titleVisibility: .visible, presenting: questions.question
    ) { question in
      Button(question.confirm, role: question.isDestructive ? .destructive : nil) { questions.reply(true) }
      Button("Cancel", role: .cancel) { questions.reply(false) }
    } message: { question in
      if !question.message.isEmpty { Text(question.message) }
    }
  }
}

/// The file actions a row's menu offers, in order.
struct FileActionButtons: View {
  let registry: Contributions<FileActionContribution>
  let scope: FileActionContext.Scope
  let host: MobileActionHost
  var body: some View {
    Entries(registry: registry) { entries in
      let placement = FileActionPlacement.mobileFileMenu(order: 0)
      let context = FileActionContext(scope: scope, placement: placement, host: host)
      ForEach(FileActionRegistry(entries).items(for: placement), id: \.action.id) { item in
        if item.action.isVisible(context) {
          Button(item.action.title(context), role: item.action.role == .destructive ? .destructive : nil) {
            host.run(item.action, scope, at: item.placement)
          }.disabled(!item.action.isEnabled(context))
        }
      }
    }
  }
}

struct RemovalTarget: Identifiable {
  let path: String
  /// The action's own step, run once the person has agreed and before the file is removed.
  let commit: @MainActor () throws -> Void
  let row: FileRow
  var id: String { path }
}
struct RemovalPrompt: ViewModifier {
  @Environment(\.scenePhase) private var phase
  @Binding var target: RemovalTarget?
  @State private var pending: RemovalTarget?
  @StateObject private var removal = PendingRemoval()
  let completed: (String) -> Void
  let failure: (String) -> Void
  func body(content: Content) -> some View {
    content.disabled(pending != nil)
      .sheet(item: $target) { selection in
        DeleteConfirmation(path: selection.path, cancel: { target = nil }) {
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
        }.presentationDetents([.medium])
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

struct DeleteConfirmation: View {
  let path: String
  let cancel: () -> Void
  let confirm: () -> Void
  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      Text("Delete this file?").font(.title2.bold())
      Text(path).font(.body.monospaced())
      Text("You have five seconds to undo before the file is removed from the host.")
        .secondaryText()
      Button("Delete file", role: .destructive, action: confirm).frame(minHeight: 44)
      Button("Cancel", action: cancel).frame(minHeight: 44)
    }.padding(20).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading).background(
      HouseColor.panel)
  }
}
