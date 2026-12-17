import Foundation
import ServerViewers
import Testing
@testable import MobileCore

@MainActor
@Test func savedVNCLoginsAreScopedToTheTrustedConnection() throws {
  var items: [String: Data] = [:]
  var current = true
  let key = Identity(algorithm: "test", fingerprint: "original")
  let host = Profile(host: "workstation.invalid", account: "reader")
  let classic = ScreenAccount(username: nil)
  let mac = ScreenAccount(username: "local-account")
  func store(_ profile: Profile, identity: Identity) -> VNCLogins {
    VNCLogins(scope: .init(profile, identity: identity), isCurrent: { current },
              read: { items[$0] }, write: { items[$1] = $0 }, remove: { items[$0] = nil })
  }
  let logins = store(host, identity: key)
  try logins.login(at: 5900).save("first", for: classic)
  try logins.login(at: 5901).save("second", for: classic)
  try logins.login(at: 5900).save("mac", for: mac)
  #expect(items.count == 1)
  #expect(items[host.id.uuidString] == nil)
  let reopened = store(host, identity: key)
  #expect(try reopened.savedLogins().map(\.port) == [5900, 5901, 5900])
  #expect(try reopened.login(at: 5901).password(for: classic) == "second")
  #expect(try reopened.login(at: 5900).password(for: mac) == "mac")
  #expect(try reopened.login(at: 5900).password(for: classic) == "first")
  #expect(throws: CancellationError.self) { try reopened.login(at: 5901).password(for: mac) }
  #expect(throws: CancellationError.self) { try reopened.login(at: 5902).password(for: classic) }
  #expect(throws: CancellationError.self) {
    try reopened.login(at: 5900).password(for: ScreenAccount(username: "another"))
  }
  for change in 0..<5 {
    var other = host
    var identity = key
    switch change {
    case 0: other.host = "other.invalid"
    case 1: other.account = "another"
    case 2: other.port = 2222
    case 3: other.id = UUID()
    default: identity = Identity(algorithm: "test", fingerprint: "new")
    }
    let different = store(other, identity: identity)
    #expect(try different.savedLogins().isEmpty)
    #expect(throws: CancellationError.self) { try different.login(at: 5900).password(for: mac) }
    #expect(throws: CancellationError.self) { try different.login(at: 5900).password(for: classic) }
  }
  try reopened.login(at: 5900).save("new", for: classic)
  #expect(try logins.login(at: 5900).password(for: classic) == "new")
  try logins.login(at: 5900).forget(macUser: false)
  #expect(try reopened.login(at: 5900).password(for: mac) == "mac")
  try logins.login(at: 5900).forget(macUser: true)
  #expect(try reopened.savedLogins().map(\.port) == [5901])
  try logins.rememberPort(5901)
  #expect(try reopened.login(at: 5901).password(for: classic) == "second")
  let before = items
  current = false
  #expect(throws: CancellationError.self) { try reopened.login(at: 5901).password(for: classic) }
  #expect(throws: CancellationError.self) { try reopened.login(at: 5901).save("stale", for: mac) }
  #expect(throws: CancellationError.self) { try reopened.login(at: 5901).forget(macUser: false) }
  #expect(items == before)
  current = true
  try reopened.login(at: 5901).forget(macUser: false)
  #expect(items.isEmpty)
}

@MainActor
@Test func oldVNCEntriesStayClassicAndMacSecretsAreInvisibleToLegacyReaders() throws {
  struct OldLogin: Codable { let port: UInt16; let password: String? }
  struct OldRecord: Codable { let scope: VNCLogins.Scope; let logins: [OldLogin] }
  let scope = VNCLogins.Scope(Profile(host: "studio", account: "ssh"),
                              identity: Identity(algorithm: "test", fingerprint: "original"))
  let old = OldRecord(scope: scope, logins: [OldLogin(port: 5900, password: "classic"),
                                            OldLogin(port: 5902, password: nil)])
  var item: Data? = try JSONEncoder().encode(old)
  let store = VNCLogins(scope: scope, isCurrent: { true }, read: { _ in item },
                        write: { data, _ in item = data }, remove: { _ in item = nil })
  let port = store.login(at: 5900)
  let mac = ScreenAccount(username: "alex")
  #expect(try port.savedAccount(macUser: true) == nil)
  #expect(try port.password(for: ScreenAccount(username: nil)) == "classic")
  #expect(try store.savedLogins().last?.hasPassword == false)
  try port.save("mac-secret", for: mac)
  let legacy = try JSONDecoder().decode(OldRecord.self, from: #require(item))
  #expect(legacy.logins.compactMap(\.password) == ["classic"])
  try port.forget(macUser: true)
  #expect(try port.password(for: ScreenAccount(username: nil)) == "classic")
  try port.forget(macUser: false)
  try store.login(at: 5902).forget(macUser: false)
  #expect(item == nil)
}
