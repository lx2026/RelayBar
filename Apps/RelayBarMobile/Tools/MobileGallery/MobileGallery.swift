#if os(macOS)
  import AppKit
  import Composition
  import CompositionUI
  import DocumentReview
  import CompositionFixtures
  import WebKit
  import HouseStyle
  import ImageIO
  import MobileCore
  import ReaderCore
  // The gallery draws the app's own screens, so it reads MobileUI's internals; it is a debug tool, run with
  // `swift run ScreenGallery`, and no app target links it.
  @testable import MobileUI
  import SwiftUI
  import UniformTypeIdentifiers

  public enum MobileGallery {
    /// A board draws an image's own picture, and every other file's page.
    static func showsPicture(_ doc: ReadDocument) -> Bool {
      doc.viewer == .image
    }
    /// `only` names the screens to write; empty writes them all.
    @MainActor public static func write(to output: URL, only: Set<String> = []) async throws {
      QuietWindow.prepareTestProcess()
      let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
      defer { try? FileManager.default.removeItem(at: root) }
      let demo = try DemoHost()
      let core = try MobileComposition(
        directory: root, cache: root.appending(path: "cache"), plugins: MobileComposition.plugins, keys: DemoKeys()
      ) {
        _, _, _ in demo
      }
      let profile = try await demo.install(
        in: core, id: UUID(uuidString: "00000000-0000-4000-8000-000000000114")!)
      do {
        try await render(core, demo, profile, output, only: only)
        await core.runtime.shutdown()
      } catch {
        await core.runtime.shutdown()
        try await removeTestStore(profile.id)
        throw error
      }
      try await removeTestStore(profile.id)
    }
    @MainActor private static func render(
      _ core: MobileComposition, _ demo: DemoHost, _ profile: Profile, _ output: URL,
      only: Set<String> = []
    ) async throws {
      core.demand.show(profile.id, in: UUID())
      await core.runtime.settled()
      let deadline = ContinuousClock.now + .seconds(5)
      while core.runtime.service(Readers.self, realm: profile.realm) == nil,
        ContinuousClock.now < deadline
      {
        try await Task.sleep(for: .milliseconds(10))
      }
      let prefs = core.profiles
      guard let live = core.runtime.service(Readers.self, realm: profile.realm)
      else { throw CompositionError("The demo reader did not start.") }
      let workspace = HostWorkspace(
        core: core, profile: profile, profiles: prefs, initialRoute: nil,
        choose: { _ in }, resume: { _, _ in }, add: { _ in }, settings: {}, hosts: {}, questions: ActionQuestions())
      for name in ["monday-planning", "eval-protocol-v2", "check-in"] {
        _ = try await live.open(DemoHost.sessions + "/" + name + ".md")
      }
      _ = try await live.open(DemoHost.image)
      var study = try await live.open(DemoHost.article)
      study.position.heading = "Where layout exemplars help"
      try live.save(position: study.position, path: study.path)
      var data = prefs.value
      data.set(dataSaverPlugin, for: profile.id, enabled: false)
      let report = try await live.open(DemoHost.report)
      let picture = try await live.open(DemoHost.image)
      guard let source = CGImageSourceCreateWithData(picture.file.data as CFData, nil),
        let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
      else { throw CocoaError(.fileReadCorruptFile) }
      let notebook = try await live.open(DemoHost.folder + "/study.ipynb")
      let table = try await live.open(DemoHost.folder + "/metrics.csv")
      let html = try await live.open(DemoHost.folder + "/eval.html")
      let json = try await live.open(DemoHost.folder + "/metrics.json")
      let video = try await live.open(DemoHost.folder + "/walkthrough.mp4")
      let text = try await live.open(DemoHost.folder + "/training.log")
      try prefs.update { $0 = data }
      var facts: [String: RowFacts] = [:]
      for directory in [
        DemoHost.folder, DemoHost.folder + "/samples", DemoHost.folder + "/notes",
        DemoHost.sessions,
      ] {
        let siblings = try demo.list(directory)
        for row in siblings {
          let path = (directory as NSString).appendingPathComponent(row.name)
          var fact = RowFacts(stamp: row.stamp)
          if row.stamp.directory {
            fact.count = try demo.list(path).count
          } else if imageFile(path, kinds: live.placeKinds),
            let bytes = try await live.thumbnail(path: path, stamp: row.stamp, limit: 2 << 20),
            let source = CGImageSourceCreateWithData(bytes as CFData, nil)
          {
            fact.position = imagePosition(path, rows: siblings, kinds: live.placeKinds)
            fact.image = CGImageSourceCreateImageAtIndex(source, 0, nil)
          }
          if path.hasSuffix(".md") {
            fact.preview = DocumentPreview(
              String(decoding: try demo.read(path, limit: 65536), as: UTF8.self))
          }
          facts[path] = fact
        }
      }
      let folder = FolderScreen(
        workspace: workspace, path: DemoHost.folder, homePath: demo.home(), files: workspace.files,
        reader: live,
        limit: 2 << 20,
        history: data.history, actions: nil, open: { _ in }, rows: try demo.list(DemoHost.folder))
      func reader(
        _ doc: ReadDocument, page: CGImage? = nil, headings: [String] = [], internet: Bool? = nil,
        review: ReaderComments = ReaderComments(), find: ReaderFind = ReaderFind(),
        notice: String? = nil, fetched: Int64? = nil
      ) -> ReaderScreen {
        review.connect(workspace.files.value?.reviewFiles)
        return ReaderScreen(
          path: doc.path, profile: profile, core: core, profiles: prefs,
          reader: workspace.readerPort,
          scriptPort: core.runtime.port(HTMLScripts.self, realm: profile.realm),
          files: workspace.files, galleryHeadings: headings, galleryInternet: internet,
          galleryNotice: notice, galleryFetched: fetched,
          galleryImage: MobileGallery.showsPicture(doc) ? image : page, document: doc,
          comments: review, find: find)
      }
      func chrome(_ view: some View, path: String, back: Bool = true, state: HostState = .connected)
        -> AnyView
      {
        AnyView(
          VStack(spacing: 0) {
            view.frame(maxWidth: .infinity, maxHeight: .infinity)
            if state == .connecting {
              Text("Saved copy from this session").secondaryText().padding(6).card()
            }
            LocationBar(host: profile.host, location: path, state: state, back: back ? {} : nil) {}
          })
      }
      let idle = Profile(host: "studio-mini", account: "reader")
      let failed = Profile(host: "archive", account: "reader")
      let galleryHosts = [profile, idle, failed]
      let states: [UUID: HostState] = [
        profile.id: .connected, idle.id: .idle,
        failed.id: .failed("Couldn’t reach archive. Check the address and your network. If you use Tailscale, check both devices are connected."),
      ]
      let services = data.pinnedServices?[profile.id] ?? []
      var tabData = data
      tabData.serviceTabs = [profile.id: services]
      try prefs.update { $0.set(networkPlugin, for: profile.id, enabled: true) }
      await core.runtime.settled()
      let composer = core.composer
      composer.selection = profile.realm + "/routes.network"
      let realmTitle: (String) -> String = { $0 == profile.realm ? profile.host : $0 }
      let endpoint = Destination(name: "dashboard", port: 8080)
      let sampleKey = try await core.keyProvider.key().authorizedKey
      let logPath = DemoHost.folder + "/training.log"
      let log = String(decoding: try demo.read(logPath, limit: 65536), as: UTF8.self)
      let cacheSize = await core.cache.size(profile.id)
      let notes = DemoHost.folder + "/notes/sessions"
      let longFolder = FolderScreen(
        workspace: workspace, path: notes, homePath: demo.home(),
        files: workspace.files, reader: live, limit: workspace.thumbnailLimit,
        history: data.history,
        actions: nil, open: { _ in }, rows: try demo.list(notes))
      let completions = try await completePath("~/ru", nil, demo)
      guard let search = core.runtime.service(FileSearch.self, realm: profile.realm) else {
        throw CompositionError("The demo search did not start.")
      }
      let hits = await search.results("compar", visits: data.history, since: nil, waitForIndex: true)?.1 ?? []
      guard !hits.isEmpty else { throw CompositionError("The demo note was not indexed.") }
      let recents = await search.results("", visits: data.history, since: nil)?.1 ?? []
      let ordered = await search.results("rpmd", visits: data.history, since: nil)?.1 ?? []
      func searchPage(_ status: String?, query: String = "compar", results: [NameHit]? = nil) -> AnyView {
        AnyView(
          GoPage(
            workspace: workspace, fromHome: true, hosts: galleryHosts, states: states,
            query: query, hits: results ?? hits, searchStatus: status))
      }
      let welcome = AnyView(HostsPage(
        hosts: [], history: [], states: [:], query: .constant(""), connect: {}, settings: {}, choose: { _ in }))
      let screens: [(String, AnyView)] = [
        ("FirstHost", welcome), ("DuoFirstHost", welcome), ("PadFirstHost", welcome),
        ("WideFirstHost", welcome),
        (
          "Settings",
          AnyView(
            NavigationStack {
              SettingsContent(
                core: core, profiles: prefs, done: {}, key: sampleKey,
                sizes: [profile.id: cacheSize])
            })
        ),
        (
          "Plugins",
          AnyView(
            NavigationStack {
              PluginsWorkspace(composer: composer, layout: .stack, realmTitle: realmTitle)
            })
        ),
        (
          "PluginDetail",
          AnyView(
            PluginDetail(composer: composer, plugin: networkPlugin, realmTitle: realmTitle))
        ),
        (
          "PadPlugins",
          AnyView(
            PluginsWorkspace(composer: composer, layout: .columns, realmTitle: realmTitle))
        ),
        (
          "PadPluginsSplitHalf",
          AnyView(
            NavigationStack {
              PluginsWorkspace(composer: composer, layout: .touch, realmTitle: realmTitle)
            })
        ),
        (
          "PadPluginsSplitTwoThirds",
          AnyView(
            NavigationStack {
              PluginsWorkspace(composer: composer, layout: .touch, realmTitle: realmTitle)
            })
        ),
        (
          "DeleteConfirmation",
          AnyView(
            folder.bottomPanel(shown: true, fraction: 0.5) {
              DeleteConfirmation(question: RowRemoval.question(DemoHost.folder + "/notes.txt"), cancel: {}, confirm: {})
            })
        ),
        (
          "DeleteUndo",
          AnyView(
            VStack {
              folder
              DeletePanel(path: DemoHost.folder + "/notes.txt", submitted: false, undo: {})
            })
        ),
        ("LogFollow", AnyView(LogContent(path: logPath, content: log, paused: .constant(false)))),
        (
          "DestinationApproval",
          AnyView(
            workspace.home().bottomPanel(shown: true, fraction: 0.65) {
              ApprovalSheet(prompt: .destination(endpoint), host: profile.host, answer: { _ in })
            })
        ),
        (
          "CertificateApproval",
          AnyView(
            workspace.home().bottomPanel(shown: true, fraction: 0.65) {
              ApprovalSheet(
                prompt: .certificate(
                  .init(name: profile.privateName, port: 8443),
                  .init(subject: "Demo service", fingerprint: DemoHost.certificateFingerprint),
                  previous: nil), host: profile.host, answer: { _ in })
            })
        ),
        (
          "Hosts",
          AnyView(
            HostsPage(
              hosts: galleryHosts, history: data.history, states: states, query: .constant(""),
              connect: {}, settings: {}, choose: { _ in }))
        ),
        (
          "RemoveHost",
          AnyView(
            HostsPage(
              hosts: galleryHosts, history: data.history, states: states, query: .constant(""),
              connect: {}, settings: {}, choose: { _ in }
            ).bottomPanel(shown: true, fraction: 0.5) {
              RemoveHostConfirmation(profile: idle, cancel: {}, confirm: {})
            })
        ),
        (
          "PadRemoveHost",
          AnyView(
            HostsPage(
              hosts: galleryHosts, history: data.history, states: states, query: .constant(""),
              connect: {}, settings: {}, choose: { _ in }
            ).bottomPanel(shown: true, fraction: 0.4) {
              RemoveHostConfirmation(profile: idle, cancel: {}, confirm: {})
            })
        ),
        (
          "FirstConnection",
          AnyView(
            ConnectionSheet(
              host: profile.host, account: profile.account, prompt: .trust(DemoHost.identity),
              status: "", submitAccount: { _ in }, trust: { _ in }, submitPassword: { _, _ in },
              copyKey: {}, cancel: {}))
        ),
        (
          "Offer",
          AnyView(
            GeometryReader { geometry in
              VStack(alignment: .leading, spacing: 0) {
                Text("HTTP 403 · Forbidden").mobileFont(20, .semibold).padding(20)
                Spacer()
                LocalhostOffer(host: profile.host, title: "Notebooks", accept: {}, decline: {})
                  .frame(height: geometry.size.height * 0.65).clipShape(
                    RoundedRectangle(cornerRadius: 22))
              }.frame(maxWidth: .infinity, alignment: .leading).background(HouseColor.fill)
            })
        ),
        ("FileSearch", searchPage(NameIndex.progress(26))),
        ("FileSearchRecent", searchPage(nil, query: "", results: recents)),
        ("FileSearchLetters", searchPage(nil, query: "rpmd", results: ordered)),
        ("FileSearchLimit", searchPage(NameIndex.limitNotice)),
        ("LongFolder", chrome(longFolder, path: displayPath(notes, home: demo.home()))),
        (
          "GoCompletion",
          AnyView(
            GoPage(
              workspace: workspace, fromHome: true, hosts: galleryHosts, states: states,
              query: "~/ru", completions: completions))
        ),
        ("Home", chrome(workspace.home(), path: "Open a path, port or host", back: false)),
        ("Folder", chrome(folder, path: displayPath(DemoHost.folder, home: demo.home()))),
        ("Image", chrome(reader(picture), path: (picture.path as NSString).lastPathComponent)),
        (
          "Go",
          AnyView(
            GoPage(workspace: workspace, fromHome: true, hosts: galleryHosts, states: states))
        ),
      ]
      try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
      try prefs.update { $0.serviceTabs = tabData.serviceTabs }
      for scheme in [ColorScheme.light, .dark] {
        var variants = screens
        let serviceImage = try await dashboardSnapshot(core, profile, demo, scheme)
        variants.append(
          (
            "Tabs",
            AnyView(
              OpenServices(
                hosts: [profile], data: tabData, states: states, current: profile.id,
                disconnect: {},
                preview: { _, address in
                  address.port == 6006
                    ? ServicePreview(image: serviceImage, route: "private name") : nil
                }, missing: { owner, address in core.missingPlugin(for: address, host: owner) },
                done: {}, new: {}, open: { _, _ in }, close: { _, _ in }))
          ))
        variants.append(
          (
            "Browser",
            AnyView(
              ZStack(alignment: .bottom) {
                Image(decorative: serviceImage, scale: 1).resizable()
                ServiceBar(
                  host: profile.host, port: 6006, count: services.count, state: .connected,
                  back: {}, go: {}, reload: {}, tabs: {}
                ) { Text("Page menu") }.serviceFade()
              })
          ))
        for (name, doc, selector) in [("Notebook", notebook, "h1"), ("Table", table, "th"), ("JSON", json, "article")] {
          let page = try await snapshot(
            doc, files: demo, scheme: scheme, selector: selector, height: 654)
          variants.append((name, chrome(reader(doc, page: page), path: doc.title)))
        }
        var blockedPage: CGImage?
        for allowed in [false, true] {
          let page = try await htmlSnapshot(html, files: demo, scheme: scheme, internet: allowed)
          if !allowed { blockedPage = page }
          variants.append(
            (
              allowed ? "HTML-allowed" : "HTML-blocked",
              chrome(reader(html, page: page, internet: allowed), path: html.title)
            ))
        }
        let outline = study.source.components(separatedBy: .newlines).filter { $0.hasPrefix("#") }
        let article = try await snapshot(
          study, files: demo, scheme: scheme, selector: "h3:nth-of-type(4)", height: 960, width: 823
        )
        let splitShot = try await snapshot(
          study, files: demo, scheme: scheme, selector: "h2:nth-of-type(2)", height: 960, width: 614
        )
        let wideService = try await dashboardSnapshot(
          core, profile, demo, scheme, width: 750, height: 960)
        let padJSON = try await snapshot(json, files: demo, scheme: scheme, selector: "article", height: 960, width: 823)
        let phoneArticle = try await snapshot(
          study, files: demo, scheme: scheme, selector: "h3:nth-of-type(4)", height: 654)
        for pad in [false, true] {
          let prefix = pad ? "Pad" : ""
          let find = ReaderFind()
          find.presented = true
          let review = ReaderComments()
          let query = "retrieval"
          let quote = "Dropping layout exemplars costs nine points of preference."
          if try await demo.comments(for: study.path) == nil {
            let fixture = try CommentsFile(data: Data(#"""
              {"format":"relaybar-comments","version":1,"comments":[
                {"id":"comparison","status":"open","created":"2026-11-20T09:00:00Z",
                 "body":"Check the comparison against the previous run.","quote":{"exact":"\#(quote)"},
                 "replies":[{"author":"Reviewer","body":"The baseline matches Table 2."}]},
                {"id":"revision","status":"open","created":"2026-11-20T09:15:00Z",
                 "body":"Does this include the longer briefs?","quote":{"exact":"Across all briefs in the first run"}},
                {"id":"baseline","status":"resolved","body":"Baseline verified.","quote":{"exact":"Setup"}}
              ]}
              """#.utf8))
            for item in fixture.comments {
              _ = try await demo.apply(.add(item), for: study.path, facts: .init(name: study.title), lines: [:])
            }
          }
          let shot = try await snapshot(study, files: demo, scheme: scheme, selector: "h1",
                                        height: pad ? 850 : 600, width: pad ? 960 : 390, comments: review) { web in
            review.connect(demo)
            await review.pageReady(web, document: study, literal: false)
            find.attach(web, literal: false)
            find.query = query
            let deadline = ContinuousClock.now + .seconds(4)
            while (find.count ?? 0) == 0 {
              guard .now < deadline else { throw CompositionError("Gallery find fixture has no matches.") }
              try await Task.sleep(for: .milliseconds(15))
            }
          }
          let document = reader(study, page: shot, headings: outline, review: review, find: find)
          let base = chrome(document.environment(\.padReader, pad), path: study.title)
          variants.append((prefix + "ReaderFind", base))
          guard let bodyResult = hits.first(where: { $0.id == study.path && !$0.words.isEmpty }) else {
            throw CompositionError("Missing gallery text result.")
          }
          let marks = ReaderFind()
          let marked = try await snapshot(study, files: demo, scheme: scheme, selector: "h1",
                                          height: pad ? 850 : 600, width: pad ? 960 : 390, comments: review) { web in
            review.connect(demo)
            await review.pageReady(web, document: study, literal: false)
            marks.attach(web, literal: false)
            guard await marks.mark(words: bodyResult.words, line: bodyResult.line, document: study, in: web, literal: false) else {
              throw CompositionError("Missing gallery text highlight.")
            }
          }
          let markedPage = reader(study, page: marked, headings: outline, review: review, find: marks)
          let markedReader = chrome(markedPage.environment(\.padReader, pad), path: study.title)
          variants.append((prefix + "SearchPassage", markedReader))
          func overlay(_ view: some View, editor: Bool = false, over background: AnyView? = nil) -> AnyView {
            AnyView((background ?? markedReader).overlay(alignment: pad ? .topTrailing : .bottom) {
              view.frame(width: pad ? 420 : 390, height: editor ? (pad ? 300 : 370) : (pad ? 560 : 510))
                .background(HouseColor.card, in: RoundedRectangle(cornerRadius: 16))
                .clipShape(RoundedRectangle(cornerRadius: 16)).shadow(radius: 6).padding(pad ? 18 : 0)
            })
          }
          variants.append((prefix + "Comments", overlay(ReaderCommentList(comments: review))))
          let emptyDocument = reader(study, page: pad ? article : phoneArticle, headings: outline)
          let emptyReader = chrome(emptyDocument.environment(\.padReader, pad), path: study.title)
          variants.append((prefix + "CommentsEmpty", overlay(ReaderCommentList(comments: ReaderComments()), over: emptyReader)))
          if let existing = review.entries.first {
            variants.append((prefix + "CommentEditing", overlay(ReaderCommentEditor(
              quote: existing.quote.exact, bodyText: existing.body, comments: review, save: { _ in false }), editor: true)))
          }
          variants.append((prefix + "CommentEditor", overlay(ReaderCommentEditor(
            quote: quote, bodyText: "", comments: review, save: { _ in false }), editor: true)))
        }
        var phoneOutline = reader(study, page: phoneArticle, headings: outline)
        phoneOutline.galleryOutline = true
        variants.append(("Outline", chrome(phoneOutline, path: study.title)))
        let hidden = FolderScreen(
          workspace: workspace, path: DemoHost.folder + "/samples", homePath: demo.home(),
          files: workspace.files, reader: live, limit: 2 << 20, history: data.history, actions: nil,
          open: { _ in }, rows: try demo.list(DemoHost.folder + "/samples"))
        variants.append(("HiddenItems", chrome(hidden, path: "samples")))
        // Task 117: what Task 109 gave RelayBar's file window, on iPhone and iPad.
        let failedPath = DemoHost.folder + "/notes"
        let failedReason = "No such file or folder."
        let refused = "Wiki Link Not Opened: “Layout exemplars”"
        let fetchedBytes = Int64(video.file.stamp.size ?? 0) * 2 / 5
        let missingPath = "~/runs/poster-study/notes/missing.md"
        for pad in [false, true] {
          let prefix = pad ? "Pad" : ""
          let failedFolder = FolderScreen(
            workspace: workspace, path: failedPath, homePath: demo.home(), files: workspace.files,
            reader: live, limit: 2 << 20, history: data.history, actions: nil, open: { _ in }, rows: [],
            failure: failedReason)
          let notice = reader(study, page: pad ? article : phoneArticle, headings: outline, notice: refused)
          let fetching = reader(video, fetched: fetchedBytes)
          let goFailed = GoPage(
            workspace: workspace, fromHome: !pad, hosts: galleryHosts, states: states,
            galleryMessage: failedReason, query: missingPath)
          let pages: [(String, AnyView, String)] = [
            ("FolderFailed", AnyView(failedFolder), displayPath(failedPath, home: demo.home())),
            ("LinkNotice", AnyView(notice.environment(\.padReader, pad)), study.title),
            ("VideoDownload", AnyView(fetching.environment(\.padReader, pad)), video.title),
            ("GoFailed", pad ? AnyView(PadStart(workspace: workspace, query: missingPath, galleryMessage: failedReason)) : AnyView(goFailed), ""),
            // A text file on both, and an HTML page on iPad: each viewer in each layout (Task 116).
            ("Text", AnyView(reader(text).environment(\.padReader, pad)), text.title),
          ] + (pad ? [("HTML", AnyView(reader(html, page: blockedPage, internet: false).environment(\.padReader, pad)), html.title)] : [])
          for (name, page, location) in pages {
            if pad {
              let route: Route? = name == "FolderFailed" ? .folder(failedPath) : name == "GoFailed" ? nil
                : .document(name == "VideoDownload" ? video.path : name == "Text" ? text.path : name == "HTML" ? html.path : study.path)
              variants.append((prefix + name, AnyView(
                PadWorkspace(
                  workspace: workspace, selection: .constant(PadSelection(primary: route)),
                  pick: { _, _ in }, service: { _, _ in }
                ) { page } secondary: { EmptyView() })))
            } else {
              variants.append((name, name == "GoFailed" ? page : chrome(page, path: location)))
            }
          }
        }
        for name in [
          "PadStart", "PadFind", "PadRecent", "PadLetters", "PadFolder", "PadFolderList", "PadReader", "PadOutline",
          "PadSplit", "PadImages", "PadImage", "PadJSON",
        ] {
          let split = name == "PadSplit"
          let folderPage = ["PadFolder", "PadFolderList", "PadImages"].contains(name)
          let folderPath = name == "PadImages" ? DemoHost.folder + "/samples" : notes
          let route: Route? =
            ["PadStart", "PadFind", "PadRecent", "PadLetters"].contains(name)
            ? nil
            : folderPage
              ? .folder(folderPath)
              : .document(name == "PadImage" ? picture.path : name == "PadJSON" ? json.path : study.path)
          let selection = PadSelection(
            primary: route, beside: split ? Route(kind: "service", path: ":6006") : nil)
          let folderPageView = FolderScreen(
            workspace: workspace, path: folderPath, homePath: demo.home(),
            files: workspace.files, reader: live, limit: 2 << 20, history: data.history,
            actions: nil,
            open: { _ in }, rows: try demo.list(folderPath), listOnPad: name == "PadFolderList")
          var document = reader(study, page: split ? splitShot : article, headings: outline)
          document.galleryOutline = name == "PadOutline"
          let primary: AnyView
          if folderPage {
            primary = AnyView(folderPageView)
          } else if route == nil {
            primary = AnyView(
              PadStart(
                workspace: workspace, galleryPictures: [ServiceAddress(port: 6006): serviceImage],
                query: name == "PadFind" ? "compar" : name == "PadLetters" ? "rpmd" : "",
                hits: name == "PadRecent" ? recents : name == "PadLetters" ? ordered : name == "PadFind" ? hits : []))
          } else if name == "PadImage" {
            primary = AnyView(reader(picture))
          } else if name == "PadJSON" {
            primary = AnyView(reader(json, page: padJSON))
          } else {
            primary = AnyView(document)
          }
          variants.append(
            (
              name,
              AnyView(
                PadWorkspace(
                  workspace: workspace, selection: .constant(selection),
                  pick: { _, _ in }, service: { _, _ in }
                ) {
                  primary
                } secondary: {
                  VStack(spacing: 0) {
                    PadServiceHeader(
                      title: "Run monitor", host: profile.host, port: 6006, back: {}, forward: {},
                      reload: {}, close: {}, route: "Direct")
                    Image(decorative: wideService, scale: 1).resizable()
                  }
                }.frame(maxWidth: name == "PadOutline" ? 1194 : .infinity))
            ))
        }
        // A PDF in each layout: its pages, find with a match marked, the outline, a locked one and one over the
        // limit (Task 118). The PDFs are made here; the Mac draws the pages as pictures.
        for pad in [false, true] {
          let prefix = pad ? "Pad" : ""
          func read(_ name: String, _ data: Data) -> ReadDocument {
            ReadDocument(path: DemoHost.folder + "/" + name, bytes: data, kinds: core.kinds)
          }
          let report = read("harbour-report.pdf", PDFFixtures.make())
          let locked = read("harbour-locked.pdf", PDFFixtures.make(password: "fixture"))
          let large = read("harbour-chart.pdf", Data())
          for (name, doc) in [("PDF", report), ("PDFFind", report), ("PDFOutline", report), ("PDFLocked", locked),
                              ("PDFTooLarge", large)] {
            let stage = ViewerStage()
            let find = ReaderFind()
            if name != "PDFTooLarge" { await stage.session(for: doc).prepare(find: find) }
            if name == "PDFFind" {
              find.presented = true
              find.query = "harbour"
              let deadline = ContinuousClock.now + .seconds(4)
              while (find.count ?? 0) == 0 {
                guard .now < deadline else { throw CompositionError("Gallery PDF has no matches.") }
                try await Task.sleep(for: .milliseconds(15))
              }
              find.step(1)
            }
            var screen = ReaderScreen(
              path: doc.path, profile: profile, core: core, profiles: prefs, reader: workspace.readerPort,
              scriptPort: core.runtime.port(HTMLScripts.self, realm: profile.realm), files: workspace.files,
              galleryError: name == "PDFTooLarge" ? "File exceeds the reading limit." : nil,
              document: name == "PDFTooLarge" ? nil : doc, find: find, stage: stage)
            screen.galleryOutline = name == "PDFOutline"
            let page = AnyView(screen.environment(\.padReader, pad))
            if pad {
              variants.append((prefix + name, AnyView(
                PadWorkspace(
                  workspace: workspace, selection: .constant(PadSelection(primary: .document(doc.path))),
                  pick: { _, _ in }, service: { _, _ in }
                ) { page } secondary: { EmptyView() })))
            } else {
              variants.append((name, chrome(page, path: doc.title)))
            }
          }
        }
        for (name, selector) in [
          ("Document", "h1"), ("Document-table-code", "table"),
          ("Document-equation", ".math-display img.math"), ("Resume", "h1"),
        ] {
          let reconnecting = name == "Resume"
          let page = try await snapshot(
            report, files: demo, scheme: scheme, selector: selector,
            height: reconnecting ? 625 : 654)
          variants.append(
            (
              name,
              chrome(
                reader(report, page: page), path: (report.path as NSString).lastPathComponent,
                state: reconnecting ? .connecting : .connected)
            ))
        }
        for (name, view) in variants
        where ["FirstHost", "DuoFirstHost", "Home", "LongFolder", "GoCompletion", "Folder", "Browser", "Offer", "Tabs", "Go", "Plugins", "PadPlugins"]
          .contains(name)
        {
          for (suffix, size) in [
            ("smallest", DynamicTypeSize.xSmall), ("largest", .accessibility5),
          ] {
            variants.append((name + "-" + suffix, AnyView(view.dynamicTypeSize(size))))
          }
        }
        for (name, view) in variants where [
          "Comments", "PadComments", "CommentEditor", "PadCommentEditor", "ReaderFind", "PadReaderFind",
          "FileSearch", "PadFind", "FileSearchRecent", "PadRecent", "FileSearchLetters", "PadLetters", "FileSearchLimit",
          "Plugins", "PadPlugins",
        ].contains(name) {
          variants.append((name + "-xxxLarge", AnyView(view.dynamicTypeSize(.xxxLarge))))
        }
        for (name, view) in variants where only.isEmpty || only.contains(name) {
          let pad = name.hasPrefix("Pad")
          // An iPad in split view: half and two thirds of the 13-inch screen's landscape width.
          let cover = name.hasPrefix("DuoFirstHost")
          let wide = name == "WideFirstHost"
          let width = cover ? 382 : wide ? 916 : name == "PadPluginsSplitHalf" ? 678
            : name == "PadPluginsSplitTwoThirds" ? 900 : pad ? 1376 : 390
          let height = cover ? 678 : wide ? 669 : pad ? 1032 : 844
          let sheet = name == "Offer" || name == "FirstConnection"
          let content = view.padding(.bottom, pad || sheet || cover ? 0 : 30).background(
            name == "FirstConnection" ? HouseColor.panel : HouseColor.paper
          ).padding(.top, cover ? 0 : pad || wide ? 24 : 62).frame(width: CGFloat(width), height: CGFloat(height))
            .background(HouseColor.paper).foregroundStyle(HouseColor.ink).buttonStyle(.plain)
            .textFieldStyle(.plain)
            .tint(MobileAccent.link).environment(\.colorScheme, scheme).environment(
              \.renderingGallery, true
            ).environment(\.galleryRows, facts)
          let renderer = ImageRenderer(content: content)
          renderer.scale = 1
          let file = output.appending(path: name + (scheme == .dark ? "-dark.png" : "-light.png"))
          let pixels: CGImage?
          let folderScreen = name.contains("Folder") || name.hasPrefix("Delete") || name.hasSuffix("Failed")
            || name.hasSuffix("VideoDownload")
          if folderScreen || pad || name.contains("Comment") || name == "HiddenItems" || name.hasPrefix("PDF")
            || name.hasPrefix("Plugins") || ["PluginDetail", "Settings", "LogFollow"].contains(name)
          {
            pixels = try await hosted(
              content, size: NSSize(width: width, height: height), scheme: scheme)
          } else {
            pixels = renderer.cgImage
          }
          guard let cg = pixels, cg.width == width, cg.height == height,
            let dest = CGImageDestinationCreateWithURL(
              file as CFURL, UTType.png.identifier as CFString, 1, nil)
          else { throw CompositionError("Could not render " + name) }
          CGImageDestinationAddImage(dest, cg, nil)
          guard CGImageDestinationFinalize(dest) else { throw CocoaError(.fileWriteUnknown) }
        }
      }
    }
    @MainActor private static func hosted(_ content: some View, size: NSSize, scheme: ColorScheme)
      async throws -> CGImage?
    {
      let window = QuietWindow(size: size)
      window.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
      let host = NSHostingView(rootView: content)
      window.contentView = host
      defer { window.contentView = nil }
      host.frame = NSRect(origin: .zero, size: size)
      host.layoutSubtreeIfNeeded()
      try await Task.sleep(for: .milliseconds(300))
      host.layoutSubtreeIfNeeded()
      // AppKit can reserve a permanent gutter for a text view. UIKit overlays its indicator.
      func useOverlayScroller(in view: NSView) {
        if let scroll = view as? NSScrollView, scroll.documentView is NSTextView {
          scroll.scrollerStyle = .overlay
          scroll.autohidesScrollers = true
        }
        view.subviews.forEach { useOverlayScroller(in: $0) }
      }
      useOverlayScroller(in: host)
      host.layoutSubtreeIfNeeded()
      guard
        let bitmap = NSBitmapImageRep(
          bitmapDataPlanes: nil, pixelsWide: Int(size.width),
          pixelsHigh: Int(size.height), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
          isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
      else { return nil }
      bitmap.size = size
      host.cacheDisplay(in: host.bounds, to: bitmap)
      return bitmap.cgImage
    }
    @MainActor private static func dashboardSnapshot(
      _ core: MobileComposition, _ profile: Profile,
      _ demo: DemoHost, _ scheme: ColorScheme, width: CGFloat = 390, height: CGFloat = 700
    ) async throws -> CGImage {
      let lease = try await core.routes.open(profile: profile, port: 6006, opener: demo)
      do {
        let window = QuietWindow(size: NSSize(width: width, height: height))
        window.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
        let web = lease.makeView()
        window.contentView = web
        defer { window.contentView = nil }
        web.load(URLRequest(url: ServiceAddress(port: 6006).url(host: profile.privateName)!))
        let deadline = ContinuousClock.now + .seconds(15)
        while (try? await web.evaluateJavaScript("document.title") as? String) != "Run monitor" {
          guard ContinuousClock.now < deadline else {
            throw CompositionError("Dashboard did not load.")
          }
          try await Task.sleep(for: .milliseconds(30))
        }
        let image = try await web.takeSnapshot(configuration: nil)
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
          throw CompositionError("Could not capture the demo dashboard.")
        }
        await core.routes.close(lease)
        return cg
      } catch {
        await core.routes.close(lease)
        throw error
      }
    }
    @MainActor private static func htmlSnapshot(
      _ doc: ReadDocument, files: DemoHost, scheme: ColorScheme, internet: Bool
    ) async throws -> CGImage {
      let page = try await HTMLPreview(
        path: doc.path, html: doc.source, files: files, scripts: true, internet: internet)
      let window = QuietWindow(size: NSSize(width: 390, height: 612))
      window.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
      window.contentView = page.web
      defer { window.contentView = nil }
      try await page.load()
      let deadline = ContinuousClock.now + .seconds(20)
      while (try? await page.web.evaluateJavaScript(
        "document.title === 'Template preferences' && document.images.length === 1 && document.images[0].complete"
      ) as? Bool) != true {
        guard ContinuousClock.now < deadline else {
          throw CompositionError("HTML report did not load.")
        }
        try await Task.sleep(for: .milliseconds(30))
      }
      let loaded = try await page.web.evaluateJavaScript("document.images[0].naturalWidth > 0")
      print(
        "HTML gallery: internet " + String(internet) + ", reference image loaded "
          + String(describing: loaded))
      guard loaded as? Bool == internet else {
        throw CompositionError("Reference image did not follow the internet permission.")
      }
      let image = try await page.web.takeSnapshot(configuration: nil)
      guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
        throw CocoaError(.fileReadUnknown)
      }
      return cg
    }
    @MainActor private static func snapshot(
      _ doc: ReadDocument, files: DemoHost, scheme: ColorScheme, selector: String, height: CGFloat,
      width: CGFloat = 390, comments: ReaderComments? = nil, prepare: ((WKWebView) async throws -> Void)? = nil
    ) async throws -> CGImage {
      guard let html = doc.html else { throw CompositionError("Missing Markdown page.") }
      let handler = DocumentSchemeHandler(
        path: doc.path, html: "<!doctype html><meta charset=utf-8>" + html, files: files)
      let config = ReaderPage.configuration(comments: comments, scripts: false)
      config.setURLSchemeHandler(handler, forURLScheme: "relay-document")
      let size = NSSize(width: width, height: height)
      let window = QuietWindow(size: size)
      window.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
      let web = WKWebView(frame: NSRect(origin: .zero, size: size), configuration: config)
      window.contentView = web
      defer { window.contentView = nil }
      web.load(URLRequest(url: handler.scheme.mainURL))
      let deadline = ContinuousClock.now + .seconds(20)
      while true {
        let ready =
          try? await web.evaluateJavaScript(
            "document.readyState === 'complete' && !!document.querySelector('article')") as? Bool
        if ready == true { break }
        guard ContinuousClock.now < deadline else {
          throw CompositionError("Markdown page did not finish loading.")
        }
        try await Task.sleep(for: .milliseconds(20))
      }
      let located = try await web.callAsyncJavaScript(
        """
        await document.fonts.ready;
        const element = document.querySelector(selector);
        if (!element) return false;
        if (selector !== 'h1') element.scrollIntoView();
        return true;
        """, arguments: ["selector": selector], in: nil, contentWorld: .defaultClient)
      guard located as? Bool == true else {
        throw CompositionError("Missing Markdown element " + selector)
      }
      if let prepare {
        try await prepare(web)
        // The isolated-world reply precedes WebKit's paint transaction for CSS highlights.
        try await Task.sleep(for: .milliseconds(200))
      }
      let image = try await web.takeSnapshot(configuration: nil)
      guard let pixels = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
        throw CompositionError("Could not snapshot Markdown.")
      }
      return pixels
    }
  }
#endif
