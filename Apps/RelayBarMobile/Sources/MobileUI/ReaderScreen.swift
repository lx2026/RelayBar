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


private struct ReaderUpdate: Equatable {
  var generation: Int
  /// The plugins the running tree mounts for the host, so the page opens again when one comes or goes.
  var mounted: [String]
}

/// Resize only when a control actually changes layout. The page itself
/// follows the parent's exact bounds throughout a sidebar or divider drag.
struct ReaderLayout: Equatable {
  let narrowTitle, stackedFind, compactTools, segmentedSource, folderButtons, outlineRail: Bool

  init(width: CGFloat) {
    narrowTitle = width < 390
    stackedFind = width < 420
    compactTools = width < 600
    segmentedSource = width >= 740
    folderButtons = width >= 880
    outlineRail = width >= 1000
  }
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
  @Environment(\.prefersSideToolbar) private var sideToolbar
  @Environment(\.readerControls) private var controls
  @Environment(\.readerFocused) var focused
  @Environment(\.renderingGallery) var snapshot
  @Environment(\.splitReader) private var split
  var openFolder: (String) -> Void = { _ in }
  /// Opens a file a link in the page points to.
  var openDocument: (String) -> Void = { _ in }
  var orderedPaths: [String] = []
  @State private var layout = ReaderLayout(width: 0)
  @Environment(\.dynamicTypeSize) private var typeSize
  var galleryOutline = false
  var galleryHeadings: [String] = []
  var galleryInternet: Bool?
  /// A link's notice or a video download's progress, for the screen gallery.
  var galleryNotice: String?
  var galleryFetched: Int64?
  /// The reader's message in place of a file, for the screen gallery.
  var galleryError: String?
  @State private var mountedPlugins: [String] = []
  @State private var local: URL?
  @State private var playbackURL: URL?
  @State private var exporting = false
  @State private var preparing: Task<Void, Never>?
  @State private var sharing = false
  var galleryImage: CGImage? = nil
  @State var document: ReadDocument?
  @Environment(\.scenePhase) private var phase
  /// Comments on the page on show, gated by the Comments plugin.
  @StateObject var comments = ReaderComments()
  @StateObject var find = ReaderFind()
  /// The viewer on show, made from the definition of the file's viewer.
  @StateObject var stage = ViewerStage()
  @FocusState private var findFocused: Bool
  /// Whether a field inside the page on show has the focus, and whether any other field of the app has: the reader's
  /// keys are never taken while text is typed (`ReaderKeyRoute`).
  @StateObject private var pageTyping = PageTyping()
  @StateObject private var textEntry = TextEntryWatch()
  @State private var clearedMarks: ReaderMarks?
  @State private var outline = false
  @Environment(\.homeActions) private var home
  @StateObject private var readingScroll = ReadingScroll()
  @State private var permissionRequest: Bool?
  private var floatingReader: Bool { home != nil && !split && (sideToolbar || !pad) }
  private var internetAllowed: Bool {
    galleryInternet ?? profiles.value.hosts.first { $0.id == profile.id }?.allowsInternetResources ?? false
  }
  @State private var error = ""
  /// A short notice for a link the reader did not open; it goes after seven seconds, as in RelayBar.
  @State private var notice: String?
  @State private var noticeTimer: Task<Void, Never>?
  /// Bytes of a video downloaded so far, while it is being downloaded.
  @State private var fetched: Int64?
  // Not private: it has no property wrapper, so Swift 6.2 counts it in the memberwise initializer and makes that private.
  var openLink = ScreenEffects.LinkOpener()
  /// Told when the file is drawn, so the file before can give way to it (Task 119).
  @Environment(\.contentSwap) private var contentSwap

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      if let doc = document {
        let actions = core.runtime.contributions(ReaderKeys.FileActions.self, realm: profile.realm)
        let session = stage.session(for: doc)
        let host = actionHost(doc)
        if !floatingReader {
          readerBar(doc, session: session, actions: actions, host: host)
        }
        if titleBelowControls {
          documentTitle(doc).padding(.horizontal, 16).padding(.bottom, 6)
        }
        if find.presented && Self.findsText(doc) {
          findBar(actions: actions, host: host)
        }
        if pad && !floatingReader { Hairline() }
        CommentsNotice(comments: comments)
        if doc.changed {
          Text("Changed since you read it").secondaryText().padding(.horizontal, 20)
        }
        if let view = ReaderViewers.view(doc.viewerDefinition.id) {
          view.make(session, ViewerChrome(showsRail: false, pad: pad, focused: focused, ready: { contentSwap.ready() }))
            .environment(\.readerViewerHost, viewerHost(doc))
            .environment(\.readingScroll, floatingReader ? readingScroll : nil)
            .padding(.bottom, floatingReader && !Self.takesPageTools(doc) && !find.presented ? 68 : 0)
        }
        if files.value == nil {
          Text("Saved copy from \(doc.file.date.formatted(.relative(presentation: .named)))")
            .secondaryText().padding(.horizontal, 12).padding(.vertical, 6).card(15).frame(
              maxWidth: .infinity)
        }
      } else if error.isEmpty && galleryError == nil {
        AfterLoadingWait { Text("Opening document…").secondaryText() }
          .frame(maxWidth: .infinity, maxHeight: .infinity)
      }
      if let message = galleryError ?? (error.isEmpty ? nil : error) {
        // On iPad, clear of the sidebar button, as the reader's own bar is when a file is on show.
        Text(message).padding(20).padding(.leading, max((controls?.leadingInset ?? 0) - 8, 0))
      }
    }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).background(
      HouseColor.paper
    )
    #if os(iOS)
    .containerBackground(for: .navigation) {
      if sideToolbar && home?.showing == false {
        (readingScroll.paper ?? HouseColor.paper).ignoresSafeArea()
      } else {
        HouseColor.paper.ignoresSafeArea()
      }
    }
    .toolbar {
      if #available(iOS 27.1, *), floatingReader, sideToolbar, home?.showing == false, let doc = document {
        ToolbarItem(placement: .topBarTrailing) {
          documentMenu(doc)
        }.axisBehavior(.verticalPreferred).visibilityPriority(.high)
      }
    }
    .overlay(alignment: .bottom) {
      if let home, floatingReader, !find.presented, !typing, !home.showing {
        HStack(spacing: 8) {
          HomeBar(title: (path as NSString).lastPathComponent, actions: home,
                  showNavigation: !sideToolbar, minimized: readingScroll.collapsed)
          if !sideToolbar, let doc = document {
            documentMenu(doc).mobileGlassSurface(in: Circle(), interactive: true)
          }
        }
        .padding(.horizontal, 14).padding(.bottom, 8)
        .padding(.top, 18)
        .background {
          let paper = readingScroll.paper ?? HouseColor.paper
          LinearGradient(colors: [paper.opacity(0), paper.opacity(0.74), paper],
                         startPoint: .top, endPoint: .bottom)
            .ignoresSafeArea(edges: .bottom)
            .allowsHitTesting(false)
        }
      }
    }
    .background {
      if floatingReader, home?.showing == false, let doc = document {
        let actions = core.runtime.contributions(ReaderKeys.FileActions.self, realm: profile.realm)
        let host = actionHost(doc)
        let route = Self.keyRoute(doc, session: stage.session(for: doc), typing: typing, page: pageTyping)
        ReaderShortcuts(registry: actions, host: host, route: route)
        ReaderKeyPresses(registry: actions, host: host, route: route)
      }
    }
    .sheet(isPresented: Binding(get: { floatingReader && outline }, set: { outline = $0 })) {
      if let doc = document {
        outlineSheet(doc)
      }
    }
    .sheet(isPresented: Binding(get: { floatingReader && comments.listed }, set: { comments.listed = $0 })) {
      ReaderCommentList(comments: comments)
    }
    .sheet(isPresented: Binding(get: { floatingReader && comments.draft != nil },
                                set: { if !$0 { comments.draft = nil } })) {
      if let draft = comments.draft {
        ReaderCommentEditor(quote: draft.quote.exact, bodyText: "", comments: comments, save: comments.add)
          .commentEditorPresentation()
      }
    }
    #endif
    .alert(
      "Internet resources for \(profile.host)",
      isPresented: Binding(get: { permissionRequest != nil }, set: { if !$0 { permissionRequest = nil } }),
      presenting: permissionRequest
    ) { allow in
      Button(allow ? "Allow for This Host" : "Block for This Host") {
        do {
          try profiles.update { value in
            if let i = value.hosts.firstIndex(where: { $0.id == profile.id }) {
              value.hosts[i].allowsInternetResources = allow
            }
          }
        } catch { show(error.localizedDescription) }
      }
      Button("Cancel", role: .cancel) {}
    } message: { allow in
      Text(allow
        ? "All HTML previews on this host will be able to request internet resources. External sites may receive requests when you open a file."
        : "Block internet resources for all HTML previews on this host. The current preview will reload.")
    }
    // The find bar takes its room sliding down, and the page makes room with it (Task 119).
    .animation(Motion.movement(Motion.space), value: find.presented)
    .clipped()
    .background {
      if floatingReader && sideToolbar {
        (readingScroll.paper ?? HouseColor.paper).ignoresSafeArea()
      }
    }
    .overlay(alignment: .bottom) {
      if let notice = notice ?? galleryNotice {
        Text(notice).mobileFont(15).multilineTextAlignment(.center)
          .padding(.horizontal, 16).padding(.vertical, 12).card(14)
          .frame(maxWidth: 560).padding(16).padding(.bottom, floatingReader ? 62 : 0)
          .accessibilityAddTraits(.isStaticText)
          .onTapGesture { self.notice = nil }
          .transition(Motion.floating())
      }
    }
    .onAppear { if !snapshot { comments.connect(core.runtime.service(CommentAccess.self, realm: profile.realm)) } }
    .onChange(of: files.generation) {
      if !snapshot { comments.connect(core.runtime.service(CommentAccess.self, realm: profile.realm), changed: true) }
    }
    .onReceive(core.runtime.$statuses) { _ in
      guard !snapshot else { return }
      comments.connect(core.runtime.service(CommentAccess.self, realm: profile.realm))
    }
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
          comments.show(MobileActionHost.file(path, kinds: core.kinds, host: profile.id))
          let result = try await live.open(path, holding: document?.file)
          try Task.checkCancellation()
          if document?.file.stamp != result.file.stamp
            || (document?.html == nil) != (result.html == nil)
          {
            // On opening, a table or notebook with an open comment only its text holds shows as text, as the Mac
            // reader does; the switch stays to show it rendered.
            if document == nil, result.rendersStructured, let wish = comments.opening(),
               await wish(result.file.data, (result.path as NSString).pathExtension, result.source) {
              try Task.checkCancellation()
              stage.session(for: result).sourceToggle?.setShowsSource(true)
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
        stage.close()
        preparing?.cancel()
        noticeTimer?.cancel()
        if let local { try? FileManager.default.removeItem(at: local.deletingLastPathComponent()) }
      }
    #endif
    .onGeometryChange(for: ReaderLayout.self) { ReaderLayout(width: $0.size.width) } action: { layout = $0 }
    .mobileWorkPane()
    // ImageRenderer has no presentation host for a system sheet.
    .bottomPanel(shown: !pad && galleryOutline, fraction: 0.68) {
      if let doc = document { outlineView(doc) }
    }
  }
  /// "On this page" of the viewer on show, or the screen gallery's headings.
  private func entries(_ model: (any OutlineModel)?) -> [OutlineEntry] {
    guard !galleryHeadings.isEmpty else { return model?.entries ?? [] }
    return galleryHeadings.map { text in
      let level = text.prefix { $0 == "#" }.count
      return OutlineEntry(title: String(text.dropFirst(level)).trimmingCharacters(in: .whitespaces), level: max(1, level))
    }
  }
  private func outlineSheet(_ doc: ReadDocument) -> some View {
    NavigationStack {
      outlineView(doc, inSheet: true)
        .navigationTitle("On this page")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .modifier(MobileClose(label: "Close outline", action: { outline = false }))
    }
    .presentationDetents([.fraction(0.68), .large])
    .presentationDragIndicator(.visible)
  }

  private func outlineView(_ doc: ReadDocument, inSheet: Bool = false) -> some View {
    let model = stage.session(for: doc).outline
    let entries = entries(model)
    let selected = model?.active ?? entries.firstIndex { $0.title == doc.position.heading } ?? 0
    return VStack(alignment: .leading, spacing: 6) {
      if !inSheet {
        HStack {
          Text("On this page").mobileFont(pad ? 14 : 20, .semibold)
          Spacer()
          Text(model?.label ?? "").secondaryText()
        }.padding(.horizontal, 12)
        Hairline()
      } else if let label = model?.label, !label.isEmpty {
        Text(label).secondaryText().padding(.horizontal, 16)
      }
      ScrollViewReader { proxy in
        PageScroll {
          LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(entries.indices, id: \.self) { i in
              let entry = entries[i]
              let active = i == selected
              Button {
                model?.go(i)
                outline = false
              } label: {
                Text(entry.title).mobileFont(15, active ? .semibold : .regular)
                  .multilineTextAlignment(
                    .leading
                  )
                  .fixedSize(horizontal: false, vertical: true).padding(
                    .leading, CGFloat(max(0, entry.level - 1)) * 12 + 10
                  )
                  .padding(.trailing, 8).padding(.vertical, 7).frame(
                    maxWidth: .infinity, minHeight: MobileMetrics.target, alignment: .leading
                  )
                  .background(
                    active ? HouseColor.fill : Color.clear, in: RoundedRectangle(cornerRadius: 8))
              }.accessibilityAddTraits(active ? .isSelected : []).id(i)
            }
          }
        }
        .onChange(of: selected) {
          if pad && layout.outlineRail && !focused { proxy.scrollTo(selected, anchor: .center) }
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
        commenting: comments,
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
    return MobileActionHost(shown: MobileActionHost.file(path, kinds: core.kinds, host: profile.id),
                            questions: questions, services: services, failure: { self.error = $0 })
  }

  /// What the view of the viewer on show is given.
  func viewerHost(_ doc: ReadDocument) -> ReaderViewerHost {
    return ReaderViewerHost(
      path: path, files: files.value, filesGeneration: files.generation, host: profile.host, find: find,
      comments: comments, typing: pageTyping, marks: marks == clearedMarks ? nil : marks, form: paperForm,
      internet: internetAllowed,
      scripts: scriptPort.value == true, follow: follow, save: save, fail: { self.error = $0 },
      outline: { AnyView(outlineView(doc)) }, hasOutline: !entries(stage.session(for: doc).outline).isEmpty,
      playback: playbackURL, fetched: fetched,
      play: {
        #if os(iOS)
          prepare(doc, share: nil)
        #endif
      },
      cancel: { preparing?.cancel() }, galleryOutline: galleryOutline, galleryImage: galleryImage,
      galleryFetched: galleryFetched)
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

  private var titleBelowControls: Bool {
    pad && split && (layout.narrowTitle || typeSize.isAccessibilitySize)
  }

  private func documentTitle(_ doc: ReadDocument) -> some View {
    VStack(alignment: .leading, spacing: 1) {
      Text(doc.title).mobileFont(16, .semibold).truncationMode(.middle)
      if doc.title != (path as NSString).lastPathComponent && !typeSize.isAccessibilitySize {
        Text((path as NSString).lastPathComponent).secondaryText().truncationMode(.middle)
      }
    }.lineLimit(1)
  }

  @ViewBuilder private func internetAction(_ doc: ReadDocument) -> some View {
    if doc.isHTML {
      Button {
        permissionRequest = !internetAllowed
      } label: {
        Label(internetAllowed ? "Internet resources allowed…" : "Internet resources blocked…",
              systemImage: internetAllowed ? "globe" : "shield")
      }
    }
  }

  #if os(iOS)
  private func documentMenu(_ doc: ReadDocument) -> some View {
    let session = stage.session(for: doc)
    let actions = core.runtime.contributions(ReaderKeys.FileActions.self, realm: profile.realm)
    let host = actionHost(doc)
    let parent = (path as NSString).deletingLastPathComponent
    return Menu {
      Section {
        if let toggle = session.sourceToggle {
          Button(toggle.showsSource ? "Show rendered" : "Show source",
                 systemImage: toggle.showsSource ? "doc.richtext" : "chevron.left.forwardslash.chevron.right") {
            toggle.setShowsSource(!toggle.showsSource)
          }
        }
        if Self.offersOutline(session) {
          Button("On this page", systemImage: "list.bullet") { outline = true }
        }
        if Self.takesPageTools(doc), comments.connected != nil {
          let count = comments.entries.count(where: { $0.status == .open })
          Button(count == 0 ? "Comments" : "Comments (\(count))", systemImage: "text.bubble") {
            comments.listed = true
          }
        }
        internetAction(doc)
      }
      PlacedFileActions(registry: actions, place: .viewerMenu(order: 0, separatorBefore: false),
                        host: host, content: menuItem)
      Section {
        Button("Show in " + (parent as NSString).lastPathComponent, systemImage: "folder") { openFolder(parent) }
        if let controls {
          if controls.canGoForward { Button("Forward", systemImage: "chevron.forward", action: controls.next) }
          if controls.canSplit { Button("Open beside reader", systemImage: "rectangle.split.2x1", action: controls.split) }
          PlacedFileActions(registry: actions, place: .navigation(order: 0), host: host, content: menuItem)
        }
        if Self.barControl(doc) == .pin {
          PlacedFileActions(registry: actions, place: .viewerBar(order: 0), host: host, content: menuItem)
        }
        PlacedFileActions(registry: actions, place: .viewerBarEnd(order: 0), host: host, content: menuItem)
      } header: {
        Text(verbatim: displayPath(parent, home: profiles.value.homeFolders?[profile.id]))
      }
    } label: {
      Glyph(doc.isHTML && internetAllowed ? "ellipsis.circle.fill" : "ellipsis")
        .font(.system(size: MobileMetrics.symbol, weight: .medium)).mobileControlTarget()
    }
    .menuStyle(.borderlessButton).menuIndicator(.hidden).tint(HouseColor.ink).fixedSize()
    .accessibilityLabel("Document actions")
    .accessibilityValue(doc.isHTML && internetAllowed ? "Internet resources allowed" : "")
    .disabled(preparing != nil)
  }
  #endif

  /// Keep the title flexible while the navigation and action groups retain their touch targets.
  private func readerBar(_ doc: ReadDocument, session: any ViewerSession,
                         actions: Contributions<FileActionContribution>, host: MobileActionHost) -> some View {
    let control = Self.barControl(doc)
    let compact = split || layout.compactTools || typeSize.isAccessibilitySize
    let segmented = control == .sourceSwitch && pad && !compact && layout.segmentedSource && typeSize <= .xLarge
    return MobileGlassGroup {
      HStack(spacing: 8) {
        if let inset = controls?.leadingInset, inset > 0 {
          Color.clear.frame(width: inset, height: 1)
        }
        if controls != nil { folderNavigation(actions: actions, host: host) }
        if pad {
          if !titleBelowControls { documentTitle(doc) }
        } else {
          let parent = (path as NSString).deletingLastPathComponent
          Button { openFolder(parent) } label: {
            VStack(alignment: .leading, spacing: 1) {
              if sideToolbar {
                Text(verbatim: (path as NSString).lastPathComponent)
                  .mobileFont(15, .semibold).truncationMode(.middle)
              }
              Text(Self.captionsImage(doc)
                ? imageCaption(path, position: facts[path]?.position ?? position)
                : displayPath(parent, home: profiles.value.homeFolders?[profile.id]))
                .secondaryText().truncationMode(.head)
            }.lineLimit(1).mobileControlTarget()
          }.accessibilityLabel("Open folder " + parent)
        }
        Spacer(minLength: 0)
        if segmented, let toggle = session.sourceToggle {
          Picker("Document view", selection: Binding(
            get: { toggle.showsSource }, set: { toggle.setShowsSource($0) })
          ) {
            Text("Rendered").tag(false)
            Text("Source").tag(true)
          }.pickerStyle(.segmented).labelsHidden().fixedSize()
        }
        HStack(spacing: 0) {
          if control == .pin && !compact {
            PlacedFileActions(registry: actions, place: .viewerBar(order: 0), host: host) { action, context in
              IconButton(label: action.title(context), symbol: action.symbol?(context) ?? "", circle: false) {
                action.start(context)
              }
            }
          }
          if pad {
            if (!layout.outlineRail || focused) && Self.offersOutline(session) {
              IconButton(label: "On this page", symbol: "list.bullet", circle: false) {
                outline.toggle()
              }
              .popover(isPresented: $outline) {
                outlineView(doc).frame(width: 310, height: 620).presentationCompactAdaptation(.popover)
              }
            }
          } else if session.outline != nil && control != .pin {
            IconButton(label: "On this page", symbol: "list.bullet", circle: false) { outline = true }
              .sheet(isPresented: $outline) {
                outlineSheet(doc)
              }
          }
          if control == .sourceSwitch, !segmented, !compact, let toggle = session.sourceToggle {
            let source = toggle.showsSource
            IconButton(label: source ? "Show rendered" : "Show source",
                       symbol: source ? "doc.richtext" : "chevron.left.forwardslash.chevron.right", circle: false) {
              toggle.setShowsSource(!source)
            }.foregroundStyle(source ? MobileAccent.link : HouseColor.ink)
          }
          if let controls, controls.canSplit, !compact {
            IconButton(label: "Open beside reader", symbol: "rectangle.split.2x1", circle: false,
                       action: controls.split)
          }
          if Self.takesPageTools(doc) { CommentsButton(comments: comments) }
          #if os(iOS)
            Menu {
              if compact {
                if let toggle = session.sourceToggle {
                  Button(toggle.showsSource ? "Show rendered" : "Show source",
                         systemImage: toggle.showsSource ? "doc.richtext" : "chevron.left.forwardslash.chevron.right") {
                    toggle.setShowsSource(!toggle.showsSource)
                  }
                }
                if let controls, controls.canSplit, !split {
                  Button("Open beside reader", systemImage: "rectangle.split.2x1", action: controls.split)
                }
                if control == .pin {
                  PlacedFileActions(registry: actions, place: .viewerBar(order: 0), host: host, content: menuItem)
                }
                PlacedFileActions(registry: actions, place: .viewerBarEnd(order: 0), host: host, content: menuItem)
              }
              internetAction(doc)
              PlacedFileActions(registry: actions, place: .viewerMenu(order: 0, separatorBefore: false),
                                host: host, content: menuItem)
            } label: {
              Glyph("ellipsis").font(.system(size: MobileMetrics.symbol, weight: .medium)).mobileControlTarget()
            }
            .menuIndicator(.hidden).tint(HouseColor.ink)
            .accessibilityLabel("Document actions").disabled(preparing != nil)
          #else
            Glyph("ellipsis").frame(width: 44, height: 44)
          #endif
          if !compact {
            PlacedFileActions(registry: actions, place: .viewerBarEnd(order: 0), host: host) { action, context in
              IconButton(label: action.title(context), symbol: action.symbol?(context) ?? "", circle: false) {
                action.start(context)
              }
            }
          }
        }.buttonStyle(.plain).mobileGlassSurface(in: Capsule())
      }
    }.background {
      let route = Self.keyRoute(doc, session: session, typing: typing, page: pageTyping)
      ReaderShortcuts(registry: actions, host: host, route: route)
      ReaderKeyPresses(registry: actions, host: host, route: route)
    }
    .padding(.leading, pad ? 12 : 18)
    .padding(.trailing, split && controls == nil ? 64 : 12)
    .padding(.bottom, 5)
  }

  @ViewBuilder
  private func folderNavigation(actions: Contributions<FileActionContribution>, host: MobileActionHost) -> some View {
    let parent = (path as NSString).deletingLastPathComponent
    let paths = orderedPaths.contains(path) ? orderedPaths : siblings
    let folder = (parent as NSString).lastPathComponent
    if !split && layout.folderButtons && typeSize <= .xLarge {
      HStack(spacing: 0) {
        Button { openFolder(parent) } label: {
          Label(folder, systemImage: "chevron.left")
            .lineLimit(1).truncationMode(.middle).padding(.horizontal, 10).mobileControlTarget()
        }.accessibilityLabel("Back to " + parent)
        if let i = paths.firstIndex(of: path) {
          Divider().frame(height: 18)
          PlacedFileActions(registry: actions, place: .navigation(order: 0), host: host,
                            including: { $0.order ?? 0 < 1 }, content: navigationButton)
          Text("\(i + 1) of \(paths.count)").secondaryText().monospacedDigit().fixedSize()
          PlacedFileActions(registry: actions, place: .navigation(order: 0), host: host,
                            including: { $0.order ?? 0 >= 1 }, content: navigationButton)
        }
      }.buttonStyle(.plain).mobileGlassSurface(in: Capsule())
    } else {
      Menu {
        Button("Back to " + folder) { openFolder(parent) }
        if let i = paths.firstIndex(of: path) {
          Text("\(i + 1) of \(paths.count)")
          PlacedFileActions(registry: actions, place: .navigation(order: 0), host: host, content: menuItem)
        }
      } label: {
        Glyph("chevron.left").mobileControlTarget()
      }
      .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
      .accessibilityLabel("Folder navigation").mobileGlassSurface(in: Circle(), interactive: true)
    }
  }

  private func findBar(actions: Contributions<FileActionContribution>, host: MobileActionHost) -> some View {
    // Keep keyboard focus as the adjacent controls move to a second line.
    let stacked = layout.stackedFind || typeSize.isAccessibilitySize
    let layout = stacked ? AnyLayout(VStackLayout(alignment: .trailing, spacing: 6))
                         : AnyLayout(HStackLayout(spacing: 8))
    return MobileGlassGroup {
      layout {
        HStack(spacing: 6) {
          Glyph("magnifyingglass").foregroundStyle(HouseColor.muted)
          if snapshot {
            Text(find.query).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
          } else {
            TextField(mobile: "Find in document", text: $find.query)
              .focused($findFocused).onSubmit { find.step(1) }
          }
          if !find.query.isEmpty && !find.searching {
            Text((find.count ?? 0) == 0 ? "No matches" : "\(find.position) of \(find.count == 5000 ? "5,000+" : (find.count ?? 0).formatted())")
              .secondaryText().monospacedDigit().lineLimit(1).dynamicTypeSize(...DynamicTypeSize.xxxLarge)
          }
        }.mobileFont(16).padding(.horizontal, 14).frame(minHeight: 44).mobileGlassSurface(in: Capsule())
        HStack(spacing: 0) {
          PlacedFileActions(registry: actions, place: .findBar(order: 0), host: host) { action, context in
            IconButton(label: action.title(context), symbol: action.symbol?(context) ?? "", circle: false) {
              action.start(context)
            }.actionShortcut(Self.shortcut(action, context)).disabled(!action.isEnabled(context))
          }
          IconButton(label: "Close Find", symbol: "xmark", circle: false) { find.close() }
        }.buttonStyle(.plain).mobileGlassSurface(in: Capsule())
      }
    }.frame(maxWidth: 580).padding(.horizontal, 14).padding(.vertical, 5)
      .frame(maxWidth: .infinity, alignment: .trailing)
      .onAppear { if !snapshot { findFocused = true } }
      .transition(Motion.reducesMotion ? Motion.appearing : .move(edge: .top).combined(with: .opacity))
  }

  /// Previous or Next beside the file's position.
  func navigationButton(_ action: FileActionContribution, _ context: FileActionContext) -> some View {
    IconButton(label: action.title(context), symbol: action.symbol?(context) ?? "", circle: false) {
      action.start(context)
    }.disabled(!action.isEnabled(context))
  }

  /// An action as a menu item, with its shortcut where the item takes it, such as ⌘F for Find in Document.
  func menuItem(_ action: FileActionContribution, _ context: FileActionContext) -> some View {
    Button {
      action.start(context)
    } label: {
      if let symbol = action.symbol?(context) {
        Label(action.title(context), systemImage: symbol)
      } else {
        Text(action.title(context))
      }
    }
      .actionShortcut(Self.shortcut(action, context))
      .disabled(!action.isEnabled(context))
  }

  /// The reader as the one key rule of both apps reads it (`ReaderKeyRoute`): a viewer on the media stage, a document,
  /// or a page that takes its own keys, such as a file's own web page; and whether text is typed.
  /// The page's typing counts only while its web view has the keyboard.
  static func keyRoute(_ doc: ReadDocument, session: any ViewerSession, typing: Bool, page: PageTyping? = nil)
    -> ReaderKeyRoute {
    let showing: ReaderKeyRoute.Showing =
      doc.viewerDefinition.presentation == .stage ? .media : session.takesOwnKeys ? .webPage : .document
    return ReaderKeyRoute(showing: showing, typing: typing, pageTyping: page?.isTyping == true,
                          pageFocused: page?.hasFocus == true)
  }

  /// Whether text is typed in the reader's own fields: the find field, a tool on the page such as the comment editor, or
  /// any other field of the app. A field inside the page is the key rule's to weigh (`keyRoute`).
  static func typing(findFocused: Bool, toolTyping: Bool, editingText: Bool) -> Bool {
    findFocused || toolTyping || editingText
  }

  private var typing: Bool {
    Self.typing(findFocused: findFocused, toolTyping: comments.isTyping, editingText: textEntry.isEditing)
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
    let last = profiles.value.history[index]
    guard last.position != position || (excerpt != nil && excerpt != last.excerpt) else { return }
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

extension ReaderScreen {
  /// What the file's viewer can do for its kind.
  static func capabilities(_ doc: ReadDocument) -> ViewerCapabilities { doc.viewerDefinition.capabilities(doc.kind.id) }
  /// The tools on the page, such as Comments.
  static func takesPageTools(_ doc: ReadDocument) -> Bool { capabilities(doc).contains(.pageTools) }
  /// The find bar.
  static func findsText(_ doc: ReadDocument) -> Bool { capabilities(doc).contains(.find) }
  /// What needs no page drawn is ready once it is read, such as a video.
  static func readyWhenOpened(_ doc: ReadDocument) -> Bool { doc.viewerDefinition.readiness == .whenOpened }
  /// The caption under the title: the file's place among its folder's media, or else the folder.
  static func captionsImage(_ doc: ReadDocument) -> Bool { capabilities(doc).contains(.placeInFolder) }
  /// The control at the end of the top bar: the file's own actions, such as Pin, for a viewer that places the file in
  /// its folder; the outline for a viewer with one and no Source switch; else the Source switch where the session
  /// offers one.
  enum BarControl: String { case pin, outline, sourceSwitch }
  static func barControl(_ doc: ReadDocument) -> BarControl {
    let capabilities = capabilities(doc)
    if capabilities.contains(.placeInFolder) { return .pin }
    return capabilities.contains(.outline) && !capabilities.contains(.sourceToggle) ? .outline : .sourceSwitch
  }
  /// The iPad's On this page button: while the session offers an outline and does not show the source.
  static func offersOutline(_ session: any ViewerSession) -> Bool {
    session.outline != nil && session.sourceToggle?.showsSource != true
  }
  /// What is shared, saved or played: what the viewer fetches for a player, or else the bytes on show.
  enum SharedFile: String { case playerFile, heldBytes }
  static func sharedFile(_ doc: ReadDocument) -> SharedFile {
    doc.viewerDefinition.remote.fetch == .playerFile ? .playerFile : .heldBytes
  }
}
