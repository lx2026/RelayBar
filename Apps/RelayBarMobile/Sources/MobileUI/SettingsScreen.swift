import Composition
import CompositionUI
import HouseStyle
import MobileCore
import SwiftUI

struct SettingsScreen: View {
  let core: MobileComposition
  @ObservedObject var profiles: PreferenceStore<Preferences>
  let done: () -> Void
  var body: some View {
    NavigationStack {
      SettingsContent(core: core, profiles: profiles, done: done)
    }
    .environment(\.pluginHostRealms, profiles.value.hosts.map(\.realm))
    .pluginDetailSupplement { plugin in
      HostPluginSettings(core: core, profiles: profiles, plugin: plugin)
    }
  }
}

struct SettingsContent: View {
  let core: MobileComposition
  @ObservedObject var profiles: PreferenceStore<Preferences>
  let done: () -> Void
  @State var key = ""
  @State private var keyMissing = false
  @State private var error = ""
  @State var sizes: [UUID: Int] = [:]
  @Environment(\.renderingGallery) private var gallery
  @Environment(\.dynamicTypeSize) private var type
  @Environment(\.mobileRailOnLeft) private var railOnLeft

  var body: some View {
    GeometryReader { area in
      let pane = MobilePanes(size: area.size, division: area.activeDivision, preferLeft: railOnLeft).controls
      PageScroll {
        VStack(alignment: .leading, spacing: 20) {
          if gallery { Text("Settings").font(.title.bold()) }
          NavigationLink {
            PluginsWorkspace(composer: core.composer, layout: .touch, realmTitle: title)
          } label: {
            HStack {
              Label("Plugins", systemImage: "puzzlepiece.extension")
              Spacer()
              Glyph("chevron.forward").foregroundStyle(HouseColor.muted)
            }
            .frame(minHeight: MobileMetrics.row).padding(.horizontal, MobileMetrics.inset)
            .mobileCard().contentShape(Rectangle())
          }.buttonStyle(.plain)
          if !profiles.value.hosts.isEmpty {
            section("Storage") {
              ForEach(profiles.value.hosts) { host in
                if host.id != profiles.value.hosts.first?.id { Hairline() }
                storage(host)
              }
            }
          }
          section("Device public key") {
            Text(key.isEmpty ? (keyMissing ? "No device key exists yet." : "Checking device key…") : key)
              .font(.caption.monospaced()).textSelection(.enabled)
              .fixedSize(horizontal: false, vertical: true).padding(.top, MobileMetrics.inset)
            if keyMissing && key.isEmpty {
              Button {
                Task {
                  do { key = try await core.keyProvider.key().authorizedKey }
                  catch { self.error = error.localizedDescription }
                }
              } label: { Text("Create Key").mobileControlTarget() }
            } else {
              Button { HouseClipboard.copy(key) } label: {
                Label("Copy", systemImage: "doc.on.doc").mobileControlTarget()
              }.disabled(key.isEmpty)
            }
          }
          section("About") {
            aboutLink("Privacy Policy", "https://github.com/lx2026/RelayBar/blob/main/PRIVACY.md#iphone-and-ipad")
            Hairline()
            aboutLink("RelayBar Support", "https://github.com/lx2026/RelayBar/issues")
          }
          HStack(spacing: 10) {
            RelayMark(size: 24)
            Text("RelayBar · \(version) (\(build))").font(.subheadline).foregroundStyle(HouseColor.muted)
          }.padding(.horizontal, 4)
          if CommandLine.arguments.contains("--demo-host"), let host = profiles.value.hosts.first {
            NavigationLink("Demo approval sheets") {
              DemoApprovalScreens(profile: host)
            }
          }
          if !error.isEmpty { Text(error).foregroundStyle(HouseColor.failure) }
        }.frame(maxWidth: 560, alignment: .leading).padding(20).frame(maxWidth: .infinity)
      }.inMobilePane(pane)
    }
    .background(HouseColor.paper)
    .navigationTitle("Settings")
    #if os(iOS)
    .navigationBarTitleDisplayMode(.inline)
    #endif
    .modifier(MobileClose(label: "Close Settings", action: done))
    .task {
      if !gallery {
        do {
          let provider = core.keyProvider
          key = try await provider.existingKey()?.authorizedKey ?? ""
          keyMissing = key.isEmpty
        } catch {
          self.error = error.localizedDescription
        }
      }
    }
  }
  private var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—" }
  private var build: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "—" }

  private func section<Rows: View>(_ title: String, @ViewBuilder rows: () -> Rows) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(HouseColor.muted)
        .padding(.horizontal, 4).accessibilityAddTraits(.isHeader)
      VStack(alignment: .leading, spacing: 0, content: rows)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, MobileMetrics.inset).mobileCard()
    }
  }

  private func storage(_ host: Profile) -> some View {
    let layout = type >= .xxLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
                                  : AnyLayout(HStackLayout(spacing: 12))
    return layout {
      VStack(alignment: .leading, spacing: 3) {
        Text(host.host).lineLimit(2).truncationMode(.middle)
        Text(ByteCountFormatter.string(fromByteCount: Int64(sizes[host.id] ?? 0), countStyle: .file))
          .secondaryText()
      }.frame(maxWidth: .infinity, alignment: .leading)
      Button {
        Task {
          do {
            try await core.cache.clear(host.id)
            sizes[host.id] = await core.cache.size(host.id)
          } catch { self.error = error.localizedDescription }
        }
      } label: { Text("Clear").mobileControlTarget() }
        .accessibilityLabel("Clear cache for \(host.host)")
    }
    .padding(.vertical, 8)
    .task { sizes[host.id] = await core.cache.size(host.id) }
  }

  private func aboutLink(_ title: String, _ address: String) -> some View {
    Link(destination: URL(string: address)!) {
      HStack {
        Text(title)
        Spacer()
        Glyph("arrow.up.right").font(.subheadline).foregroundStyle(HouseColor.muted)
      }.frame(minHeight: MobileMetrics.row).contentShape(Rectangle())
    }
  }

  private func title(_ realm: String) -> String {
    profiles.value.hosts.first { $0.realm == realm }?.host ?? realm
  }
}

struct HostPluginSettings: View {
  let core: MobileComposition
  @ObservedObject var profiles: PreferenceStore<Preferences>
  let plugin: PluginDescriptor
  @State private var error = ""
  var body: some View {
    ForEach(profiles.value.hosts) { host in
      if core.composer.isChosenPerHost(plugin)
        && !core.composer.graph.nodes.contains(where: { $0.id == host.realm })
      {
        Picker(
          host.host,
          selection: Binding(
            get: { core.composer.hostChoice(for: plugin, in: host.realm) },
            set: { choice in
              Task { await core.composer.setHostChoice(choice, for: plugin, in: host.realm) }
            })
        ) {
          ForEach(PluginHostChoice.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) }
        }
      }
      // The destinations a host allows belong to the plugin placed for it that opens other machines.
      if core.declarations(for: host).declaring(MobileDeclarations.ReachesOtherMachines.self, true) == plugin,
        let destinations = profiles.value.destinations?[host.id],
        !destinations.isEmpty
      {
        Text("Allowed destinations · " + host.host).font(.headline)
        ForEach(
          destinations.sorted { $0.label < $1.label },
          id: \.self
        ) { endpoint in
          HStack {
            Text(endpoint.label)
            Spacer()
            Button {
              do { try profiles.update { _ = $0.destinations?[host.id]?.remove(endpoint) } } catch {
                self.error = error.localizedDescription
              }
            } label: { Text("Remove").mobileControlTarget() }
          }
        }
      }
    }
    if !error.isEmpty { Text(error) }
  }
}

private struct DemoApprovalScreens: View {
  let profile: Profile
  @State private var prompt: ServicePrompt?
  var body: some View {
    VStack(alignment: .leading, spacing: 20) {
      Button("Destination approval") { prompt = .destination(.init(name: "dashboard", port: 6006)) }
      Button("Certificate approval") {
        prompt = .certificate(
          .init(name: profile.privateName, port: 8443),
          .init(subject: "Demo service", fingerprint: DemoHost.certificateFingerprint),
          previous: nil)
      }
    }.frame(maxWidth: .infinity, maxHeight: .infinity)
      .bottomPanel(shown: prompt != nil, fraction: 0.65) {
        if let prompt {
          ApprovalSheet(prompt: prompt, host: profile.host) { _ in self.prompt = nil }
        }
      }
  }
}
