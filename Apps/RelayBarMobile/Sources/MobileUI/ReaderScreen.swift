import PreviewSupport
import Composition
import DocumentReview
import HouseStyle
import ImageIO
import MarkdownRendering
import MobileCore
import ReaderCore
import SwiftUI
import UniformTypeIdentifiers

struct OriginalFile: Transferable {
  let url: URL
  static var transferRepresentation: some TransferRepresentation {
    FileRepresentation(exportedContentType: .data) { SentTransferredFile($0.url) }
  }
}

struct ReaderMarks: Hashable {
  let words: [String]
  let line: Int
}

extension EnvironmentValues {
  @Entry var readerMarks: ReaderMarks?
}

struct OutlineHeading {
  let text: String
  let level: Int
}

private struct ReaderUpdate: Equatable {
  var generation: Int
  /// The plugins the running tree mounts for the host, so the page opens again when one comes or goes.
  var mounted: [String]
}

struct ReaderScreen: View {
  let path: String
  let profile: Profile
  let core: MobileComposition
  @ObservedObject var profiles: PreferenceStore<Preferences>
  @ObservedObject var reader: ServicePort<Reader>
  /// The form the host's documents are drawn in, from what its realm's plugins declare: the source the host's scenes
  /// read too, right before the reader loads.
  private var paperForm: HouseForm { core.catalog(for: profile).form }
  @ObservedObject var scriptPort: ServicePort<Bool>
  @ObservedObject var files: ServicePort<any RemoteFiles>
  @Environment(\.readerMarks) private var marks
  @Environment(\.galleryRows) var facts
  @State private var siblings: [String] = []
  @State private var position: String?
  @StateObject private var questions = ActionQuestions()
  @Environment(\.padReader) private var pad
  @Environment(\.readerControls) private var controls
  @Environment(\.readerFocused) var focused
  @Environment(\.renderingGallery) var snapshot
  @Environment(\.splitReader) private var split
  var openFolder: (String) -> Void = { _ in }
  /// Opens a file a link in the page points to.
  var openDocument: (String) -> Void = { _ in }
  var orderedPaths: [String] = []
  @State private var currentHeading: Int?
  @State private var progress = 0.0
  @State private var width: CGFloat = 0
  var galleryOutline = false
  var galleryHeadings: [String] = []
  var galleryInternet: Bool?
  /// A link's notice or a video download's progress, for the screen gallery.
  var galleryNotice: String?
  var galleryFetched: Int64?
  /// The reader's message in place of a file, for the screen gallery.
  var galleryError: String?
  @State private var preview: HTMLPreview?
  @State private var mountedPlugins: [String] = []
  @State private var local: URL?
  @State private var playbackURL: URL?
  @State private var exporting = false
  @State private var preparing: Task<Void, Never>?
  @State private var sharing = false
  var galleryImage: CGImage? = nil
  @State var document: ReadDocument?
  @Environment(\.scenePhase) private var phase
  @StateObject var comments = ReaderComments()
  @StateObject var find = ReaderFind()
  /// The PDF on show, when the file is one (Task 118).
  @StateObject var pdf = ReaderPDF()
  @FocusState private var findFocused: Bool
  /// Whether a field inside the page on show has the focus, and whether any other field of the app has: the reader's
  /// keys are never taken while text is typed (`ReaderKeyRoute`).
  @StateObject private var pageTyping = PageTyping()
  @StateObject private var textEntry = TextEntryWatch()
  @State private var clearedMarks: ReaderMarks?
  @State private var source = false
  @State private var outline = false
  @State private var headings: [OutlineHeading] = []
  @State private var jump: Int?
  @State private var error = ""
  /// A short notice for a link the reader did not open; it goes after seven seconds, as in RelayBar.
  @State private var notice: String?
  @State private var noticeTimer: Task<Void, Never>?
  /// Bytes of a video downloaded so far, while it is being downloaded.
  @State private var fetched: Int64?
  private var openLink = ScreenEffects.LinkOpener()
  /// Told when the file is drawn, so the file before can give way to it (Task 119).
  @Environment(\.contentSwap) private var contentSwap

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      if let doc = document {
        let actions = core.runtime.contributions(ReaderKeys.FileActions.self, realm: profile.realm)
        let host = actionHost(doc)
        Group {
          HStack {
            if let inset = controls?.leadingInset, inset > 0 {
              Color.clear.frame(width: inset - 8, height: 1)
            }
            if controls != nil {
              let parent = (path as NSString).deletingLastPathComponent
              let paths = orderedPaths.contains(path) ? orderedPaths : siblings
              if !split && (width >= 820 || width == 0) {
                Button {
                  openFolder(parent)
                } label: {
                  Label((parent as NSString).lastPathComponent, systemImage: "chevron.left")
                    .lineLimit(1)
                }.accessibilityLabel("Back to " + parent)
                if let i = paths.firstIndex(of: path) {
                  // Previous and Next either side of the file's position.
                  PlacedFileActions(registry: actions, place: .navigation(order: 0), host: host,
                                    including: { $0.order ?? 0 < 1 }, content: navigationButton)
                  Text("\(i + 1) of \(paths.count)").secondaryText().fixedSize()
                  PlacedFileActions(registry: actions, place: .navigation(order: 0), host: host,
                                    including: { $0.order ?? 0 >= 1 }, content: navigationButton)
                }
              } else {
                Menu {
                  Button("Back to " + (parent as NSString).lastPathComponent) { openFolder(parent) }
                  if let i = paths.firstIndex(of: path) {
                    Text("\(i + 1) of \(paths.count)")
                    PlacedFileActions(registry: actions, place: .navigation(order: 0), host: host, content: menuItem)
                  }
                } label: {
                  Glyph("chevron.left").frame(width: 32, height: 44)
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel(
                  "Folder navigation")
              }
            }
            if pad {
              VStack(alignment: .leading) {
                Text(doc.title).mobileFont(16, .semibold).lineLimit(1)
                if doc.title != (path as NSString).lastPathComponent {
                  Text((path as NSString).lastPathComponent).secondaryText().lineLimit(1)
                }
              }
            } else {
              Button {
                openFolder((path as NSString).deletingLastPathComponent)
              } label: {
                Text(
                  Self.captionsImage(doc)
                    ? imageCaption(path, position: facts[path]?.position ?? position)
                    : displayPath(
                      (path as NSString).deletingLastPathComponent,
                      home: profiles.value.homeFolders?[profile.id])
                ).secondaryText().lineLimit(1).frame(minHeight: 44)
              }.accessibilityLabel("Open folder " + (path as NSString).deletingLastPathComponent)
            }
            Spacer()
            switch Self.barControl(doc) {
            case .pin:
              // The file on show's actions on the bar, such as Pin, each by its symbol: an action placed here without
              // one is refused when it is given.
              PlacedFileActions(registry: actions, place: .viewerBar(order: 0), host: host) { action, context in
                IconButton(label: action.title(context), symbol: action.symbol?(context) ?? "", circle: false) {
                  action.start(context)
                }.card(22)
              }
            case .outline:
              // The outline, as a Markdown file's; a PDF has no Source switch.
              if !pad && !split && !pdf.outline.isEmpty {
                Button {
                  outline = true
                } label: {
                  Glyph("list.bullet").frame(width: 44, height: 44)
                }
                .accessibilityLabel("On this page").buttonStyle(.plain).card(22)
              }
            case .sourceSwitch:
              if doc.html != nil {
                if pad && !split && width >= 700 {
                  HStack(spacing: 0) {
                    ForEach([false, true], id: \.self) { value in
                      Button {
                        source = value
                      } label: {
                        Text(value ? "Source" : "Rendered").mobileFont(13, .semibold)
                          .padding(.horizontal, 12).frame(height: 30)
                          .background(
                            value == source ? HouseColor.card : Color.clear,
                            in: RoundedRectangle(cornerRadius: 7))
                      }.accessibilityAddTraits(value == source ? .isSelected : [])
                    }
                  }.padding(2).background(HouseColor.fill, in: RoundedRectangle(cornerRadius: 9))
                } else if !split {
                  HStack(spacing: 0) {
                    if !pad && !doc.isHTML {
                      Button {
                        outline = true
                      } label: {
                        Glyph("list.bullet").frame(width: 44, height: 44)
                      }
                      .accessibilityLabel("On this page")
                    }
                    Button {
                      source.toggle()
                    } label: {
                      Glyph(
                        source ? "doc.richtext" : "chevron.left.forwardslash.chevron.right"
                      ).frame(width: 44, height: 44)
                    }.accessibilityLabel(source ? "Show rendered" : "Show source")
                  }.buttonStyle(.plain).card(22)
                }
              }
            }
            if pad, width < 1000 || focused,
              Self.offersOutline(doc, outlineEntries: pdf.outline.count, source: source)
            {
              IconButton(label: "On this page", symbol: "list.bullet", circle: false) {
                outline.toggle()
              }
              .popover(isPresented: $outline) {
                outlineView(doc).frame(width: 310, height: 620).presentationCompactAdaptation(
                  .popover)
              }
            }
            if let controls, !split {
              IconButton(
                label: "Open beside reader", symbol: "rectangle.split.2x1", circle: false,
                action: controls.split)
            }
            if Self.takesComments(doc) && files.value?.reviewFiles != nil {
              Button {
                comments.listed = true
              } label: {
                HStack(spacing: 4) {
                  Image(systemName: "text.bubble")
                  Text(String(comments.entries.filter { $0.status == .open }.count)).monospacedDigit()
                }.mobileFont(15, .medium).fixedSize().mobileControlTarget()
              }.accessibilityLabel("Comments, " + String(comments.entries.filter { $0.status == .open }.count) + " open")
              .popover(isPresented: $comments.listed) {
                ReaderCommentList(comments: comments).frame(idealWidth: 420, idealHeight: 560).presentationCompactAdaptation(.sheet)
              }
              .popover(isPresented: Binding(get: { comments.draft != nil }, set: { if !$0 { comments.draft = nil } })) {
                if let draft = comments.draft {
                  ReaderCommentEditor(quote: draft.quote.exact, bodyText: "", comments: comments, save: comments.add)
                    .commentEditorPresentation()
                }
              }
            }
            #if os(iOS)
              Menu {
                PlacedFileActions(registry: actions, place: .viewerMenu(order: 0, separatorBefore: false), host: host,
                                  content: menuItem)
              } label: {
                Glyph("ellipsis.circle").frame(width: 44, height: 44)
              }
              .accessibilityLabel("Document actions").disabled(preparing != nil)
            #else
              Glyph("ellipsis.circle").frame(width: 44, height: 44)
            #endif
            PlacedFileActions(registry: actions, place: .viewerBarEnd(order: 0), host: host) { action, context in
              IconButton(label: action.title(context), symbol: action.symbol?(context) ?? "", circle: false) {
                action.start(context)
              }
            }
          }.background {
            let route = Self.keyRoute(doc, source: source, typing: typing)
            ReaderShortcuts(registry: actions, host: host, route: route)
            ReaderKeyPresses(registry: actions, host: host, route: route)
          }.padding(.leading, pad ? 12 : 22).padding(.trailing, 14)
        }
        if find.presented && Self.findsText(doc) {
          HStack(spacing: 4) {
            HStack(spacing: 6) {
              Glyph("magnifyingglass").foregroundStyle(HouseColor.muted)
              if snapshot {
                Text(find.query).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
              } else {
                TextField("Find in document", text: $find.query)
                  .focused($findFocused).onSubmit { find.step(1) }
              }
              if !find.query.isEmpty && !find.searching {
                Text((find.count ?? 0) == 0 ? "No matches" : "\(find.position) of \(find.count == 5000 ? "5,000+" : (find.count ?? 0).formatted())")
                  .secondaryText().monospacedDigit().fixedSize()
              }
            }.mobileFont(16).padding(.horizontal, 10).frame(minHeight: 44).card(12)
            PlacedFileActions(registry: actions, place: .findBar(order: 0), host: host) { action, context in
              IconButton(label: action.title(context), symbol: action.symbol?(context) ?? "", circle: false) {
                action.start(context)
              }.actionShortcut(Self.shortcut(action, context)).disabled(!action.isEnabled(context))
            }
            Button { find.close() } label: { Text("Done").mobileFont(15, .semibold).mobileControlTarget() }
          }.frame(maxWidth: 580).padding(.horizontal, 14).padding(.vertical, 5)
            .frame(maxWidth: .infinity, alignment: .trailing)
            .onAppear { if !snapshot { findFocused = true } }
            .transition(.move(edge: .top).combined(with: .opacity))
        }
        if pad { Hairline() }
        if let issue = comments.issue { Text(issue).secondaryText().padding(.horizontal) }
        if doc.changed {
          Text("Changed since you read it").secondaryText().padding(.horizontal, 20)
        }
        switch doc.viewer {
        case .video:
          #if os(iOS)
            if let files = files.value,
              let media = try? MediaSource(path: path, stamp: doc.file.stamp, files: files)
            {
              VideoReader(
                loader: VideoLoader(media), local: playbackURL,
                fetching: fetched.map { TransferProgress.describe($0, of: media.size) },
                cancel: { preparing?.cancel() }
              ) {
                prepare(doc, share: nil)
              }
            } else {
              Text("Waiting for video…")
            }
          #else
            if let galleryFetched {
              VStack {
                HouseColor.stage
                VideoFetchStrip(
                  progress: TransferProgress.describe(galleryFetched, of: Int64(doc.file.stamp.size ?? 0)),
                  cancel: {})
              }
            }
          #endif
        case .image:
          ImagePage(doc: doc, image: galleryImage)
        case .pdf:
          GeometryReader { geo in
            HStack(alignment: .top, spacing: 0) {
              PDFPane(
                model: pdf,
                form: paperForm,
                follow: follow, shown: { contentSwap.ready() })
              if pad, !focused, geo.size.width >= 1000, !pdf.outline.isEmpty, !galleryOutline {
                Divider()
                outlineView(doc).frame(width: 288)
              }
            }.overlay(alignment: .topTrailing) {
              if pad && galleryOutline {
                outlineView(doc).frame(width: 310, height: 620).background(
                  HouseColor.card, in: RoundedRectangle(cornerRadius: 14)
                ).shadow(radius: 6).padding(12)
              }
            }
          }.task(id: doc.id) { await pdf.load(doc, find: find) }
        case .page:
          if doc.isHTML && !source {
            let allowed =
              galleryInternet ?? profiles.value.hosts.first { $0.id == profile.id }?
              .allowsInternetResources ?? false
            let scripts = scriptPort.value == true
            Button(
              allowed
                ? "Internet resources allowed · Turn off" : "Allow internet resources for this host"
            ) {
              do {
                try profiles.update { value in
                  if let i = value.hosts.firstIndex(where: { $0.id == profile.id }) {
                    value.hosts[i].allowsInternetResources = !allowed
                  }
                }
              } catch { self.error = error.localizedDescription }
            }.secondaryText().padding(10)
            if let galleryImage {
              Image(decorative: galleryImage, scale: 1).resizable()
            } else {
              ZStack {
                if let preview {
                  ServiceWebView(web: preview.web).id(ObjectIdentifier(preview))
                } else {
                  ProgressView()
                }
              }.frame(maxWidth: .infinity, maxHeight: .infinity)
                .id(files.generation).task(id: [allowed, scripts, files.value != nil]) {
                  preview?.web.stopLoading()
                  preview = nil
                  do {
                    let page = try await HTMLPreview(
                      path: path, html: doc.source, files: files.value, scripts: scripts,
                      internet: allowed, host: profile.host, comments: comments, typing: pageTyping)
                    page.find = find
                    page.onLink = follow
                    page.onReady = { web in await comments.attach(web, document: doc, literal: false, files: files.value?.reviewFiles) }
                    try await page.load()
                    try Task.checkCancellation()
                    preview = page
                    contentSwap.ready()
                  } catch { if !Task.isCancelled { self.error = error.localizedDescription } }
                }
            }
          } else if let html = doc.html, !source {
            GeometryReader { geo in
              HStack(alignment: .top, spacing: 0) {
                #if os(iOS)
                  MarkdownView(
                    find: find, comments: comments, typing: pageTyping, onReady: { web in
                      await comments.attach(web, document: doc, literal: false, files: files.value?.reviewFiles)
                      if let marks, marks != clearedMarks, !(await find.mark(words: marks.words, line: marks.line, document: doc, in: web, literal: false)) {
                        source = true
                      }
                    }, html: html, id: doc.id, path: path, files: files.value, position: doc.position,
                    token: doc.token, blocks: doc.codeBlocks,
                    headings: $headings, jump: $jump, onLink: follow,
                    track: {
                      currentHeading = $0
                      progress = $1
                    }, onShown: { contentSwap.ready() }, save: save).id(files.generation)
                #else
                  if let galleryImage {
                    Image(decorative: galleryImage, scale: 1).resizable().frame(
                      maxWidth: .infinity, maxHeight: .infinity)
                  }
                #endif
                if pad, !focused, geo.size.width >= 1000, !entries.isEmpty, !galleryOutline {
                  Divider()
                  outlineView(doc).frame(width: 288)
                }
              }.overlay(alignment: .topTrailing) {
                if pad && galleryOutline {
                  outlineView(doc).frame(width: 310, height: 620).background(
                    HouseColor.card, in: RoundedRectangle(cornerRadius: 14)
                  ).shadow(radius: 6).padding(12)
                }
              }
            }
          } else {
            #if os(iOS)
              let form: HouseForm = paperForm
              let html = plainTextPage(doc.source, form: form)
              MarkdownView(
                find: find, comments: comments, typing: pageTyping, literal: true, onReady: { web in
                  await comments.attach(web, document: doc, literal: true, files: files.value?.reviewFiles)
                  if let marks, marks != clearedMarks { _ = await find.mark(words: marks.words, line: marks.line, document: doc, in: web, literal: true) }
                }, html: html, id: doc.id, path: path, files: nil, position: doc.position,
                token: "", blocks: [], headings: .constant([]), jump: .constant(nil), onShown: { contentSwap.ready() }
              ) { position, excerpt in
                if doc.html == nil { save(position, excerpt) }
              }.id(files.generation)
            #else
              Text(doc.source).font(.body.monospaced())
            #endif
          }
        }
        if files.value == nil {
          Text("Saved copy from \(doc.file.date.formatted(.relative(presentation: .named)))")
            .secondaryText().padding(.horizontal, 12).padding(.vertical, 6).card(15).frame(
              maxWidth: .infinity)
        }
      } else if error.isEmpty && galleryError == nil {
        Text("Opening document…").secondaryText().frame(maxWidth: .infinity, maxHeight: .infinity)
      }
      if let message = galleryError ?? (error.isEmpty ? nil : error) {
        // On iPad, clear of the sidebar button, as the reader's own bar is when a file is on show.
        Text(message).padding(20).padding(.leading, max((controls?.leadingInset ?? 0) - 8, 0))
      }
    }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).background(
      HouseColor.paper
    )
    // The find bar takes its room sliding down, and the page makes room with it (Task 119).
    .animation(Motion.movement(Motion.space), value: find.presented)
    .clipped()
    .overlay(alignment: .bottom) {
      if let notice = notice ?? galleryNotice {
        Text(notice).mobileFont(15).multilineTextAlignment(.center)
          .padding(.horizontal, 16).padding(.vertical, 12).card(14)
          .frame(maxWidth: 560).padding(16)
          .accessibilityAddTraits(.isStaticText)
          .onTapGesture { self.notice = nil }
          .transition(Motion.floating())
      }
    }
    .onChange(of: files.generation) { comments.disconnect() }
    // What needs no page drawn is ready once it is read: a video, a failure, and the screen gallery's pictures.
    .onChange(of: document?.id) {
      guard let document else { return }
      if Self.readyWhenOpened(document) { contentSwap.ready() }
    }
    .onChange(of: error) { if !error.isEmpty { contentSwap.ready() } }
    .onAppear { if snapshot || galleryImage != nil { contentSwap.ready() } }
    // The placements a published value sends, before it is stored.
    .onReceive(core.runtime.$placements) { placements in
      let next = MobileComposition.mounted(placements, host: profile)
      if next != mountedPlugins { mountedPlugins = next }
    }
    .task(id: phase) {
      guard !snapshot, phase == .active else { return }
      repeat {
        await comments.refresh()
        do { try await Task.sleep(for: .seconds(15)) } catch { return }
      } while !Task.isCancelled
    }
    .task(
      id: ReaderUpdate(
        generation: reader.generation, mounted: mountedPlugins)
    ) {
      do {
        if snapshot { return }
        if let live = reader.value {
          // The bytes on show are handed back, so a file too large to keep offline is not fetched whole again.
          let result = try await live.open(path, holding: document?.file)
          try Task.checkCancellation()
          if document?.file.stamp != result.file.stamp
            || (document?.html == nil) != (result.html == nil)
          {
            // On opening, a table or notebook with an open comment only its text holds shows as text, as the Mac
            // reader does; the switch stays to show it rendered.
            if document == nil, !source, await opensAsText(result, files: files.value?.reviewFiles) {
              try Task.checkCancellation()
              source = true
            }
            document = result
          }
          error = ""
        } else if document == nil {
          let saved = try await core.savedDocument(path, profile: profile)
          try Task.checkCancellation()
          document = saved
          if saved == nil { error = "Waiting for the host…" }
        }
      } catch {
        if !Task.isCancelled {
          document = nil
          self.error = error.localizedDescription
        }
      }
    }
    .task(id: files.generation) {
      guard let service = files.value else { return }
      if let rows = try? await service.list((path as NSString).deletingLastPathComponent) {
        let kinds = core.placeKinds(for: profile)
        let order = profiles.value.folderOrder?[profile.id] ?? .modified
        position = imagePosition(path, rows: rows, kinds: kinds, order: order)
        let parent = (path as NSString).deletingLastPathComponent as NSString
        siblings = sortedFolderFiles(groupedRows(rows, kinds: kinds), order: order)
        .filter { !$0.stamp.directory && !$0.name.hasPrefix(".") }.map {
          parent.appendingPathComponent($0.name)
        }
      }
      while !Task.isCancelled {
        do { try await Task.sleep(for: .seconds(30)) } catch { return }
        if let stamp = try? await service.stat(path), !Task.isCancelled, let doc = document,
          stamp != doc.file.stamp
        {
          document?.changed = true
        }
      }
    }
    #if os(iOS)
      .savingToFiles($exporting, file: local, name: (path as NSString).lastPathComponent) {
        self.error = $0.localizedDescription
      }
      .sharing($sharing, file: local)
      .modifier(ActionQuestionDialog(questions: questions))
      .onDisappear {
        pdf.close()
        preparing?.cancel()
        noticeTimer?.cancel()
        if let local { try? FileManager.default.removeItem(at: local.deletingLastPathComponent()) }
      }
    #endif
    .onGeometryChange(for: CGFloat.self) {
      $0.size.width
    } action: {
      width = $0
    }
    .bottomPanel(shown: !pad && (outline || galleryOutline), fraction: 0.68) {
      if let doc = document { outlineView(doc) }
    }
  }
  private var entries: [OutlineHeading] {
    if document?.viewer == .pdf {
      return pdf.outline.map { OutlineHeading(text: $0.title, level: $0.level) }
    }
    return galleryHeadings.isEmpty
      ? headings
      : galleryHeadings.map { text in
        let level = text.prefix { $0 == "#" }.count
        return OutlineHeading(
          text: String(text.dropFirst(level)).trimmingCharacters(in: .whitespaces),
          level: max(1, level))
      }
  }
  private func outlineView(_ doc: ReadDocument) -> some View {
    let entries = self.entries
    let isPDF = doc.viewer == .pdf
    let selected = isPDF ? pdf.activeEntry ?? 0 : currentHeading ?? entries.firstIndex { $0.text == doc.position.heading } ?? 0
    return VStack(alignment: .leading, spacing: 6) {
      HStack {
        Text("On this page").mobileFont(pad ? 14 : 20, .semibold)
        Spacer()
        Text(
          isPDF ? pdf.pageLabel
            : "\(max(0, Int(ceil(Double(doc.wordCount) * (1 - min(1, max(0, progress))) / 220)))) min left"
        ).secondaryText()
        if !pad { Button("Done") { outline = false } }
      }.padding(.horizontal, 12)
      Hairline()
      ScrollViewReader { proxy in
        PageScroll {
          LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(entries.indices, id: \.self) { i in
              let entry = entries[i]
              let active = i == selected
              Button {
                if isPDF {
                  pdf.go(i)
                } else {
                  source = false
                  jump = i
                }
                outline = false
              } label: {
                Text(entry.text).mobileFont(15, active ? .semibold : .regular)
                  .multilineTextAlignment(
                    .leading
                  )
                  .fixedSize(horizontal: false, vertical: true).padding(
                    .leading, CGFloat(max(0, entry.level - 1)) * 12 + 10
                  )
                  .padding(.trailing, 8).padding(.vertical, 7).frame(
                    maxWidth: .infinity, minHeight: 40, alignment: .leading
                  )
                  .background(
                    active ? HouseColor.fill : Color.clear, in: RoundedRectangle(cornerRadius: 8))
              }.accessibilityAddTraits(active ? .isSelected : []).id(i)
            }
          }
        }
        .onChange(of: selected) {
          if pad && width >= 1000 && !focused { proxy.scrollTo(selected, anchor: .center) }
        }
      }
    }.padding(12)
  }

  /// The file on show as its actions see it, with what the screen does for each: finding, commenting, saving,
  /// sharing and clearing highlights; stepping through the folder and Focus while the reader sits beside it.
  func actionHost(_ doc: ReadDocument) -> MobileActionHost {
    var services: [Any] = [
      ReaderActionServices(
        findsText: Self.findsText(doc),
        openFind: {
          find.presented = true
          findFocused = true
        },
        canStepMatch: find.canStep, stepMatch: { find.step($0) },
        hasSelection: comments.selection != nil, beginComment: { comments.begin() },
        hasMarks: marks.map { clearedMarks != $0 } ?? false,
        clearMarks: {
          clearedMarks = marks
          find.clearMarks()
        },
        prepare: { share in
          #if os(iOS)
            prepare(doc, share: share)
          #endif
        })
    ]
    services += Self.placeServices(path: path, paths: orderedPaths.contains(path) ? orderedPaths : siblings,
                                   controls: controls, split: split, focused: focused)
    return MobileActionHost(shown: MobileActionHost.file(path, kinds: core.kinds, host: profile.id), questions: questions,
                            services: services, failure: { self.error = $0 })
  }

  /// What the reader beside a folder gives its actions: stepping through `paths` while it has the iPad's controls and
  /// the file is among them, and Focus while it is not one of two readers side by side.
  static func placeServices(path: String, paths: [String], controls: PadControls?, split: Bool, focused: Bool) -> [Any] {
    guard let controls else { return [] }
    var services: [Any] = []
    if let index = paths.firstIndex(of: path) {
      services.append(FolderStepping(paths: paths, index: index, open: controls.open))
    }
    if !split { services.append(ReaderFocus(isFocused: focused, toggle: controls.focus)) }
    return services
  }

  /// Previous or Next beside the file's position.
  func navigationButton(_ action: FileActionContribution, _ context: FileActionContext) -> some View {
    IconButton(label: action.title(context), symbol: action.symbol?(context) ?? "", circle: false) {
      action.start(context)
    }.disabled(!action.isEnabled(context))
  }

  /// An action as a menu item, with its shortcut where the item takes it, such as ⌘F for Find in Document.
  func menuItem(_ action: FileActionContribution, _ context: FileActionContext) -> some View {
    Button(action.title(context)) { action.start(context) }
      .actionShortcut(Self.shortcut(action, context))
      .disabled(!action.isEnabled(context))
  }

  /// Where the reader's keys act for what it shows (`KeyPlace`): the viewer for an image or a video, the document for a
  /// page or a PDF.
  static func keyPlace(_ doc: ReadDocument) -> KeyPlace {
    switch doc.viewer { case .image, .video: .viewer; case .page, .pdf: .document }
  }

  /// The reader as the one key rule of both apps reads it (`ReaderKeyRoute`): an image or a video, a document, or a web
  /// page drawn from the file's own HTML, which takes its own keys; and whether text is typed.
  static func keyRoute(_ doc: ReadDocument, source: Bool, typing: Bool) -> ReaderKeyRoute {
    let showing: ReaderKeyRoute.Showing =
      switch doc.viewer {
      case .image, .video: .media
      case .page: doc.isHTML && !source ? .webPage : .document
      case .pdf: .document
      }
    return ReaderKeyRoute(showing: showing, typing: typing)
  }

  /// Whether text is typed in the reader: in the find field, in the comment editor, in any other field of the app or
  /// in a field inside the page on show.
  static func typing(findFocused: Bool, commenting: Bool, editingText: Bool, pageTyping: Bool) -> Bool {
    findFocused || commenting || editingText || pageTyping
  }

  private var typing: Bool {
    Self.typing(findFocused: findFocused, commenting: comments.draft != nil, editingText: textEntry.isEditing,
                pageTyping: pageTyping.isTyping)
  }

  /// The shortcut an item takes and draws: the action's own, where mobile draws shortcuts and it reaches, such as More
  /// on iPad (`AppSurfaces.mobile`).
  static func shortcut(_ action: FileActionContribution, _ context: FileActionContext) -> KeyShortcut? {
    AppSurfaces.mobile.drawnShortcut(action, at: context.placement)
  }

  #if os(iOS)
    func prepare(_ doc: ReadDocument, share: Bool?) {
      guard preparing == nil else { return }
      preparing = Task {
        defer { preparing = nil }
        do {
          if local == nil {
            let result: URL
            switch Self.sharedFile(doc) {
            case .playerFile:
              guard let files = files.value else { throw URLError(.notConnectedToInternet) }
              let source = try MediaSource(path: path, stamp: doc.file.stamp, files: files)
              fetched = 0
              defer { fetched = nil }
              result = try await DownloadTracker.shared.download(
                source, core: core, profile: profile.id
              ) { fetched = $0 }
            case .heldBytes:
              let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
              try FileManager.default.createDirectory(
                at: folder, withIntermediateDirectories: false)
              result = folder.appending(path: (path as NSString).lastPathComponent)
              try doc.file.data.write(to: result, options: .atomic)
            }
            local = result
          }
          if let share {
            if let local, share, ScreenEffects.presentsShareSheet(local) { sharing = true }
            if let local, !share, ScreenEffects.presentsSaveToFiles(local) { exporting = true }
          } else {
            playbackURL = local
          }
        } catch { if !Task.isCancelled { self.error = error.localizedDescription } }
      }
    }
  #endif
  /// A tapped link, as RelayBar's reader takes it (Task 117). Copy and a jump within the page are done by the page.
  func follow(_ link: ReaderLink) {
    switch link {
    case .copy, .anchor: return
    case .external(let url): openLink(url)
    case .refused(let message): show(message)
    case .file(let target):
      Task {
        let result: ReaderLink =
          if let service = files.value { await ReaderLink.open(target, from: path, files: service) }
          else { ReaderLink.refused(ReaderLinkNotice.missing((target as NSString).lastPathComponent)) }
        switch result {
        case .file(let opened): openDocument(opened)
        case .refused(let message): show(message)
        default: break
        }
      }
    }
  }
  private func show(_ message: String) {
    noticeTimer?.cancel()
    notice = message
    #if os(iOS)
      UIAccessibility.post(notification: .announcement, argument: message)
    #endif
    noticeTimer = Task {
      try? await Task.sleep(for: .seconds(7))
      if !Task.isCancelled { notice = nil }
    }
  }
  func save(_ position: ReadingPosition, _ excerpt: String?) {
    guard
      let index = profiles.value.history.firstIndex(where: {
        $0.profile == profile.id && $0.path == path
      })
    else { return }
    do {
      if let live = reader.value {
        try live.save(position: position, path: path, excerpt: excerpt)
      } else {
        try profiles.update { value in
          value.history[index].position = position
          if let excerpt { value.history[index].excerpt = excerpt }
        }
      }
      document?.position = position
    } catch { self.error = error.localizedDescription }
  }
}

struct ImagePage: View {
  let doc: ReadDocument
  @State var image: CGImage?
  @Environment(\.padReader) private var pad
  @Environment(\.contentSwap) private var contentSwap
  var body: some View {
    VStack(spacing: 0) {
      ZStack {
        if let image {
          // The picture fades in when it is decoded rather than appearing from nothing (Task 119).
          Image(decorative: image, scale: 1).resizable().scaledToFit().padding(20)
            .accessibilityLabel(doc.title)
            .transition(Motion.appearing)
        }
      }.frame(maxWidth: .infinity, maxHeight: .infinity)
      PageScroll {
        VStack(alignment: .leading, spacing: 8) {
          if !pad {
            Capsule().fill(HouseColor.fill).frame(width: 36, height: 5).frame(maxWidth: .infinity)
          }
          if !pad {
            Text(doc.title).mobileFont(17, .semibold)
            Text(
              [
                doc.details["Dimensions"], (doc.path as NSString).pathExtension.uppercased(),
                ByteCountFormatter.string(
                  fromByteCount: Int64(doc.file.data.count), countStyle: .file),
              ].compactMap { $0 }.joined(separator: " · ")
            ).secondaryText()
          }
          let details = doc.imageDetails
          ForEach(details.prompts) { row in
            Text(row.label).secondaryText().padding(.top, 6)
            Text(row.value).mobileFont(15).textSelection(.enabled)
          }
          let identity = pad ? [
            MetadataRow(label: "Dimensions", value: doc.details["Dimensions"] ?? ""),
            MetadataRow(label: "File size", value: ByteCountFormatter.string(fromByteCount: Int64(doc.file.data.count), countStyle: .file))
          ] : []
          LazyVGrid(
            columns: pad
              ? Array(repeating: GridItem(.flexible()), count: 2)
              : [GridItem(.adaptive(minimum: 85), alignment: .topLeading)], alignment: .leading,
            spacing: 8
          ) {
            ForEach(details.rows + details.capture + identity) { row in
              if pad {
                VStack(spacing: 5) {
                  Hairline()
                  HStack {
                    Text(row.label).secondaryText()
                    Spacer()
                    Text(row.value).mobileFont(14)
                  }
                }
              } else {
                VStack(alignment: .leading, spacing: 2) {
                  Text(row.label).secondaryText()
                  Text(row.value).mobileFont(15).textSelection(.enabled)
                }
              }
            }
          }.padding(.top, 6)
        }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 22).padding(
          .vertical, 8)
      }.frame(maxHeight: pad ? 218 : 207).background(
        HouseColor.card,
        in: UnevenRoundedRectangle(topLeadingRadius: pad ? 0 : 24, topTrailingRadius: pad ? 0 : 24))
    }.background(HouseColor.stage).task(id: doc.id) {
      let data = doc.file.data
      let thumbnail = await Task.detached {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else {
          return nil as CGImage?
        }
        return CGImageSourceCreateThumbnailAtIndex(
          source, 0,
          [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 3072,
          ] as CFDictionary)
      }.value
      image = thumbnail
      contentSwap.ready()
    }
    .onAppear { if image != nil { contentSwap.ready() } }
  }
}

extension ReaderScreen {
  /// The Comments button: a page takes comments.
  static func takesComments(_ doc: ReadDocument) -> Bool {
    switch doc.viewer { case .page: true; case .image, .video, .pdf: false }
  }
  /// The find bar: a page or a PDF.
  static func findsText(_ doc: ReadDocument) -> Bool {
    switch doc.viewer { case .page, .pdf: true; case .image, .video: false }
  }
  /// What needs no page drawn is ready once it is read: a video.
  static func readyWhenOpened(_ doc: ReadDocument) -> Bool {
    switch doc.viewer {
    case .video: true
    case .page, .image, .pdf: false
    }
  }
  /// The caption under the title: an image's place among its folder's images, or else the folder.
  static func captionsImage(_ doc: ReadDocument) -> Bool {
    switch doc.viewer { case .image: true; case .page, .video, .pdf: false }
  }
  /// The control at the end of the top bar: Pin for an image, the outline for a PDF, the Source switch for a page.
  enum BarControl: String { case pin, outline, sourceSwitch }
  static func barControl(_ doc: ReadDocument) -> BarControl {
    switch doc.viewer {
    case .image: .pin
    case .pdf: .outline
    case .page, .video: .sourceSwitch
    }
  }
  /// The iPad's On this page button: a PDF with an outline, or a rendered page that is not HTML, shown rendered.
  static func offersOutline(_ doc: ReadDocument, outlineEntries: Int, source: Bool) -> Bool {
    doc.viewer == .pdf ? outlineEntries > 0 : doc.html != nil && !doc.isHTML && !source
  }
  /// What is shared, saved or played: a video is fetched for the player; every other file is the bytes on show.
  enum SharedFile: String { case playerFile, heldBytes }
  static func sharedFile(_ doc: ReadDocument) -> SharedFile {
    switch doc.viewer {
    case .video: .playerFile
    case .page, .image, .pdf: .heldBytes
    }
  }
}
