import AppKit
import Observation
import ReaderKit
import ServerViewers
import SwiftUI

struct ScreenMenu: Sendable {
    var providers: [ScreenProvider] = []
    var open: @MainActor @Sendable (String?, ScreenRoute?) -> Void = { _, _ in }
}

extension EnvironmentValues {
    @Entry var screenMenu = ScreenMenu()
}

@MainActor @Observable
final class ScreenWorkspace {
    /// A provider and its window-local state stay together for the lifetime of this window.
    struct Entry: Identifiable {
        let id: String
        let title: String
        let source: any ScreenSource
    }

    let entries: [Entry]
    private(set) var selection: Entry
    var source: any ScreenSource { selection.source }
    var query = ""
    var inSession = false

    init?(providers: [ScreenProvider], context: ScreenContext) {
        let entries = providers.map { Entry(id: $0.id, title: $0.title, source: $0.make(context)) }
        guard let first = entries.first, Set(entries.map(\.id)).count == entries.count else { return nil }
        self.entries = entries
        for entry in entries {
            if let desktop = entry.source.desktops.first {
                selection = entry
                entry.source.select(.saved(desktop.id))
                return
            }
        }
        selection = first
        source.select(.new)
    }

    func select(_ id: String, _ target: ScreenTarget) {
        guard !inSession, let entry = entries.first(where: { $0.id == id }) else { return }
        selection = entry
        entry.source.select(target)
    }

    func matches(_ desktop: ScreenDesktop) -> Bool {
        let filter = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return filter.isEmpty || [desktop.name, desktop.subtitle, desktop.address].contains {
            $0.localizedCaseInsensitiveContains(filter)
        }
    }
}

@MainActor
private struct ScreenWindowView: View {
    @Bindable var model: ScreenWorkspace
    @ObservedObject var store: TunnelStore

    var body: some View {
        HStack(spacing: 0) {
            if !model.inSession {
                sidebar.frame(width: 222)
                    .background(.primary.opacity(0.035))
                    .background(Color(nsColor: .windowBackgroundColor))
                Divider()
            }
            VStack(spacing: 0) {
                if model.source.isNew && model.entries.count > 1 {
                    Picker("Service", selection: Binding(get: { model.selection.id }, set: { model.select($0, .new) })) {
                        ForEach(model.entries) { Text($0.title).tag($0.id) }
                    }
                    .pickerStyle(.segmented).labelsHidden()
                    .frame(maxWidth: 350).padding(.horizontal).padding(.top, 18)
                }
                model.source.detail()
                    .id(model.selection.id)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .background(Color(nsColor: .windowBackgroundColor))
        }
        .environment(\.screenSessionActive, $model.inSession)
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("", text: $model.query, prompt: Text("Search desktops").foregroundColor(.secondary))
                    .textFieldStyle(.plain)
                    .accessibilityLabel("Search desktops")
                if !model.query.isEmpty {
                    Button("Clear search", systemImage: "xmark.circle.fill") { model.query = "" }
                        .labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(.secondary)
                }
            }
            .padding(7).background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
            .padding(.horizontal, 10).padding(.top, 14)
            Text("Saved").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                .padding(.leading, 18).padding(.top, 18).padding(.bottom, 6)
            ScrollView {
                VStack(spacing: 2) {
                    ForEach(model.entries) { entry in
                        ForEach(entry.source.desktops.filter(model.matches)) { item in
                            let selected = model.selection.id == entry.id && entry.source.selectedID == item.id
                            Button { model.select(entry.id, .saved(item.id)) } label: {
                                HStack(spacing: 9) {
                                    Image(systemName: item.symbol).font(.system(size: 17)).foregroundStyle(item.tint)
                                        .frame(width: 24)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(item.name).font(.body.weight(.medium))
                                        Text(item.subtitle).font(.callout).foregroundStyle(.secondary)
                                    }.lineLimit(1)
                                    Spacer(minLength: 0)
                                }
                                .padding(9).frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color.accentColor.opacity(selected ? 0.19 : 0), in: RoundedRectangle(cornerRadius: 8))
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain).help(item.name + " · " + item.address)
                            .accessibilityAddTraits(selected ? .isSelected : [])
                        }
                    }
                    if !model.entries.contains(where: { $0.source.desktops.contains(where: model.matches) }) {
                        Text(model.query.isEmpty ? "No saved desktops" : "No matching desktops")
                            .foregroundStyle(.secondary).font(.callout).padding(.top, 12)
                    }
                }.padding(.horizontal, 10)
            }
            Spacer(minLength: 0)
            Button("Add Desktop…", systemImage: "plus") {
                model.query = ""
                model.select(model.selection.id, .new)
            }
            .buttonStyle(.borderless).foregroundStyle(.primary).padding(16)
        }
    }
}

/// Owned by the application, never by MenuBarExtra's transient view hierarchy.
@MainActor
final class ScreenWindowController: NSObject, NSWindowDelegate {
    private(set) var window: NSWindow?
    private(set) var workspace: ScreenWorkspace?
    var onOpen: (() -> Void)?
    var onClose: (() -> Void)?
    var onFocus: (() -> Void)?
    var openURL: (URL) -> Bool = { url in
        NSWorkspace.shared.urlForApplication(toOpen: url) != nil && ScreenEffects.open(url)
    }

    func show(providers: [ScreenProvider], store: TunnelStore, defaults: UserDefaults, shell: AppShell,
              provider: String? = nil, route: ScreenRoute? = nil) {
        if let provider {
            guard let item = providers.first(where: { $0.id == provider }) else { return }
            if let route {
                guard store.tunnels.contains(route.tunnel), route.tunnel.rules.contains(route.rule),
                      route.rule.viewerEndpoint != nil, item.canStart || store.phase(for: route.tunnel) == .running
                else { return }
            }
        }
        if window == nil {
            let context = ScreenContext(store: store, defaults: defaults, openURL: openURL)
            guard let model = ScreenWorkspace(providers: providers, context: context) else { return }
            workspace = model
            let size = NSSize(width: 780, height: 520)
            let panel = shell.makeWindow(NSRect(origin: .zero, size: size),
                                         [.titled, .closable, .miniaturizable, .resizable])
            window = panel
            panel.title = "Screen"
            panel.tabbingMode = .disallowed
            panel.isReleasedWhenClosed = false
            panel.collectionBehavior.insert(.fullScreenPrimary)
            let minimum = NSSize(width: 650, height: 460)
            panel.contentMinSize = minimum
            panel.contentView = NSHostingView(rootView: ScreenWindowView(model: model, store: store)
                .frame(minWidth: minimum.width, minHeight: minimum.height))
            panel.setContentSize(size)
            panel.center()
            if shell.frameAutosaveName != nil { panel.setFrameAutosaveName("RelayBar Screen") }
            panel.delegate = self
            onOpen?()
        }
        if let provider, let workspace, !workspace.inSession {
            workspace.query = ""
            workspace.select(provider, route.map(ScreenTarget.forward) ?? .new)
        }
        if let window {
            ScreenEffects.bringForward(window, restoringFromDock: true)
            shell.comeForward()
        }
    }

    func windowDidBecomeKey(_ notification: Notification) { onFocus?() }

    func windowWillClose(_ notification: Notification) {
        window?.delegate = nil
        window?.contentView = nil
        workspace = nil
        window = nil
        onClose?()
    }
}
