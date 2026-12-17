import DocumentReview
import PreviewSupport
import Composition
import HouseStyle
import ImageIO
import MobileCore
import ReaderCore
import ServerViewers
import SwiftUI

struct Route: Hashable, Codable {
  private enum CodingKeys: String, CodingKey { case kind, path, plainTable }
  let kind: String
  let path: String
  var marks: ReaderMarks?
  var plainTable: Bool?
  var saved: Self {
    guard kind == "service" else { return self }
    guard var url = URLComponents(string: path), url.host != nil else {
      return .init(kind: "home", path: "")
    }
    url.user = nil
    url.password = nil
    url.query = nil
    url.fragment = nil
    return .init(kind: kind, path: url.string ?? "")
  }
  init(kind: String, path: String, plainTable: Bool? = nil) {
    self.kind = kind
    self.path = path
    self.plainTable = plainTable
  }
  init(from decoder: Decoder) throws {
    let fields = try decoder.container(keyedBy: CodingKeys.self)
    self = try Self(
      kind: fields.decode(String.self, forKey: .kind),
      path: fields.decode(String.self, forKey: .path),
      plainTable: fields.decodeIfPresent(Bool.self, forKey: .plainTable)
    ).saved
  }
  func encode(to encoder: Encoder) throws {
    var fields = encoder.container(keyedBy: CodingKeys.self)
    let route = saved
    try fields.encode(route.kind, forKey: .kind)
    try fields.encode(route.path, forKey: .path)
    try fields.encodeIfPresent(plainTable, forKey: .plainTable)
  }
  static func recent(_ visit: Visit) -> Self {
    .init(kind: visit.pageKind ?? "document", path: visit.path, plainTable: visit.plainTable)
  }
  static func result(_ hit: NameHit) -> Self {
    var route = hit.place.directory == true ? folder(hit.id) : document(hit.id)
    if !hit.words.isEmpty { route.marks = ReaderMarks(words: hit.words, line: hit.line) }
    return route
  }
  static func folder(_ path: String) -> Self { .init(kind: "folder", path: path) }
  static func document(_ path: String) -> Self { .init(kind: "document", path: path) }
}

@MainActor final class FolderMemory {
  var offsets: [String: CGFloat] = [:]
  var lists: [String: Bool] = [:]
  var changedOnly: [String: Bool] = [:]
}

struct HostWorkspace: View, WorkspaceViews {
  let core: MobileComposition
  @ObservedObject var thumbnailBudget: ServicePort<Int>
  /// What the plugins placed in the host's realm declare: the kinds of its files, whether it saves data.
  @ObservedObject var place: PlaceCatalog
  /// Whether the network is costly, which the thumbnail limit follows where the place saves data.
  @ObservedObject var transfers: TransferPolicy
  let profile: Profile
  @ObservedObject var profiles: PreferenceStore<Preferences>
  let switchService: (Profile, Route) -> Void
  let resume: (Profile, String) -> Void
  let choose: (Profile) -> Void
  let add: (String) -> Void
  let settings: () -> Void
  let hosts: () -> Void
  @ObservedObject var files: ServicePort<any RemoteFiles>
  @ObservedObject var fileSearch: ServicePort<NameIndex>
  @ObservedObject var readerPort: ServicePort<Reader>
  @ObservedObject var states: HostStates
  @ObservedObject var pages: Contributions<PageKind>
  @ObservedObject var webRoutes: Contributions<WebRoute>
  @ObservedObject var sections: Contributions<HomeSection>
  @Environment(\.scenePhase) private var phase
  @StateObject private var servicePages = ServicePages()
  @Environment(\.prefersSideToolbar) var sideToolbar
  @Environment(\.dynamicTypeSize) private var typeSize
  @Environment(\.mobileRailOnLeft) private var railOnLeft
  @Environment(\.horizontalSizeClass) private var horizontal
  @Environment(\.verticalSizeClass) private var vertical
  @SceneStorage private var savedPad: Data?
  @State private var pad: PadSelection
  @State var activeViewer: ServerViewer?
  @State var screenDraft: ScreenDraft?
  @State var searchFocus = 0
  @State var searchingReader = false
  @State var siblingPaths: [String] = []
  @State var folderMemory = FolderMemory()
  @State var revealedFolder: String?
  @SceneStorage private var leftAt: Double
  @State fileprivate var matches: [Location] = []
  @State private var allRecent = false
  @State var showingHome = false
  @State var go = false
  @State fileprivate var message = ""
  /// The questions its places' menus, the folder's bar and a folder that failed ask before an action goes on: the
  /// workspace shows them and answers each, no once it goes away. They are its window's own: each window that shows a
  /// host gives its workspace its own, so a question is shown and answered only in the window that asked it.
  @ObservedObject var placeQuestions: ActionQuestions
  var homePath: String? { profiles.value.homeFolders?[profile.id] }
  var resolvers: [LocationResolver] {
    core.runtime.contributions(Locations.self, realm: profile.realm).entries
  }
  init(
    core: MobileComposition, profile: Profile, profiles: PreferenceStore<Preferences>,
    initialRoute: Route?, switchService: @escaping (Profile, Route) -> Void = { _, _ in },
    choose: @escaping (Profile) -> Void, resume: @escaping (Profile, String) -> Void,
    add: @escaping (String) -> Void, settings: @escaping () -> Void, hosts: @escaping () -> Void,
    questions: ActionQuestions
  ) {
    _leftAt = SceneStorage(wrappedValue: 0, "workspace.left." + profile.id.uuidString)
    _savedPad = SceneStorage("workspace." + profile.id.uuidString)
    self.switchService = switchService
    thumbnailBudget = core.runtime.port(ThumbnailLimit.self, realm: profile.realm)
    place = core.catalog(for: profile)
    transfers = core.transferPolicy
    placeQuestions = questions
    self.core = core
    self.profile = profile
    self.profiles = profiles
    self.choose = choose
    self.resume = resume
    self.add = add
    self.settings = settings
    self.hosts = hosts
    var selection = PadSelection()
    if let initialRoute { selection.select(initialRoute, beside: false) }
    _pad = State(initialValue: selection)
    states = core.states
    files = core.runtime.port(Files.self, realm: profile.realm)
    fileSearch = core.runtime.port(FileSearch.self, realm: profile.realm)
    readerPort = core.runtime.port(Readers.self, realm: profile.realm)
    pages = core.runtime.contributions(Pages.self, realm: profile.realm)
    webRoutes = core.runtime.contributions(WebRoutes.self, realm: profile.realm)
    sections = core.runtime.contributions(Sections.self, realm: profile.realm)
  }
  // A regular-width phone in landscape may still be short. The inner display and
  // resizable windows can use the full workspace whenever both dimensions permit.
  var usesPadLayout: Bool { horizontal == .regular && vertical == .regular }
  var state: HostState { states.values[profile.id] ?? .connecting }
  var visits: [Visit] { profiles.value.history.filter { $0.profile == profile.id && !ReaderReservedNames.isReserved(path: $0.path) } }
  /// The host's saved pinned places, where a plugin placed for the host lists them: read from the saved places, as
  /// build 44 read them, so the list is right on the first paint and does not wait for a node to load.
  var pinned: [Place] { canPin ? profiles.value.places(for: profile.id) : [] }
  var canPin: Bool { place.canPin }
  /// The kinds of this host's files, as its realm's plugins declare them from the moment the tree places them.
  var kinds: PlaceKinds { place.kinds }
  /// A plugin placed for this host saves data.
  var savesData: Bool { place.savesData }
  func update(_ change: (inout Preferences) -> Void) {
    do { try profiles.update(change) } catch { message = error.localizedDescription }
  }
  /// The file actions for `place` at `placement` that show now, such as Pin, as icon buttons.
  func placeButtons(_ place: Place, at placement: FileActionPlacement) -> some View {
    PlaceActionButtons(workspace: self, place: place, placement: placement)
  }
  /// What a place's actions are for: its folder, or its file.
  func scope(_ place: Place) -> FileActionContext.Scope {
    place.directory == false
      ? .row(MobileActionHost.file(place.path, kinds: core.kinds, host: profile.id)) : .folder(place.path)
  }
  /// The actions a place offers at `placement` now, in order.
  func placeActions(_ registry: FileActionRegistry, _ place: Place, at placement: FileActionPlacement) -> [PlacedAction] {
    let host = MobileActionHost(questions: placeQuestions, failure: { message = $0 })
    return MobileActionHost.shown(registry, at: placement, scope(place), host: host)
  }
  func choosePlace(_ place: Place?) {
    update { $0.select(place, host: profile.id) }
    go = false
    guard let path = place?.path ?? homePath else { return }
    if place?.directory == nil, place != nil {
      navigate(.path(path))
      return
    }
    push(place?.directory == false ? fresh(.document(path)) : .folder(path))
  }
  func locationCaption(_ route: Route?) -> String {
    guard let route else { return "Open a path, port or host" }
    if route.kind == "service" { return "Website" }
    if route.kind == "tabs" { return "Open websites" }
    return route.kind == "folder" ? displayPath(route.path, home: homePath)
      : (route.path as NSString).lastPathComponent
  }

  func presentHome() {
    withAnimation(Motion.movement(Motion.space)) { showingHome = true }
  }
  func dismissHome() {
    withAnimation(Motion.movement(Motion.space)) { showingHome = false }
  }
  func searchLabel(_ route: Route?) -> String {
    "Search, \(profile.host), \(locationCaption(route)), \(state.label)"
  }
  func openLocationFromBar() {
    if case .failed = state { hosts() } else { showLocation() }
  }

  func showLocation() {
    if showingHome { dismissHome() }
    if usesPadLayout {
      searchingReader = sideToolbar || (pad.primary != nil && pad.primary?.kind != "folder")
      searchFocus += 1
    } else {
      go = true
    }
  }
  func websiteTitle(_ address: ServiceAddress) -> String {
    address.destination ?? profiles.value.serviceTitles?[profile.id]?[address.port] ?? "Website"
  }
  var pictureRevision: Int { servicePages.revision }
  func websitePicture(_ address: ServiceAddress) async -> CGImage? {
    guard let key = core.websiteKey(address, host: profile),
      let bytes = try? await core.cache.websitePicture(key),
      let source = CGImageSourceCreateWithData(bytes as CFData, nil)
    else { return nil }
    return CGImageSourceCreateImageAtIndex(source, 0, nil)
  }
  /// The pages that say when they are drawn: the reader's documents and images.
  static func reportsReady(_ route: Route) -> Bool { ["document", "image"].contains(route.kind) }
  /// A document whose viewer draws only once it has rendered, as a PDF's, is held faintly rather than not at all.
  static func drawsWhileHeld(_ route: Route, kinds: KindCatalog) -> Bool {
    route.kind == "document"
      && BuiltInKinds.viewer(for: kinds.facts(forName: route.path).id, in: kinds).heldDrawing == .faint
  }
  func homeActions(for route: Route) -> HomeActions? {
    guard ["document", "folder"].contains(route.kind), !usesPadLayout || pad.beside == nil else { return nil }
    return HomeActions(open: presentHome, back: back, search: openLocationFromBar,
                       searchLabel: searchLabel(route), showing: showingHome)
  }

  func page(_ route: Route) -> some View {
    let covered = showingHome && pad.treeSelection == route
    return Group {
      if route.plainTable != true,
        let missing = core.missingPlugin(page: route.kind, path: route.path, host: profile)
      {
        ContentUnavailableView(
          "Turn on " + missing.title, systemImage: missing.symbol,
          description: Text((route.path as NSString).lastPathComponent))
      } else {
        pages[route.kind]?.render(self, route.path).environment(\.readerMarks, route.marks)
      }
    }
    #if os(iOS)
    .containerBackground(HouseColor.paper, for: .navigation)
    #endif
    .environment(\.homeActions, homeActions(for: route))
    .allowsHitTesting(!covered).accessibilityHidden(covered)
    .overlay {
      if covered {
        HomeCover(workspace: self)
          .transition(Motion.reducesMotion ? .opacity : .move(edge: .bottom))
      }
    }
  }
  private func heldPage(_ route: Route) -> some View {
    // A file replacing a file keeps the one before on show until the next is drawn (Task 119).
    HeldSwap(id: route, waits: { Self.reportsReady($0) }, drawsWhileHeld: { Self.drawsWhileHeld($0, kinds: core.kinds) }) {
      page($0)
    }
  }
  nonisolated static func serviceAddress(for path: String, profile: Profile) -> ServiceAddress? {
    ServiceAddress.parse(path, profile: profile, kind: "address") ?? ServiceAddress.external(path, profile: profile)
  }
  private var expanded: some View {
    PadWorkspace(
      workspace: self, selection: $pad,
      pick: { route, beside in pad.select(fresh(route), beside: beside) },
      service: { address, beside in
        if let url = address.url(host: profile.host) {
          do {
            try profiles.update { $0.open(address, host: profile.id) }
            pad.select(.init(kind: "service", path: url.absoluteString), beside: beside)
          } catch { message = error.localizedDescription }
        }
      }
    ) {
      if let primary = pad.primary {
        heldPage(primary)
      } else {
        if sideToolbar { home() } else { PadStart(workspace: self) }
      }
    } secondary: {
      if let route = pad.beside {
        heldPage(route)
      }
    }
    .overlay {
      if searchingReader {
        PageScroll {
          GoPage(
            workspace: self, fromHome: false, hosts: profiles.value.hosts,
            states: states.values,
            canvas: AnyView(EmptyView())
          ).padding(sideToolbar ? 18 : 36)
        }.mobileWorkPane().background(HouseColor.paper)
        .transition(Motion.floating())
      }
    }
    .overlay(alignment: .bottomLeading) {
      if !message.isEmpty { Text(message).secondaryText().padding(8).card() }
    }
  }

  var body: some View {
    Group {
      if usesPadLayout {
        #if os(iOS)
          NavigationStack {
            expanded
          }
        #else
          expanded
        #endif
      } else {
        NavigationStack(path: $pad.compactPath) {
          page(.init(kind: "home", path: ""))
            .modifier(WorkspaceToolbar(workspace: self, route: nil))
            .navigationDestination(for: Route.self) { route in
              page(route).modifier(WorkspaceToolbar(workspace: self, route: route))
            }
        }.safeAreaInset(edge: .bottom, spacing: 0) {
          VStack(spacing: 0) {
            if !message.isEmpty { Text(message).secondaryText().padding(6).card() }
            if !sideToolbar, let route = pad.treeSelection, !["service", "tabs"].contains(route.kind),
              homeActions(for: route) == nil || core.missingPlugin(page: route.kind, path: route.path, host: profile) != nil {
              LocationBar(
                host: profile.host,
                location: locationCaption(route),
                state: state, back: { back() }
              ) { openLocationFromBar() }
            }
          }
        }
      }
    }
    .disabled(go).accessibilityHidden(go)
    .overlay {
      if go {
        // Go to fades in rising a little, and fades out (Task 119).
        GoPage(
          workspace: self, fromHome: pad.treeSelection == nil,
          hosts: profiles.value.hosts, states: states.values)
        .mobileWorkPane().background(HouseColor.paper)
        .transition(Motion.floating())
      }
    }
    #if os(iOS)
      .environment(\.hostHouseForm, place.form)
    #endif
    .modifier(viewerPresentation)
    // Keep restoration outside the adaptive branches. Folding and resizing don't
    // leave this workspace and must never replay an older selection over a live one.
    .onAppear {
      if pad.primary == nil, PadSelection.restores(leftAt), let savedPad,
        let saved = try? JSONDecoder().decode(PadSelection.self, from: savedPad)
      { pad = saved }
      leftAt = 0
    }
    .onChange(of: pad.treeSelection) {
      showingHome = false
      searchingReader = false
    }
    .onChange(of: usesPadLayout) {
      if usesPadLayout && pad.beside != nil { showingHome = false }
      if !usesPadLayout && searchingReader { go = true }
      searchingReader = false
      searchFocus = 0
      if usesPadLayout { savedPad = try? JSONEncoder().encode(pad) }
    }
    .onChange(of: pad) {
      if usesPadLayout || savedPad != nil { savedPad = try? JSONEncoder().encode(pad) }
    }
    .onDisappear {
      leftAt = Date().timeIntervalSince1970
      servicePages.suspend()
    }
    .modifier(ActionQuestionDialog(questions: placeQuestions))
    .background {
      Button(action: showLocation) { Color.clear.frame(width: 1, height: 1) }
        .keyboardShortcut("o").accessibilityLabel("File Search")
        .allowsHitTesting(false).accessibilityHidden(true)
    }
    .onChange(of: phase) {
      if phase != .active { servicePages.suspend() }
      if phase == .background { leftAt = Date().timeIntervalSince1970 }
      if phase == .active && leftAt != 0 {
        if savedPad != nil && !PadSelection.restores(leftAt) { pad = PadSelection() }
        leftAt = 0
      }
    }
    .task(id: files.generation) {
      guard let files = files.value else { return }
      do {
        let home = try await files.home()
        try Task.checkCancellation()
        if home != homePath {
          try profiles.update { value in
            var folders = value.homeFolders ?? [:]
            folders[profile.id] = home
            value.homeFolders = folders
          }
        }
        for place in profiles.value.pinnedPlaces?[profile.id] ?? [] where place.directory == nil {
          try Task.checkCancellation()
          if let stamp = try? await files.stat(place.path) {
            try Task.checkCancellation()
            update { value in
              if let index = value.pinnedPlaces?[profile.id]?.firstIndex(where: {
                $0.path == place.path
              }) {
                value.pinnedPlaces?[profile.id]?[index].directory = stamp.directory
              }
            }
          }
        }
      } catch { if !Task.isCancelled { message = error.localizedDescription } }
    }
  }
  func fresh(_ route: Route) -> Route {
    var selection = route
    if route.kind == "document",
      ["csv", "tsv"].contains((route.path as NSString).pathExtension.lowercased()),
      !kinds.kindIsOn(Format.table.kind)
    {
      selection.plainTable = true
    }
    return selection
  }
  func push(_ route: Route) {
    if showingHome {
      dismissHome()
      // Continue reading the current file without pushing a second copy or losing the scroll position.
      if let current = pad.treeSelection, current.kind == route.kind, current.path == route.path,
        route.marks == nil { return }
    }
    searchingReader = false
    searchFocus = 0
    if usesPadLayout {
      pad.select(route, beside: false)
    } else {
      pad.compactPath.append(route)
    }
  }
  func sideBack(from route: Route) {
    if showingHome { dismissHome(); return }
    if route.kind == "service", let address = Self.serviceAddress(for: route.path, profile: profile),
      servicePages.goBack(address) { return }
    if usesPadLayout, pad.selectedBeside == true, pad.beside != nil {
      pad.closeBeside()
    } else {
      back()
    }
  }

  func back() {
    if usesPadLayout {
      if pad.previous.isEmpty { pad.primary = nil } else { pad.back() }
    } else {
      pad.compactBack()
    }
  }
  func home() -> AnyView {
    AnyView(
      GeometryReader { viewport in
        // A side status strip leaves the Duo cover short, with no top inset.
        let pane = MobilePanes(size: viewport.size, division: viewport.activeDivision, preferLeft: railOnLeft).controls
        let short = pane.height < 720
        let columns = sideToolbar && pane.width >= 760 && typeSize < .xxLarge
          && viewport.activeDivision == nil && !recentVisits.isEmpty
        let margin: CGFloat = columns ? 24 : 18
        let ordered = sections.entries.sorted { $0.order < $1.order }
        PageScroll {
          VStack(alignment: .leading, spacing: sideToolbar ? 14 : 18) {
            HomeHeader(workspace: self, short: short)
            if columns {
              ForEach(ordered.filter { $0.column == .full }) { $0.render(self) }
              HStack(alignment: .top, spacing: 20) {
                VStack(alignment: .leading, spacing: 12) {
                  ForEach(ordered.filter { $0.column == .destinations }) { $0.render(self) }
                }.frame(width: (pane.width - 2 * margin - 20) * 0.37)
                VStack(alignment: .leading, spacing: 12) {
                  ForEach(ordered.filter { $0.column == .files }) { $0.render(self) }
                }.frame(maxWidth: .infinity)
              }.environment(\.homeColumns, true)
            } else {
              ForEach(ordered) { $0.render(self) }
            }
          }
          .frame(maxWidth: sideToolbar ? .infinity : 650)
          .padding(.horizontal, margin)
          .padding(.top, showingHome ? 0 : (sideToolbar ? 14 : short ? 22 : 10)).padding(.bottom, 24)
        }.inMobilePane(pane)
      }.background(HouseColor.paper))
  }
  func continueReading() -> AnyView {
    AnyView(
      Group {
        if let visit = profiles.value.history.first,
          let owner = profiles.value.hosts.first(where: { $0.id == visit.profile }),
          owner.id != profile.id || !pinned.contains(where: { $0.path == visit.path })
        {
          ReadingCard(
            visit: visit, home: profiles.value.homeFolders?[owner.id],
            kind: FileKind(visit.path, kinds: core.catalog(for: owner).kinds),
            host: owner.id == profile.id ? nil : owner.host,
            plugin: core.missingPlugin(page: visit.pageKind ?? "document", path: visit.path, host: owner)?.title
          ) {
            if owner.id == profile.id {
              push(.recent(visit))
            } else {
              resume(owner, visit.path)
            }
          }
        }
      })
  }
  func places() -> AnyView {
    AnyView(
      HomeGroup(.places(hasPins: !pinned.isEmpty)) {
        PlaceRows(workspace: self)
      })
  }
  private var recentVisits: [Visit] {
    let places = pinned
    let current = profiles.value.history.first
    return visits.filter { visit in
      (visit.path != current?.path || visit.profile != current?.profile)
        && !places.contains { $0.path == visit.path }
    }
  }
  func recent() -> AnyView {
    let recent = recentVisits
    return AnyView(
      Group {
        if !recent.isEmpty {
          HomeGroup(.recent(showAll: recent.count > 5 ? $allRecent : nil)) {
            let shown = recent.prefix(allRecent ? recent.count : 5)
            ForEach(shown, id: \.path) { visit in
              historyLine(visit, onHome: true, rule: visit.path != shown.last?.path)
            }
          }
        }
      })
  }
  fileprivate func historyLine(_ visit: Visit, onHome: Bool = false, rule: Bool = true) -> some View {
    HistoryLine(
      visit: visit, files: files.value, reader: readerPort.value, limit: thumbnailLimit, kinds: kinds,
      order: profiles.value.folderOrder?[profile.id] ?? .modified,
      missing: core.missingPlugin(page: visit.pageKind ?? "document", path: visit.path, host: profile)?.title,
      home: homePath, onHome: onHome, rule: rule
    ) {
      go = false
      push(.recent(visit))
    }
  }
  /// The node's budget once it runs; before, the same answer from what the place declares, so a list's first paint on
  /// a costly network starts no thumbnail fetch where the place saves data.
  var thumbnailLimit: Int {
    thumbnailBudget.value ?? TransferPolicy.thumbnailLimit(savesData: savesData, costly: transfers.costly)
  }
  var pins: [ServiceAddress] {
    guard core.runtime.service(PinnedServices.self, realm: profile.realm) == true else { return [] }
    return profiles.value.pinnedServices?[profile.id] ?? []
  }
  var serviceList: [ServiceAddress] {
    pins + (profiles.value.serviceTabs?[profile.id] ?? []).filter { !pins.contains($0) }
  }
  func services() -> AnyView {
    AnyView(
      HomeGroup(.websites) {
        ForEach(serviceList, id: \.self) { address in
          FileLine(
            icon: pins.contains(address) ? "pin" : "network",
            title: websiteTitle(address), subtitle: "Port \(address.port)",
            rule: address != serviceList.last, onHome: true
          ) { openService(address) }
        }
        if serviceList.isEmpty {
          Button(action: showLocation) {
            if sideToolbar {
              HStack(spacing: 12) {
                Glyph("plus.circle").font(.title2).frame(width: 40)
                Text("Open a website").mobileFont(16, .medium)
              }.foregroundStyle(MobileAccent.link)
                .frame(maxWidth: .infinity, minHeight: 54, alignment: .leading).contentShape(Rectangle())
            } else {
              Label("Open a website", systemImage: "plus.circle").mobileFont(16, .medium)
                .foregroundStyle(MobileAccent.link).frame(minHeight: 44)
            }
          }
        }
      })
  }
  func openServices() -> AnyView {
    AnyView(
      OpenServices(
        hosts: profiles.value.hosts, data: profiles.value, states: states.values,
        current: profile.id, disconnect: hosts,
        preview: { owner, address in owner.id == profile.id ? servicePages.preview(address) : nil },
        missing: { [core] owner, address in core.missingPlugin(for: address, host: owner) },
        done: back, new: { go = true },
        open: { host, address in
          if host.id == profile.id {
            openService(address)
          } else if let url = address.url(host: host.host) {
            switchService(host, .init(kind: "service", path: url.absoluteString))
          }
        },
        close: { host, address in
          do {
            try profiles.update { $0.serviceTabs?[host.id]?.removeAll { $0 == address } }
            if host.id == profile.id {
              servicePages.close(address)
              func matches(_ route: Route?) -> Bool {
                guard let route, route.kind == "service" else { return false }
                return Self.serviceAddress(for: route.path, profile: host)?.saved == address
              }
              if matches(pad.beside) { pad.beside = nil }
              if matches(pad.primary) { pad.primary = nil }
              pad.previous.removeAll { matches($0) }
              pad.forward.removeAll { matches($0) }
            }
          } catch { message = error.localizedDescription }
        }))
  }
  func browser(_ url: String) -> AnyView {
    guard let address = Self.serviceAddress(for: url, profile: profile), !webRoutes.entries.isEmpty else {
      return AnyView(Text("Waiting for website routes…"))
    }
    if let missing = core.missingPlugin(for: address, host: profile) {
      return AnyView(Text("Turn on " + missing.title))
    }
    return AnyView(
      Entries(registry: webRoutes) { entries in
        ServicePage(
          core: core, profile: profile, address: address, routes: entries, visible: !go,
          browser: servicePages.page(address), prefs: profiles,
          upstream: core.runtime.port(WebUpstream.self, realm: profile.realm),
          redirect: openService,
          back: back, tabs: { push(.init(kind: "tabs", path: "")) }, go: { go = true })
      })
  }
  func openService(_ address: ServiceAddress) {
    guard let url = address.url(host: profile.host) else { return }
    do {
      try profiles.update { value in
        value.open(address, host: profile.id)
      }
      go = false
      push(.init(kind: "service", path: url.absoluteString))
    } catch { message = error.localizedDescription }
  }
  func folder(_ path: String) -> AnyView {
    AnyView(
      FolderScreen(
        workspace: self, path: path, homePath: homePath, files: files, reader: readerPort.value,
        limit: thumbnailLimit, history: visits,
        actions: core.runtime.contributions(ReaderKeys.FileActions.self, realm: profile.realm)
      ) { push(fresh($0)) })
  }
  func log(_ path: String) -> AnyView {
    AnyView(
      LogPage(path: path, files: files) { stamp in
        try profiles.update { prefs in
          prefs.record(.following(path, profile: profile.id, stamp: stamp))
        }
      })
  }
  func reader(_ path: String) -> AnyView {
    AnyView(
      ReaderScreen(
        path: path, profile: profile, core: core, profiles: profiles, reader: readerPort,
        scriptPort: core.runtime.port(HTMLScripts.self, realm: profile.realm),
        files: files, openFolder: { push(.folder($0)) },
        openDocument: { push(fresh(.document($0))) }, orderedPaths: siblingPaths
      ).id(path))
  }
  var relativeFolder: String? {
    guard let route = usesPadLayout ? pad.primary : pad.treeSelection,
      ["folder", "document", "image", "log"].contains(route.kind)
    else { return homePath }
    return route.kind == "folder" ? route.path : (route.path as NSString).deletingLastPathComponent
  }
  func openLocation(_ input: String) {
    let query = input.trimmingCharacters(in: .whitespacesAndNewlines)
    let entries = core.runtime.contributions(Locations.self, realm: profile.realm).entries
    let candidates = LocationResolver.candidates(
      query, resolvers: entries, hosts: profiles.value.hosts)
    guard candidates.count == 1, let only = candidates.first else {
      matches = candidates
      message =
        candidates.isEmpty
        ? (query.hasPrefix("http://")
          ? "Use HTTPS for a full destination name." : "Enter a path, port or host.") : ""
      go = true
      return
    }
    navigate(only)
  }
  /// Opens a file over the folder it is in, so the folder is what Back returns to (Task 117).
  func open(_ opening: PathOpening) {
    searchingReader = false
    searchFocus = 0
    switch opening {
    case .folder(let path): push(.folder(path))
    case .file(_, let path):
      if usesPadLayout {
        pad.open(opening, file: fresh(.document(path)))
      } else {
        pad.compactPath = Self.stack(pad.compactPath, opening: opening, file: fresh(.document(path)))
      }
    }
  }
  /// The phone's pages after Go to opens a path: its folder, unless that is already on show, then the file.
  static func stack(_ stack: [Route], opening: PathOpening, file: Route) -> [Route] {
    switch opening {
    case .folder(let path): return stack + [.folder(path)]
    case .file(let folder, _): return stack + (stack.last == .folder(folder) ? [] : [.folder(folder)]) + [file]
    }
  }
  func navigate(_ target: Location) {
    // A path keeps Go to open with what was typed until it opens, and shows why it did not (Task 117).
    if case .path = target {} else { go = false }
    matches = []
    Task {
      do {
        switch target {
        case .profile(let owner): choose(owner)
        case .otherService(let owner, let address):
          if let url = address.url(host: owner.host) {
            try profiles.update { value in
              value.open(address, host: owner.id)
            }
            switchService(owner, .init(kind: "service", path: url.absoluteString))
          }
        case .service(let address): openService(address)
        case .host(let name):
          if let existing = profiles.value.hosts.first(where: {
            $0.host == name || $0.account + "@" + $0.host == name
          }) {
            choose(existing)
          } else {
            add(name)
          }
        case .path(let value):
          guard let remote = files.value else {
            throw CompositionError("Wait for the connection, then retry.")
          }
          let path: String
          if value == "~" || value.hasPrefix("~/") {
            path = (try await remote.home() as NSString).appendingPathComponent(
              String(value.dropFirst(2)))
          } else if value.hasPrefix("/") {
            path = value
          } else {
            guard let parent = relativeFolder else {
              throw CompositionError("Waiting for the home folder.")
            }
            path = (parent as NSString).appendingPathComponent(value)
          }
          let opening = try await PathOpening.open(path, files: remote)
          go = false
          open(opening)
        }
        message = ""
      } catch { message = error.localizedDescription }
    }
  }
}

struct Entries<Entry, Content: View>: View {
  @ObservedObject var registry: Contributions<Entry>
  @ViewBuilder let content: ([Entry]) -> Content
  var body: some View { content(registry.entries) }
}

struct GoPage: View {
  @Environment(\.renderingGallery) var snapshot
  @Environment(\.dynamicTypeSize) private var typeSize
  let workspace: HostWorkspace
  let fromHome: Bool
  let hosts: [Profile]
  let states: [UUID: HostState]
  var canvas: AnyView?
  var heading: AnyView?
  /// Why a path did not open, for the screen gallery.
  var galleryMessage: String?
  private var reason: String { galleryMessage ?? workspace.message }
  private struct Request: Equatable {
    let query: String
    let generation: Int
    let focused: Bool
    let searchGeneration: Int
  }
  @Environment(\.pageWidth) private var width
  @FocusState private var focus: Bool
  @State var query = ""
  @State var completions: [PathMatch] = []
  @State var hits: [NameHit] = []
  @State var searchStatus: String?
  var body: some View {
    let profile = workspace.profile
    let matches = workspace.matches
    let titles = workspace.profiles.value.serviceTitles?[profile.id] ?? [:]
    return Group {
      if let canvas {
        VStack(alignment: .leading, spacing: heading == nil || !query.isEmpty ? 18 : 6) {
          let inlineHeading = width >= 760 && !typeSize.isAccessibilitySize
          let headerLayout = !inlineHeading && heading != nil && query.isEmpty
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 14))
            : AnyLayout(HStackLayout(spacing: 8))
          headerLayout {
            if query.isEmpty, let heading {
              heading
              if inlineHeading { Spacer(minLength: 12) }
            }

            HStack {
              if !typeSize.isAccessibilitySize {
                Glyph("magnifyingglass").foregroundStyle(HouseColor.muted)
              }
              let title: LocalizedStringKey = heading != nil && query.isEmpty
                ? "Search or go to" : "Find an article, folder or website"
              TextField(mobile: title, text: $query, hint: typeSize.isAccessibilitySize ? "Search" : nil)
                .accessibilityLabel(title).mobileField().font(.body).focused($focus).onSubmit { submit() }
              if !typeSize.isAccessibilitySize { Text("⌘K").secondaryText().accessibilityHidden(true) }
            }.padding(.horizontal, 18).frame(minHeight: heading == nil || !query.isEmpty ? 50 : 44)
              .mobileCard()
              .frame(maxWidth: inlineHeading && heading != nil && query.isEmpty ? 320 : .infinity)
              .overlay {
                if !query.isEmpty {
                  RoundedRectangle(cornerRadius: MobileMetrics.card, style: .continuous)
                    .strokeBorder(MobileAccent.link).allowsHitTesting(false)
                }
              }
            if !query.isEmpty || workspace.searchingReader {
              Button {
                query = ""
                focus = false
                workspace.searchingReader = false
                workspace.searchFocus = 0
              } label: {
                Text("Cancel").mobileControlTarget()
              }.foregroundStyle(MobileAccent.link)
            }
          }
          if query.isEmpty && !focus && !(snapshot && !hits.isEmpty) { canvas } else { canvasResults }
        }
        .onChange(of: workspace.searchFocus) { if workspace.searchFocus > 0 { focus = true } }
        .onAppear { if workspace.searchFocus > 0 { focus = true } }
      } else {
        PageScroll {
          VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
              StatusMark(state: states[profile.id] ?? .idle)
              Text(profile.host).mobileFont(15, .semibold).lineLimit(1).truncationMode(.middle)
            }.padding(.bottom, 6)
            HStack {
              HStack {
                Glyph("magnifyingglass").foregroundStyle(HouseColor.muted)
                Group {
                  if snapshot {
                    Text(query.isEmpty ? "Path, port or host" : query).foregroundStyle(
                      query.isEmpty ? HouseColor.muted : HouseColor.ink
                    ).lineLimit(1)
                    .frame(
                      maxWidth: .infinity, alignment: .leading)
                  } else {
                    TextField(mobile: "Path, port or host", text: $query, hint: typeSize.isAccessibilitySize ? "Search" : nil)
                      .accessibilityLabel("Path, port or host").focused($focus).mobileField()
                      .onSubmit {
                        workspace.openLocation(query)
                      }
                  }
                }.mobileFont(16)
              }.dynamicTypeSize(...DynamicTypeSize.xxxLarge).padding(.horizontal, 12).frame(
                minHeight: 50
              ).mobileCard()
                .overlay {
                  RoundedRectangle(cornerRadius: MobileMetrics.card, style: .continuous)
                    .strokeBorder(MobileAccent.link, lineWidth: 1.5)
                }
              Button { workspace.go = false } label: { Text("Cancel").mobileFont(15).mobileControlTarget() }
                .foregroundStyle(MobileAccent.link)
            }
            if query.isEmpty {
              ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                  Text("Try").secondaryText()
                  ForEach(
                    ["~/runs", ":6006", "user@host"].filter { example in
                      workspace.resolvers.contains { $0.resolve(example) != nil }
                    }, id: \.self
                  ) {
                    example in
                    Button {
                      query = example
                    } label: {
                      Text(example).font(.footnote.monospaced()).padding(8).background(
                        HouseColor.fill, in: RoundedRectangle(cornerRadius: 8))
                        .mobileControlTarget()
                    }.buttonStyle(.plain)
                  }
                }
              }
            }
            LazyVStack(spacing: 0) {
              ForEach(completions) { match in
                placeRow(
                  icon: match.place.directory == true ? "folder" : "doc",
                  title: (match.place.path as NSString).lastPathComponent, subtitle: "", place: match.place
                ) {
                  if match.place.directory == true {
                    query = match.input
                  } else {
                    workspace.go = false
                    workspace.open(
                      .file(
                        folder: (match.place.path as NSString).deletingLastPathComponent,
                        path: match.place.path))
                  }
                }
              }
            }
            if !reason.isEmpty { Text(reason).secondaryText().accessibilityAddTraits(.isStaticText) }
            if !matches.isEmpty {
              Text("Choose a match").secondaryText()
              ForEach(matches.indices, id: \.self) { index in
                Button {
                  workspace.navigate(matches[index])
                } label: {
                  switch matches[index] {
                  case .profile(let host): Text("Host · " + host.account + "@" + host.host)
                  case .otherService(let host, let address):
                    Text(host.account + "@" + host.host + ":" + String(address.port))
                  case .host(let name): Text("Host · " + name)
                  case .path(let path): Text("File · " + path)
                  case .service(let address): Text(verbatim: "Website · :" + String(address.port))
                  }
                }.frame(minHeight: 44)
              }
            }
            if !hits.isEmpty { Text(query.isEmpty ? "Recent files" : "Files").secondaryText().padding(.top, 12) }
            ForEach(hits) { hit in
              placeRow(
                icon: hit.place.directory == true ? "folder" : "doc",
                title: (hit.place.path as NSString).lastPathComponent, subtitle: hit.subtitle,
                searchQuery: query, place: hit.place
              ) {
                workspace.go = false
                workspace.push(workspace.fresh(.result(hit)))
              }
            }
            if let searchStatus { Text(searchStatus).secondaryText() }
            if !fromHome && query.isEmpty {
              workspace.places()
            }
            if !fromHome && !filteredServices.isEmpty {
              Text("Websites").secondaryText().padding(.top, 12)
              ForEach(filteredServices, id: \.self) { pin in
                FileLine(
                  icon: "network", title: ":\(pin.port)", subtitle: titles[pin.port] ?? "Website"
                ) { workspace.openService(pin) }
              }
            }
            if !fromHome && !filteredVisits.isEmpty && (hits.isEmpty || !query.isEmpty) {
              Text("Recent").secondaryText().padding(.top, 12)
              ForEach(filteredVisits, id: \.path) { visit in
                workspace.historyLine(visit)
              }
            }
            if !filteredHosts.isEmpty { Text("Hosts").secondaryText().padding(.top, 12) }
            ForEach(filteredHosts) { host in
              if host.id != filteredHosts.first?.id { Hairline() }
              HostRow(
                profile: host, state: states[host.id] ?? .idle,
                lastVisit: workspace.profiles.value.history.first { $0.profile == host.id }
              ) { workspace.navigate(.profile(host)) }
            }
          }.padding(.horizontal, 20)
        }.frame(maxWidth: .infinity, maxHeight: .infinity).background(HouseColor.paper).onAppear {
          focus = true
        }
      }
    }.onChange(of: query) {
      completions = []
      hits = []
      searchStatus = nil
      workspace.matches = []
      workspace.message = ""
    }
    .task(
      id: Request(
        query: query, generation: workspace.files.generation, focused: focus,
        searchGeneration: workspace.fileSearch.generation)
    ) {
      guard !snapshot else { return }
      let input = query
      hits = []
      searchStatus = nil
      completions = []
      if input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        if let index = workspace.fileSearch.value, focus {
          hits = await index.results("", visits: workspace.visits, since: nil)?.1 ?? []
        }
        return
      }
      do { try await Task.sleep(for: .milliseconds(180)) } catch { return }
      await withTaskGroup(of: Void.self) { group in
        for source in LocationResultSource.sources(search: workspace.fileSearch.value) {
          group.addTask { await refresh(source, input: input) }
        }
      }
    }
  }

  private func placeRow(
    icon: String, title: String, subtitle: String, searchQuery: String? = nil, place: Place,
    action: @escaping () -> Void
  ) -> some View {
    HStack {
      FileLine(icon: icon, title: title, subtitle: subtitle, searchQuery: searchQuery, action: action)
      workspace.placeButtons(place, at: .rowBar(order: 0))
    }
  }

  private var filteredServices: [ServiceAddress] {
    workspace.serviceList.filter {
      query.isEmpty || ":\($0.port)".contains(query)
        || workspace.websiteTitle($0).localizedStandardContains(query)
    }
  }
  private var filteredVisits: [Visit] {
    workspace.visits.filter {
      query.isEmpty || $0.title.localizedStandardContains(query) || $0.path.localizedStandardContains(query)
    }
  }
  private var filteredHosts: [Profile] {
    hosts.filter { query.isEmpty || $0.host.localizedStandardContains(query) }
  }

  private struct Choice: Identifiable {
    let group, title, detail, icon: String
    let target: Location
    var route: Route? = nil
    var key: String? = nil
    var prepared: SearchMatching.Candidate? = nil
    var id: String { group + (key ?? detail + title) }
  }
  private var choices: [Choice] {
    var items: [Choice] = []
    var paths: Set<String> = []
    func add(_ path: String, title: String, folder: Bool, hit: NameHit? = nil) {
      guard paths.insert(path).inserted else { return }
      items.append(
        Choice(
          group: folder ? "Folders" : "Articles", title: title,
          // The row's title already names the item, so the detail says only where it lives.
          detail: hit.flatMap { $0.words.isEmpty ? nil : $0.subtitle } ?? displayPath(
            (path as NSString).deletingLastPathComponent, home: workspace.homePath),
          icon: folder ? "folder" : "doc.text",
          target: .path(path),
          route: hit.flatMap { $0.words.isEmpty ? nil : Route.result($0) } ?? (folder
            ? .folder(path)
            : workspace.visits.first { $0.path == path }.map(Route.recent)
              ?? workspace.fresh(.document(path))), key: path, prepared: hit?.prepared))
    }
    for hit in hits {
      add(
        hit.id,
        title: (hit.id as NSString).lastPathComponent,
        folder: hit.place.directory == true, hit: hit)
    }
    if query.isEmpty { return items }
    for visit in filteredVisits { add(visit.path, title: visit.title, folder: false) }
    for pin in workspace.pinned where pin.path.localizedStandardContains(query) {
      add(pin.path, title: (pin.path as NSString).lastPathComponent, folder: pin.directory == true)
    }
    for site in filteredServices {
      items.append(
        Choice(
          group: "Websites", title: workspace.websiteTitle(site), detail: ":\(site.port)",
          icon: "globe", target: .service(site)))
    }
    for host in filteredHosts {
      items.append(
        Choice(
          group: "Hosts", title: host.host, detail: host.account, icon: "desktopcomputer",
          target: .profile(host)))
    }
    if query.contains("/") {
      for item in completions {
        items.append(
          Choice(
            group: "Paths", title: item.input, detail: "",
            icon: item.place.directory == true ? "folder" : "doc", target: .path(item.place.path)))
      }
    }
    // An exact website name, or a prefix of one of its words, opens directly on Return.
    if let index = items.firstIndex(where: {
      $0.group == "Websites"
        && $0.title.split(separator: " ").contains { $0.lowercased().hasPrefix(query.lowercased()) }
    }) {
      items.insert(items.remove(at: index), at: 0)
    }
    return items
  }
  private func activate(_ choice: Choice) {
    if choice.group == "Paths", case .path(let path) = choice.target,
      let match = completions.first(where: { $0.place.path == path }), match.place.directory == true
    {
      query = match.input
    } else {
      let target = choice.target
      query = ""
      focus = false
      if let route = choice.route { workspace.push(route) } else { workspace.navigate(target) }
    }
  }
  private func submit() {
    if let first = choices.first {
      if first.group == "Paths" { workspace.navigate(first.target) } else { activate(first) }
    } else {
      workspace.openLocation(query)
    }
  }
  private var canvasResults: some View {
    let items = choices
    return VStack(alignment: .leading, spacing: 8) {
      ForEach(query.isEmpty ? ["Recent files"] : ["Top hit", "Articles", "Websites", "Folders", "Hosts", "Paths"], id: \.self) {
        group in
        let rows: [Choice] = switch group {
        case "Recent files": items
        case "Top hit": Array(items.prefix(1))
        default: items.dropFirst().filter { $0.group == group }
        }
        if !rows.isEmpty {
          Text(group).secondaryText().padding(.top, 10)
          ForEach(rows) { row in
            Button {
              activate(row)
            } label: {
              HStack {
                LibraryIcon(row.icon, size: 21)
                VStack(alignment: .leading, spacing: 3) {
                  searchTitle(row.title, query: query, prepared: row.prepared).mobileFont(16)
                  searchTitle(row.detail, query: query).secondaryText().lineLimit(2)
                }.multilineTextAlignment(.leading)
                Spacer()
              }.padding(.horizontal, 12).frame(minHeight: 46)
                .background(
                  group == "Top hit" ? HouseColor.fill : Color.clear,
                  in: RoundedRectangle(cornerRadius: 10))
            }
            Hairline()
          }
        }
      }
      if let searchStatus { Text(searchStatus).secondaryText() }
      if !reason.isEmpty { Text(reason).secondaryText() }
      Text("Type a name, a path such as ~/notes or a port such as :8888.").secondaryText()
    }.frame(maxWidth: 760, alignment: .leading)
  }

  private func refresh(_ source: LocationResultSource, input: String) async {
    do {
      switch source {
      case .paths(let complete):
        if canvas != nil && !input.contains("/") { return }
        guard let files = workspace.files.value else { return }
        let found = try await complete(input, workspace.relativeFolder, files)
        try Task.checkCancellation()
        if input == query { completions = found }
      case .files(let index):
        guard !input.hasPrefix("/"), !input.hasPrefix("~/"), !input.contains("://"),
          !input.hasPrefix(":"), !input.hasPrefix("prompt:")
        else { return }
        var revision: Int?
        repeat {
          if let result = await index.results(input, visits: workspace.visits, since: revision) {
            try Task.checkCancellation()
            guard input == query else { return }
            (revision, hits, searchStatus) = result
          }
          try await Task.sleep(for: .milliseconds(600))
        } while !Task.isCancelled
      }
    } catch {}
  }
}

struct PlaceRows: View {
  let workspace: HostWorkspace
  var body: some View {
    let pinned = workspace.pinned
    let actions = workspace.core.runtime.contributions(ReaderKeys.FileActions.self, realm: workspace.profile.realm)
    VStack(alignment: .leading, spacing: 0) {
      row(nil, rule: !pinned.isEmpty)
      ForEach(Array(pinned.enumerated()), id: \.element.id) { index, place in
        row(place, rule: index + 1 < pinned.count).contextMenu {
          // Move Up, Move Down and Unpin: the file actions at `.placeMenu` that show for the place.
          Entries(registry: actions) { entries in
            ForEach(Self.menu(FileActionRegistry(entries), place, workspace: workspace)) { item in
              Button(item.action.title(item.context)) { item.action.start(item.context) }
                .disabled(!item.action.isEnabled(item.context))
            }
          }
        }
      }
    }
  }
  /// A pinned place's menu, in order.
  static func menu(_ registry: FileActionRegistry, _ place: Place, workspace: HostWorkspace) -> [PlacedAction] {
    workspace.placeActions(registry, place, at: .placeMenu(order: 0))
  }
  @ViewBuilder private func row(_ place: Place?, rule: Bool) -> some View {
    let title = place.map { ($0.path as NSString).lastPathComponent } ?? "Home folder"
    let icon = place == nil ? (workspace.sideToolbar ? "folder" : "house") : place?.directory == true ? "folder" : "doc"
    FileLine(
      icon: icon, title: title,
      subtitle: place.map { displayPath(($0.path as NSString).deletingLastPathComponent, home: workspace.homePath) } ?? "",
      chevron: true, rule: rule, onHome: true
    ) { workspace.choosePlace(place) }
  }
}

/// A place's file actions at one placement as icon buttons, such as Pin beside a folder: each says what it does to the
/// place by its accessibility label.
struct PlaceActionButtons: View {
  let workspace: HostWorkspace
  let place: Place
  let placement: FileActionPlacement
  var body: some View {
    Entries(registry: workspace.core.runtime.contributions(ReaderKeys.FileActions.self, realm: workspace.profile.realm)) { entries in
      // Each by its symbol: an action placed here without one is refused when it is given.
      ForEach(workspace.placeActions(FileActionRegistry(entries), place, at: placement)) { item in
        IconButton(
          label: item.action.accessibilityLabel?(item.context) ?? item.action.title(item.context),
          symbol: item.action.symbol?(item.context) ?? "", circle: false
        ) { item.action.start(item.context) }
      }
    }
  }
}
