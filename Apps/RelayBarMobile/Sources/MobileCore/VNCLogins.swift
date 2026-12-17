import Foundation
import ServerViewers

/// One device-only Keychain item per SSH profile. Keep the list and secrets
/// together so that forgetting a profile requires no separate port index.
@MainActor
struct VNCLogins: VNCLoginStore {
  struct Scope: Codable, Equatable {
    let id: UUID
    let host: String
    let account: String
    let sshPort: UInt16
    let identity: Identity

    init(_ profile: Profile, identity: Identity) {
      id = profile.id
      host = profile.host
      account = profile.account
      sshPort = profile.port
      self.identity = identity
    }
  }

  // Older records only had port and password. Keep the Mac secret nested so
  // even an older reader can never interpret it as a classic VNC password.
  private struct Login: Codable {
    struct Mac: Codable {
      let username: String
      let password: String
    }
    let port: UInt16
    let password: String?
    let mac: Mac?

    var account: ScreenAccount { ScreenAccount(username: mac?.username) }
    var secret: String? { mac?.password ?? password }
  }

  private struct Record: Codable {
    let scope: Scope
    var logins: [Login]
  }

  let scope: Scope
  let isCurrent: @MainActor () -> Bool
  var read: (String) throws -> Data? = Keychain.read
  var write: (Data, String) throws -> Void = Keychain.save
  var remove: (String) throws -> Void = Keychain.remove

  static func key(_ id: UUID) -> String { "vnc.v1." + id.uuidString }
  private var key: String { Self.key(scope.id) }

  private func logins() throws -> [Login] {
    guard isCurrent() else { throw CancellationError() }
    guard let data = try read(key) else { return [] }
    let record = try JSONDecoder().decode(Record.self, from: data)
    return record.scope == scope ? record.logins : []
  }

  func savedLogins() throws -> [SavedScreenLogin] {
    try logins().map { SavedScreenLogin(port: $0.port, account: $0.account, hasPassword: $0.secret != nil) }
  }

  func login(at port: UInt16) -> any ScreenLoginStore { Port(store: self, port: port) }

  func rememberPort(_ port: UInt16) throws {
    // A server may have stopped requiring authentication. Do not overwrite its saved password.
    guard try !logins().contains(where: { $0.port == port && $0.mac == nil }) else { return }
    try update(port: port, macUser: false, with: Login(port: port, password: nil, mac: nil))
  }

  private func update(port: UInt16, macUser: Bool, with replacement: Login?) throws {
    var entries = try logins()
    entries.removeAll { $0.port == port && $0.account.macUser == macUser }
    if let replacement { entries.insert(replacement, at: 0) }
    if entries.isEmpty { try remove(key) }
    else { try write(JSONEncoder().encode(Record(scope: scope, logins: entries)), key) }
  }

  @MainActor private struct Port: ScreenLoginStore {
    let store: VNCLogins
    let port: UInt16

    func savedAccount(macUser: Bool) throws -> ScreenAccount? {
      try store.logins().first { $0.port == port && $0.account.macUser == macUser && $0.secret != nil }?.account
    }

    func password(for account: ScreenAccount) throws -> String {
      guard let secret = try store.logins().first(where: { $0.port == port && $0.account == account })?.secret
      else { throw CancellationError() }
      return secret
    }

    func save(_ password: String, for account: ScreenAccount) throws {
      let mac = account.username.map { Login.Mac(username: $0, password: password) }
      try store.update(port: port, macUser: account.macUser,
                       with: Login(port: port, password: mac == nil ? password : nil, mac: mac))
    }

    func forget(macUser: Bool) throws {
      try store.update(port: port, macUser: macUser, with: nil)
    }
  }
}

extension MobileComposition {
  package func vncLogins(for profile: Profile) -> (any VNCLoginStore)? {
    guard let identity = trust.value[profile.id.uuidString] else { return nil }
    let scope = VNCLogins.Scope(profile, identity: identity)
    return VNCLogins(scope: scope) { [weak self] in
      guard let self, let current = profiles.value.hosts.first(where: { $0.id == profile.id }),
        let pinned = trust.value[profile.id.uuidString] else { return false }
      return scope == VNCLogins.Scope(current, identity: pinned)
    }
  }
}
