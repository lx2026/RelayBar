import PreviewSupport
import Composition
import DocumentReview
import HouseStyle
import ImageIO
import MobileCore
import ReaderCore
import SwiftUI

/// Whether a file of this name is shown as an image in a place with these kinds.
func imageFile(_ path: String, kinds: PlaceKinds) -> Bool {
  kinds.extensions(of: Format.image.kind).contains((path as NSString).pathExtension.lowercased())
}

func displayPath(_ path: String, home: String?) -> String {
  guard let home else { return path }
  if path.isSamePath(home) { return "~" }
  let prefix = home.hasSuffix("/") ? home : home + "/"
  return path.hasPathPrefix(prefix) ? "~/" + path.droppingPathPrefix(prefix) : path
}

/// What a folder's listing is read again on: the files' generation, the place's kinds and a retry.
struct FolderRead: Equatable {
  let generation: Int
  let kinds: PlaceKinds
  let attempt: Int
}

/// What a file's card in a folder's grid shows: a small picture of an image, a page's excerpt for a Markdown or text
/// file, or its glyph.
enum FolderTile: String {
  case thumbnail, page, glyph
  init(_ name: String, kinds: PlaceKinds) {
    self = imageFile(name, kinds: kinds) ? .thumbnail : FileKind(name, kinds: kinds) == .document ? .page : .glyph
  }
}

enum FileKind: Int {
  case document, html, data, image, video, other
  init(_ name: String, kinds: PlaceKinds) {
    switch (name as NSString).pathExtension.lowercased() {
    case let ext where PreviewFileTypes.json.contains(ext): self = .data
    case let ext where PreviewFileTypes.html.contains(ext): self = .html
    case let ext where PreviewFileTypes.video.contains(ext): self = .video
    default: self = imageFile(name, kinds: kinds) ? .image : Format.isDocument(name) ? .document : .other
    }
  }
}

/// The image's place among the folder's images, in the order the folder shows them.
func imagePosition(
  _ path: String, rows: [FileRow], kinds: PlaceKinds, order: FolderOrder = .modified
) -> String? {
  let images = sortedFolderFiles(
    rows.filter {
      !$0.stamp.directory && !$0.name.hasPrefix(".") && imageFile($0.name, kinds: kinds)
    }, order: order)
  guard let index = images.firstIndex(where: { $0.name == (path as NSString).lastPathComponent })
  else { return nil }
  return "\(index + 1) of \(images.count)"
}

func imageCaption(_ path: String, position: String?) -> String {
  let parent = (path as NSString).deletingLastPathComponent
  return [(parent as NSString).lastPathComponent, position].compactMap { $0 }.joined(
    separator: " · ")
}

private func modifiedTime(_ seconds: UInt32) -> String {
  let date = Date(timeIntervalSince1970: Double(seconds))
  let minutes = max(0, Int(-date.timeIntervalSinceNow / 60))
  if minutes < 60 { return "\(minutes) min" }
  if Calendar.current.isDateInYesterday(date) { return "Yesterday" }
  if minutes < 1440 { return "\(minutes / 60) h" }
  return date.formatted(date: .abbreviated, time: .omitted)
}

struct RowFacts {
  var position: String?
  var image: CGImage?
  var count: Int?
  var stamp: FileStamp
  var preview: DocumentPreview?
}
extension EnvironmentValues {
  @Entry var galleryRows: [String: RowFacts] = [:]
}
private struct RowRead: Equatable {
  let path: String
  let stamp: FileStamp
  let limit: Int
  let connected: Bool
  var order: FolderOrder = .modified
  var kinds: PlaceKinds? = nil
}
struct HistoryLine: View {
  @Environment(\.galleryRows) var facts
  @State private var position: String?
  let visit: Visit
  let files: (any RemoteFiles)?
  let reader: Reader?
  let limit: Int
  let kinds: PlaceKinds
  let order: FolderOrder
  var missing: String?
  /// The host's home folder, so the folder a file is in reads as on the Mac start page.
  var home: String? = nil
  var onHome = false
  var rule = true
  let open: () -> Void
  @State private var changed = false
  @State private var image: CGImage?
  var body: some View {
    let changed = facts[visit.path].map { $0.stamp != visit.stamp } ?? self.changed
    FileLine(
      icon: kinds.facts(forName: visit.path).listGlyph, title: visit.title,
      subtitle: missing.map { "Turn on " + $0 }
        ?? (imageFile(visit.path, kinds: kinds)
          ? imageCaption(visit.path, position: facts[visit.path]?.position ?? position)
          : (visit.path as NSString).lastPathComponent + " · "
            + displayPath((visit.path as NSString).deletingLastPathComponent, home: home)
            + (changed ? " · changed since you read it" : "")),
      time: onHome ? visit.date.formatted(.relative(presentation: .named, unitsStyle: .narrow)) : nil,
      changed: changed, rule: rule, image: limit == 0 ? nil : facts[visit.path]?.image ?? image,
      onHome: onHome,
      location: onHome && missing == nil && !imageFile(visit.path, kinds: kinds)
        ? FileLocation(visit, home: home) : nil, action: open
    )
    .task(id: RowRead(path: visit.path, stamp: visit.stamp, limit: limit, connected: reader != nil,
      order: order, kinds: kinds))
    {
      guard let stamp = try? await files?.stat(visit.path) else { return }
      if imageFile(visit.path, kinds: kinds),
        let rows = try? await files?.list((visit.path as NSString).deletingLastPathComponent)
      {
        guard !Task.isCancelled else { return }
        position = imagePosition(visit.path, rows: rows, kinds: kinds, order: order)
      }
      self.changed = stamp != visit.stamp
      image = await smallImage(visit.path, stamp, reader, limit)
    }
  }
}
@MainActor func smallImage(
  _ path: String, _ stamp: FileStamp, _ reader: Reader?, _ limit: Int
) async -> CGImage? {
  guard let kinds = reader?.placeKinds, imageFile(path, kinds: kinds),
    let bytes = try? await reader?.thumbnail(path: path, stamp: stamp, limit: limit),
    let source = CGImageSourceCreateWithData(bytes as CFData, nil)
  else { return nil }
  return CGImageSourceCreateImageAtIndex(source, 0, nil)
}

struct FolderScreen: View {
  let workspace: HostWorkspace
  let path: String
  let homePath: String?
  @ObservedObject var files: ServicePort<any RemoteFiles>
  let reader: Reader?
  let limit: Int
  let history: [Visit]
  let actions: Contributions<FileActionContribution>?
  let open: (Route) -> Void
  @State var rows: [FileRow] = []
  /// Why the folder did not open; Retry, Unpin for a pinned folder, and Dismiss sit beside it (Task 117).
  @State var failure: String?
  @State private var attempt = 0
  @State private var deletion: RemovalTarget?
  @StateObject private var questions = ActionQuestions()
  private var order: FolderOrder {
    workspace.profiles.value.folderOrder?[workspace.profile.id] ?? .modified
  }
  private var segments: [String] {
    var paths = [path]
    while let last = paths.last, last != homePath && last != "/" && !last.isEmpty {
      paths.append((last as NSString).deletingLastPathComponent)
    }
    return paths.reversed()
  }
  @State private var query = ""
  @Environment(\.homeActions) private var home
  @State private var filtering = false
  @FocusState private var filterFocused: Bool
  private var sideLayout: Bool { workspace.sideToolbar && home != nil }
  @State private var changedOnly = false
  @Environment(\.padReader) var pad
  @Environment(\.pageWidth) var width
  @Environment(\.dynamicTypeSize) private var typeSize
  @ScaledMetric(relativeTo: .callout) private var cardWidth: CGFloat = 232
  @Environment(\.readerControls) private var controls
  @Environment(\.renderingGallery) private var snapshot
  @State var grid = false
  @State private var revealed = false
  #if os(iOS)
    @State private var scroll = ScrollPosition()
  #endif
  private var showsHidden: Bool { pad ? workspace.revealedFolder == path : revealed }
  private var cards: Bool { pad && grid }
  private var saver: Bool { workspace.savesData }
  private var listing: (shown: [FileRow], hidden: Int) { FolderListing.split(rows, name: \.name, revealed: showsHidden) }
  var hiddenCount: Int { listing.hidden }

  @State private var message = ""
  var body: some View {
    VStack(spacing: 0) {
      if pad && !sideLayout {
        MobileGlassGroup {
          HStack(spacing: 6) {
            if let controls {
              HStack(spacing: 0) {
                if !workspace.sideToolbar {
                  IconButton(label: "Back", symbol: "chevron.left", circle: false, action: controls.back)
                    .disabled(!controls.canGoBack)
                }
                IconButton(label: "Forward", symbol: "chevron.right", circle: false, action: controls.next)
                  .disabled(!controls.canGoForward)
              }.mobileGlassSurface(in: Capsule())
                .padding(.leading, controls.leadingInset > 0 ? controls.leadingInset + 8 : 0)
            }
            Spacer(minLength: 0)
            toolbar
          }
        }.padding(.horizontal, 12).padding(.bottom, 5)
      }
      PageScroll {
        if pad && !sideLayout {
          VStack(alignment: .leading, spacing: 0) {
            if segments.count > 1 { breadcrumbTrail }
            GoPage(
              workspace: workspace, fromHome: false, hosts: workspace.profiles.value.hosts,
              states: workspace.states.values, canvas: AnyView(contents), heading: AnyView(header)
            )
          }
          .padding(.horizontal, width < 520 ? 16 : 36)
        } else {
          VStack(alignment: .leading, spacing: 0) {
            header
            contents
          }.padding(.horizontal, pad ? 26 : 20)
            .padding(.top, sideLayout ? 14 : 0)
            .padding(.bottom, sideLayout || !pad ? 78 : 0)
        }
      }
      #if os(iOS)
        .scrollPosition($scroll)
        .onScrollGeometryChange(for: CGFloat.self) {
          $0.contentOffset.y
        } action: { _, value in
          if pad, !rows.isEmpty { workspace.folderMemory.offsets[path] = value }
        }
      #endif
    }
    #if os(iOS)
    .toolbar {
      if #available(iOS 27.1, *), sideLayout, !workspace.showingHome {
        ToolbarItem(placement: .topBarTrailing) {
          folderMenu
        }.axisBehavior(.verticalPreferred).visibilityPriority(.high)
      }
    }
    .overlay(alignment: .bottom) {
      if let home, (sideLayout || !pad), !filterFocused, !home.showing {
        MobileGlassGroup {
          HStack(spacing: 8) {
            HomeBar(title: nil, actions: home, showNavigation: !sideLayout)
            if !sideLayout {
              folderMenu.mobileGlassSurface(in: Circle(), interactive: true)
            }
          }
        }.padding(.horizontal, 14).padding(.bottom, 8)
      }
    }
    .mobileWorkPane()
    #endif
    .onAppear {
      guard pad, !snapshot else { return }
      grid = workspace.folderMemory.grids.contains(path)
      changedOnly = workspace.folderMemory.changedOnly[path] ?? false
    }
    .onDisappear {
      revealed = false
      if pad {
        workspace.folderMemory.changedOnly[path] = changedOnly
        if workspace.revealedFolder == path { workspace.revealedFolder = nil }
      }
    }
    .modifier(
      RemovalPrompt(
        target: $deletion, completed: { id in rows.removeAll { $0.id == id } },
        failure: { message = $0 })
    )
    .modifier(ActionQuestionDialog(questions: questions))
    .background(HouseColor.paper).task(id: FolderRead(generation: files.generation, kinds: workspace.kinds, attempt: attempt)) {
      do {
        if !snapshot, let service = files.value {
          #if os(iOS)
            let offset = workspace.folderMemory.offsets[path]
          #endif
          let listing: MobileCore.FolderListing
          do { listing = try await service.listing(path) } catch {
            try Task.checkCancellation()
            rows = []
            message = ""
            failure = HostFileReason.describe(error)
            return
          }
          try Task.checkCancellation()
          failure = nil
          rows = groupedRows(listing.rows, kinds: workspace.kinds)
          message = listing.notice
          #if os(iOS)
            if let offset {
              await Task.yield()
              scroll.scrollTo(y: offset)
            }
          #endif
        }
      } catch { if !Task.isCancelled { message = error.localizedDescription } }
    }
  }
  private var sortChoices: some View {
    Picker("Sort by", selection: Binding(
      get: { order },
      set: { choice in
        workspace.update {
          if $0.folderOrder == nil { $0.folderOrder = [:] }
          $0.folderOrder?[workspace.profile.id] = choice
        }
      })
    ) {
      ForEach(FolderOrder.allCases, id: \.self) { choice in
        Text(choice.rawValue).tag(choice)
      }
    }.pickerStyle(.inline)
  }

  @ViewBuilder private var placeActions: some View {
    if let actions {
      ForEach(workspace.placeActions(FileActionRegistry(actions.entries),
        .init(path: path, directory: true), at: .folderBar(order: 0))) { item in
        Button {
          item.action.start(item.context)
        } label: {
          let title = item.action.title(item.context)
          if let symbol = item.action.symbol?(item.context) {
            Label(title, systemImage: symbol)
          } else {
            Text(title)
          }
        }
      }
    }
  }

  private func changeLayout() {
    grid.toggle()
    guard pad else { return }
    if grid { workspace.folderMemory.grids.insert(path) }
    else { workspace.folderMemory.grids.remove(path) }
  }

  #if os(iOS)
  private var folderMenu: some View {
    Menu {
      placeActions
      Button(filtering ? "Clear folder filter" : "Filter by name", systemImage: "text.magnifyingglass") {
        filtering.toggle()
        if filtering {
          scroll.scrollTo(edge: .top)
          filterFocused = true
        } else {
          query = ""
        }
      }
      Toggle("Changed only", isOn: $changedOnly)
      Button(grid ? "Show list" : "Show grid", systemImage: grid ? "list.bullet" : "square.grid.2x2",
             action: changeLayout)
      Section("Sort by") { sortChoices }
      if let controls, controls.canGoForward {
        Button("Forward", systemImage: "chevron.forward", action: controls.next)
      }
    } label: {
      Glyph("ellipsis").font(.system(size: MobileMetrics.symbol, weight: .medium)).mobileControlTarget()
    }
    .menuStyle(.borderlessButton).menuIndicator(.hidden).tint(HouseColor.ink).fixedSize()
    .accessibilityLabel("Folder menu")
  }
  #endif

  private var sortMenu: some View {
    Menu {
      sortChoices
    } label: {
      HStack(spacing: 4) {
        Glyph("arrow.up.arrow.down").font(.system(size: MobileMetrics.symbol, weight: .medium))
        if pad && width >= 800 && !typeSize.isAccessibilitySize {
          Text(order == .modified ? "Date changed" : "Name").mobileFont(14)
        }
      }.mobileControlTarget()
    }
    .menuStyle(.borderlessButton).menuIndicator(.hidden).tint(HouseColor.ink).fixedSize()
    .accessibilityLabel("Sort by " + order.rawValue)
  }
  private var toolbar: some View {
    HStack(spacing: 0) {
      if pad && width >= 420 {
        workspace.placeButtons(.init(path: path, directory: true), at: .folderBar(order: 0))
      }
      IconButton(
        label: "Change layout", symbol: grid ? "list.bullet" : "square.grid.2x2",
        circle: false, action: changeLayout
      ).accessibilityValue(grid ? "Grid" : "List")
        .help(grid ? "Show list" : "Show grid")
      if !pad {
        IconButton(
          label: "Filter changed files",
          symbol: changedOnly
            ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease",
          circle: false
        ) { changedOnly.toggle() }
      }
      sortMenu
      if pad {
        Menu {
          if width < 420 { placeActions }
          Toggle("Changed only", isOn: $changedOnly)
        } label: {
          Glyph("ellipsis.circle").font(.system(size: MobileMetrics.symbol, weight: .medium)).mobileControlTarget()
        }.menuStyle(.borderlessButton).menuIndicator(.hidden).tint(HouseColor.ink).fixedSize()
          .accessibilityLabel("Folder menu")
      }
      if !pad {
        workspace.placeButtons(.init(path: path, directory: true), at: .folderBar(order: 0))
      }
    }.mobileGlassSurface(in: Capsule())
  }
  private var header: some View {
    VStack(alignment: .leading, spacing: 0) {
      if sideLayout { breadcrumbTrail }
      folderTitle
      if !pad && home == nil { toolbar.padding(.top, 8) }
      if !pad && !sideLayout {
        breadcrumbTrail
      } else if failure == nil {
        let rows = listing.shown
        let folders = rows.count(where: { $0.stamp.directory })
        let files = rows.count - folders
        let counts = [
          files > 0 ? "\(files) \(files == 1 ? "file" : "files")" : nil,
          folders > 0 ? "\(folders) \(folders == 1 ? "folder" : "folders")" : nil,
        ].compactMap { $0 }
        Text(counts.isEmpty ? "0 items" : counts.joined(separator: " · ")).secondaryText().padding(.top, 3)
      }
    }
  }
  /// Beside a folder that failed: Retry, the file actions it offers instead, such as Unpin when it is one of the host's
  /// Places (the folders the app remembers; it keeps no recent folders to remove), and Dismiss back to what was shown
  /// before.
  static func failureActions(_ offered: [String]) -> [String] {
    [RemoteFolderFailure.retry] + offered + [RemoteFolderFailure.dismiss]
  }
  /// The file actions a folder that failed offers instead, in order.
  static func unavailable(_ registry: FileActionRegistry, path: String, workspace: HostWorkspace) -> [PlacedAction] {
    workspace.placeActions(registry, .init(path: path, directory: true), at: .folderUnavailable(order: 0))
  }
  private var failed: some View {
    let offered = actions.map { Self.unavailable(FileActionRegistry($0.entries), path: path, workspace: workspace) } ?? []
    return VStack(alignment: .leading, spacing: 10) {
      Glyph("network").font(.title2).foregroundStyle(HouseColor.muted)
      Text(RemoteFolderFailure.title).mobileFont(20, .semibold)
      if let failure { Text(failure).secondaryText().textSelection(.enabled) }
      let layout = width < 360 || typeSize >= .xxLarge
        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
        : AnyLayout(HStackLayout(spacing: 8))
      layout {
        FailureButton(title: RemoteFolderFailure.retry, prominent: true) {
          failure = nil
          attempt += 1
        }
        // An action taken instead, such as Unpin, leaves the folder as Dismiss does.
        ForEach(offered) { item in
          FailureButton(title: item.action.title(item.context)) {
            item.action.start(item.context)
            workspace.back()
          }
        }
        FailureButton(title: RemoteFolderFailure.dismiss) { workspace.back() }
      }.padding(.top, 6)
    }.padding(.vertical, 28).frame(maxWidth: .infinity, alignment: .leading)
  }
  private var columns: [GridItem] {
    if cards {
      // The grid receives the space left after the sidebar, split and page margins.
      let size: GridItem.Size = typeSize.isAccessibilitySize
        ? .flexible() : .adaptive(minimum: max(232, cardWidth))
      return [GridItem(size, spacing: 14, alignment: .topLeading)]
    }
    return Array(repeating: GridItem(.flexible()), count: grid && !pad ? 2 : 1)
  }

  private var contents: some View {
    VStack(alignment: .leading, spacing: 0) {
      if failure != nil { failed }
      if pad && !sideLayout, let visit = history.first, (visit.path as NSString).deletingLastPathComponent == path
      {
        ContinueLine(visit: visit) { open(.recent(visit)) }
      }
      if !message.isEmpty { Text(message).secondaryText() }
      if (sideLayout || !pad) && changedOnly {
        Button("Showing changed files · Show all") { changedOnly = false }.mobileControlTarget()
      }
      if filtering || (!pad && !sideLayout && rows.count > 15) {
        HStack(spacing: 6) {
          TextField(mobile: "Filter folder", text: $query).focused($filterFocused).mobileField().mobileFont(16)
            .onSubmit { filterFocused = false }.frame(minHeight: MobileMetrics.target)
          if filterFocused || !query.isEmpty || filtering {
            IconButton(label: "Clear folder filter", symbol: "xmark.circle.fill", circle: false) {
              filterFocused = false
              query = ""
              filtering = false
            }.foregroundStyle(HouseColor.muted)
          }
        }.padding(.leading, 14).padding(.trailing, 4).mobileCard().padding(.top, 8)
      }
      ForEach([true, false], id: \.self) { folders in
        let group = group(folders)
        if !group.isEmpty {
          let sections =
            pad && !sideLayout && !folders && order == .modified
            ? ["Today", "This week", "Earlier"] : [folders ? "Folders" : "Files"]
          ForEach(sections, id: \.self) { title in
            let items = sections.count == 1 ? group : group.filter { period($0) == title }
            if !items.isEmpty {
              let onlyFolders = pad && !sideLayout && folders && items.count == listing.shown.count
              if !onlyFolders {
                Text(title).secondaryText().fontWeight(.semibold).padding(.top, pad ? 18 : 22).padding(
                  .bottom, 8)
              }
              LazyVGrid(columns: columns, spacing: cards ? 14 : 0) {
                ForEach(items) { row in item(row) }
              }.padding(.top, onlyFolders ? 14 : 0)
            }
          }
        }
      }
      if hiddenCount > 0 && !showsHidden {
        HStack {
          Text(FolderListing.hiddenLabel(hiddenCount)).secondaryText()
          Spacer()
          Button {
            if pad { workspace.revealedFolder = path } else { revealed = true }
          } label: {
            Text(FolderListing.show).frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
          }
          .accessibilityLabel(FolderListing.revealLabel(hiddenCount))
        }.frame(minHeight: 44)
      }
    }
  }
  private func period(_ row: FileRow) -> String {
    let date = Date(timeIntervalSince1970: Double(row.stamp.modified ?? 0))
    if Calendar.current.isDateInToday(date) { return "Today" }
    return Date().timeIntervalSince(date) < 7 * 86400 ? "This week" : "Earlier"
  }
  func group(_ folders: Bool) -> [FileRow] {
    sortedFolderFiles(
      listing.shown.filter { row in
        row.stamp.directory == folders
          && (query.isEmpty || row.name.localizedCaseInsensitiveContains(query))
          && (!changedOnly || visit(row).map { $0.stamp != row.stamp } == true)
      }, order: order)
  }
  private var folderTitle: some View {
    Text(path == homePath ? "Home folder" : (path as NSString).lastPathComponent)
      .mobileFont(pad ? (width < 760 ? 28 : 32) : 26, .bold).lineLimit(2).truncationMode(.middle)
  }
  private var breadcrumbTrail: some View {
    ViewThatFits(in: .horizontal) {
      breadcrumbs
      ScrollView(.horizontal) { breadcrumbs }.scrollIndicators(.hidden)
        .defaultScrollAnchor(.trailing)
    }
  }
  private var breadcrumbs: some View {
    // With no bottom location bar, identify the host here. The page title
    // already names the current folder, so only ancestors need links.
    let showHost = workspace.sideToolbar && !pad
    let trail = segments.dropLast(pad || sideLayout || showHost ? 1 : 0)
    return HStack(spacing: 0) {
      if showHost {
        HStack(spacing: 6) {
          StatusMark(state: workspace.state).scaleEffect(0.75)
          Text(verbatim: workspace.homeHost).secondaryText()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(workspace.profile.host), \(workspace.state.label)")
        .padding(.trailing, 8)
      }
      ForEach(trail, id: \.self) { segment in
        if showHost || segment != trail.first {
          Glyph("chevron.right").font(.caption2).foregroundStyle(HouseColor.faint)
        }
        Button(segment == homePath ? "Home folder" : (segment as NSString).lastPathComponent) {
          open(.folder(segment))
        }
        .secondaryText().padding(.leading, segment == trail.first && !showHost ? 0 : 8)
        .padding(.trailing, 8).frame(minWidth: 44, minHeight: 44, alignment: .leading).contentShape(Rectangle())
        .accessibilityLabel("Open " + segment)
      }
    }.dynamicTypeSize(...DynamicTypeSize.xxxLarge).fixedSize(horizontal: true, vertical: false)
  }
  func visit(_ row: FileRow) -> Visit? {
    history.first { $0.path == (path as NSString).appendingPathComponent(row.name) }
  }
  /// The row as its file actions see it, with what opening, following and removing do from this screen: a folder's
  /// scope or a file's, and Delete's removal only for a row that can be removed.
  static func rowActions(_ child: String, row: FileRow, kinds: KindCatalog, host: UUID, questions: ActionQuestions,
                         opening: RowOpening, remove: @escaping (RemovalTarget) -> Void,
                         failure: @escaping (String) -> Void) -> (FileActionContext.Scope, MobileActionHost) {
    let scope: FileActionContext.Scope =
      row.stamp.directory
      ? .folder(child)
      : .row(MobileActionHost.file(child, kinds: kinds, host: host, size: row.stamp.size, modified: row.stamp.modified))
    var services: [Any] = [opening]
    if row.remove != nil { services.append(RowRemoval(path: child, row: row, start: remove)) }
    return (scope, MobileActionHost(questions: questions, services: services, failure: failure))
  }
  func item(_ row: FileRow) -> some View {
    let child = (path as NSString).appendingPathComponent(row.name)
    let route =
      row.stamp.directory
      ? Route.folder(child) : Route(kind: imageFile(child, kinds: workspace.kinds) ? "image" : "document", path: child)
    let (scope, host) = Self.rowActions(
      child, row: row, kinds: workspace.core.kinds, host: workspace.profile.id, questions: questions,
      opening: RowOpening(
        open: { open(route) }, page: { page in open(.init(kind: page, path: child)) }, companions: row.companions,
        openCompanion: { name in open(.document((path as NSString).appendingPathComponent(name))) }),
      remove: { deletion = $0 }, failure: { message = $0 })
    return FolderLine(
      row: row, child: child, cards: cards, saver: saver, kinds: workspace.kinds, visit: visit(row), reader: reader,
      limit: limit, files: files.value
    ) {
      if pad {
        workspace.siblingPaths = group(false).map {
          (path as NSString).appendingPathComponent($0.name)
        }
      }
      if let actions, let tap = MobileActionHost.primary(FileActionRegistry(actions.entries), scope, host: host) {
        tap.action.start(tap.context)
      }
    }.contextMenu {
      if let actions {
        FileActionButtons(registry: actions, scope: scope, host: host)
      }
    }
  }
}

private struct FailureButton: View {
  let title: String
  var prominent = false
  let action: () -> Void
  var body: some View {
    Button(action: action) {
      Text(title).mobileFont(16, .semibold).lineLimit(1).padding(.horizontal, 18).frame(minHeight: 44)
        .foregroundStyle(prominent ? HouseColor.buttonText : HouseColor.ink)
        .background(prominent ? MobileAccent.link : HouseColor.fill, in: Capsule())
        .contentShape(Capsule())
    }.buttonStyle(.plain)
  }
}

private struct DirectoryButton: View {
  let name: String
  let detail: String
  let card: Bool
  let open: () -> Void
  @Environment(\.pageWidth) private var width
  @Environment(\.dynamicTypeSize) private var typeSize
  @ScaledMetric(relativeTo: .callout) private var labelHeight: CGFloat = 60

  var body: some View {
    Button(action: open) {
      if card {
        label.padding(.horizontal, 14).padding(.vertical, 10).card(14).contentShape(Rectangle())
      } else {
        label.padding(.vertical, 8).frame(minHeight: MobileMetrics.row).contentShape(Rectangle())
          .overlay(alignment: .bottom) { Hairline().padding(.leading, typeSize.isAccessibilitySize ? 0 : 52) }
      }
    }
    .buttonStyle(.plain)
    .accessibilityLabel(Text(verbatim: name))
    .accessibilityValue(detail)
  }

  private var label: some View {
    let stacked = card || width < 460 || typeSize >= .xxxLarge
    return HStack(spacing: 12) {
      if !typeSize.isAccessibilitySize {
        LibraryIcon("folder", size: card ? 26 : 24).frame(width: card ? 26 : 40)
      }
      VStack(alignment: .leading, spacing: 3) {
        Text(verbatim: name).font(.callout.weight(card ? .semibold : .medium))
          .lineLimit(card && !typeSize.isAccessibilitySize ? 2 : nil).truncationMode(.middle)
        if stacked { Text(detail).secondaryText() }
      }
      .multilineTextAlignment(.leading)
      .fixedSize(horizontal: false, vertical: true)
      .frame(maxWidth: .infinity, minHeight: card ? labelHeight : 0, alignment: .leading)
      if !stacked { Text(detail).secondaryText().monospacedDigit().fixedSize() }
    }
  }
}

private struct FolderLine: View {
  @Environment(\.galleryRows) var facts
  @Environment(\.padReader) private var pad
  let row: FileRow
  let child: String
  let cards, saver: Bool
  /// The kinds of the host's files, as its realm's plugins declare them.
  let kinds: PlaceKinds
  @State private var preview: DocumentPreview?
  let visit: Visit?
  let reader: Reader?
  let limit: Int
  let files: (any RemoteFiles)?
  let open: () -> Void
  @State private var count: Int?
  @State private var image: CGImage?
  var body: some View {
    let count = facts[child]?.count ?? self.count
    let size = row.stamp.size.map {
      ByteCountFormatter.string(fromByteCount: Int64(clamping: $0), countStyle: .file)
    }
    let title =
      visit?.title ?? (saver ? nil : (facts[child]?.preview ?? preview)?.title) ?? row.name
    let excerpt =
      visit?.excerpt ?? (saver ? nil : (facts[child]?.preview ?? preview)?.excerpt)
      ?? ""
    let folderDetail = count.map { "\($0) " + ($0 == 1 ? "item" : "items") } ?? "Folder"
    return Group {
      if pad && row.stamp.directory {
        DirectoryButton(name: row.name, detail: folderDetail, card: cards, open: open)
      } else if cards {
        Button(action: open) {
          let tile = FolderTile(child, kinds: kinds)
          if tile == .thumbnail, let img = facts[child]?.image ?? image, limit > 0 {
            VStack(alignment: .leading) {
              Image(decorative: img, scale: 1).resizable().scaledToFit().frame(maxWidth: .infinity)
                .frame(height: 152).background(HouseColor.stage)
              Text(row.name).mobileFont(15, .semibold).padding(8)
            }.card(12).transition(Motion.appearing)
          } else {
            let detail = [row.stamp.modified.map(modifiedTime), size].compactMap { $0 }.joined(separator: " · ")
            VStack(alignment: .leading, spacing: 10) {
              HStack(spacing: 12) {
                LibraryIcon(kinds.facts(forName: child).listGlyph, size: 26)
                  .frame(width: 32).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                  Text(verbatim: title).mobileFont(16, .semibold).lineLimit(2).truncationMode(.middle)
                    .fixedSize(horizontal: false, vertical: true)
                  if title != row.name {
                    Text(verbatim: row.name).secondaryText().lineLimit(1).truncationMode(.middle)
                  }
                  if !detail.isEmpty { Text(detail).secondaryText().lineLimit(2) }
                }
              }
              if tile == .page && !excerpt.isEmpty {
                Text(verbatim: excerpt).mobileFont(14).foregroundStyle(HouseColor.muted).lineLimit(3)
              }
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14).card(14).contentShape(Rectangle())
          }
        }
      } else {
        FileLine(
          icon: row.stamp.directory ? "folder" : kinds.facts(forName: child).listGlyph,
          title: title + (row.companions.isEmpty ? "" : "  { }"),
          subtitle: row.stamp.directory
            ? folderDetail
            : FileKind(child, kinds: kinds) == .document
              ? [title == row.name ? nil : row.name, excerpt.isEmpty ? size : excerpt].compactMap { $0 }.joined(
                separator: " · ") : visit.map { _ in row.name } ?? size ?? "",
          time: row.stamp.directory
            ? nil
            : row.stamp.modified.map(modifiedTime),
          changed: visit.map { $0.stamp != row.stamp } ?? false, chevron: row.stamp.directory,
          image: limit == 0 ? nil : facts[child]?.image ?? image, inExpandedList: pad, action: open
        )
      }
    }
    .task(
      id: RowRead(
        path: child, stamp: row.stamp, limit: saver ? 0 : 1,
        connected: reader != nil && visit == nil), priority: .background
    ) {
      preview = nil
      if !saver, !row.stamp.directory, visit == nil {
        preview = try? await reader?.preview(path: child, stamp: row.stamp)
      }
    }
    .task(id: RowRead(path: child, stamp: row.stamp, limit: limit, connected: reader != nil)) {
      if row.stamp.directory {
        self.count = try? await files?.list(child).count
      } else {
        image = await smallImage(child, row.stamp, reader, limit)
      }
    }
  }
}

func sortedFolderFiles(_ rows: [FileRow], order: FolderOrder) -> [FileRow] {
  rows.sorted { a, b in
    FolderListing.precedes((a.name, a.stamp.directory, a.stamp.modified.map(Double.init)),
                           (b.name, b.stamp.directory, b.stamp.modified.map(Double.init)), newestFirst: order == .modified)
  }
}
