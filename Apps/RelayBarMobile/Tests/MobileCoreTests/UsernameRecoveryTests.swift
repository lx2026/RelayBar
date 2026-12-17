import Combine
import Composition
import Foundation
import Testing

@testable import MobileCore

@Test func usernamesAndCustomPorts() throws {
  for name in ["", "a b", "user@server", "user:22", "a/b", "a\nb", "a\0b"] {
    #expect(!HostEndpoint.validUsername(name))
  }
  for name in ["alex", "dev_ops", "a.b-2", "me+work"] {
    #expect(HostEndpoint.validUsername(name))
  }
  #expect(throws: (any Error).self) { try HostEndpoint("alex:pass@studio") }
  let endpoint = try HostEndpoint("ssh -p 2222 alex@studio")
  #expect(endpoint.address == "studio:2222")
  #expect(endpoint.matches(Profile(host: "STUDIO", account: "alex", port: 2222)))
  #expect(!endpoint.matches(Profile(host: "studio", account: "alex")))
}

@Test(.timeLimit(.minutes(1))) @MainActor func failedLoginDraftNeverBecomesASavedHost() async throws {
  let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: folder) }
  let demo = try DemoHost()
  let scene = UUID()
  let core = try MobileComposition(
    directory: folder, cache: folder.appending(path: "cache"), plugins: MobileComposition.plugins, keys: DemoKeys()
  ) { profile, auth, _ in demo.checking(auth, accept: profile.account == "reader") }
  let known = try await demo.install(in: core)
  let before = core.profiles.value
  let pins = core.trust.value
  var wrong = Profile(host: "studio", account: "typo", port: 2222)
  let port = core.runtime.port(AuthenticationPort.self, realm: wrong.realm)
  core.demand.show(wrong.id, in: scene, draft: wrong)
  await core.runtime.settled()
  let auth = try #require(port.value)
  for await prompt in auth.$prompt.values where prompt != nil { break }
  try auth.pinForNewMethod()
  wrong.method = .password
  core.demand.show(wrong.id, in: scene, draft: wrong)
  await core.runtime.settled()
  let refused = try #require(port.value)
  #expect(refused !== auth)
  for await state in refused.$state.values { if case .failed = state { break } }
  #expect(core.trust.value == pins)
  #expect(core.profiles.value == before)
  #expect(refused.pinned == DemoHost.identity)
  try core.retry(wrong.id)
  await core.runtime.settled()
  let retry = try #require(port.value)
  #expect(retry !== refused)
  for await state in retry.$state.values { if case .failed = state { break } }
  core.demand.show(nil, in: scene)
  await core.runtime.settled()
  #expect(core.demand.draft(for: wrong.id) == nil)
  #expect(core.profiles.value.lastHost == known.id)
  #expect(core.profiles.value == before)
  #expect(core.trust.value == pins)

  let corrected = Profile(host: "studio", account: "reader", port: 2222)
  let next = core.runtime.port(AuthenticationPort.self, realm: corrected.realm)
  core.demand.show(corrected.id, in: scene, draft: corrected)
  await core.runtime.settled()
  let login = try #require(next.value)
  for await prompt in login.$prompt.values where prompt != nil { break }
  try login.trust()
  for await state in login.$state.values where state == .connected { break }
  #expect(core.profiles.value.hosts == [known, corrected])
  #expect(core.profiles.value.lastHost == corrected.id)
  #expect(core.profiles.value.history == before.history)
  #expect(core.trust.value[corrected.id.uuidString] == DemoHost.identity)
  #expect(core.trust.value[wrong.id.uuidString] == nil)
  #expect(core.demand.draft(for: corrected.id) == nil)
  await core.runtime.shutdown()
  let readBack = PreferenceStore(url: folder.appending(path: "preferences.json"), initial: Preferences())
  try readBack.load()
  #expect(readBack.value.hosts == [known, corrected])
}

@Test @MainActor func correctionDoesNotOverwriteAnotherAccountOrShareItsData() async throws {
  let old = Profile(host: "studio", account: "typo")
  let new = Profile(host: "studio", account: "reader")
  let pins = PreferenceStore<[String: Identity]>(url: nil, initial: [old.id.uuidString: DemoHost.identity])
  let profiles = PreferenceStore(url: nil, initial: Preferences())
  try pins.load()
  try profiles.load()
  try profiles.update {
    $0.hosts = [old]
    $0.homeFolders = [old.id: "/home/first"]
    $0.open(ServiceAddress(port: 6006), host: old.id)
  }
  let auth = SignIn(new, pins, profiles: { profiles.value.hosts }, draft: LoginDraft(new))
  #expect(await auth.verify(DemoHost.identity))
  #expect(pins.value[new.id.uuidString] == nil)
  try auth.saveIfNew(in: profiles)
  #expect(profiles.value.hosts == [old, new])
  #expect(profiles.value.homeFolders == [old.id: "/home/first"])
  #expect(profiles.value.serviceTabs?[new.id] == nil)
  #expect(profiles.value.serviceTabs?[old.id]?.count == 1)

  let other = Profile(host: "STUDIO", account: "reader")
  let concurrent = SignIn(other, pins, profiles: { profiles.value.hosts }, draft: LoginDraft(other))
  #expect(await concurrent.verify(DemoHost.identity))
  #expect(throws: (any Error).self) { try concurrent.saveIfNew(in: profiles) }
  #expect(pins.value[other.id.uuidString] == nil)
  #expect(profiles.value.hosts == [old, new])
}

@Test func folderInHostAddressIsOnlyAnInitialLocation() throws {
  let target = try HostEndpoint("  alex@studio:2222:/Shared Files/a@b:c  ")
  #expect(target.account == "alex" && target.address == "studio:2222")
  #expect(target.folder == "/Shared Files/a@b:c")
  let host = Profile(host: "studio", account: "alex", port: 2222)
  #expect(target.matches(host))
  #expect(HostEndpoint(host, folder: target.folder).folder == target.folder)
  #expect(HostEndpoint(host).folder == nil)
  #expect(try HostEndpoint("studio:/").folder == "/")
  #expect(try HostEndpoint("ssh -p 2222 alex@studio").folder == nil)
  for invalid in ["https://studio", "alice@:/tmp", "studio/home", "studio:/tmp\nother", "ssh studio:/tmp"] {
    #expect(throws: (any Error).self) { try HostEndpoint(invalid) }
  }
}
