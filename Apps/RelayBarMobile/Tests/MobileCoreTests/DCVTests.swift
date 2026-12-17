import Foundation
import Testing
@testable import MobileCore

@Test func dcvAddressesStayHTTPSAndKeepOnlyReusableSessionIDs() throws {
  let client = DCVClient()
  for (input, output) in [
    ("STUDIO", "https://studio:8443/"),
    ("dcv://studio:9999#work", "https://studio:9999/#work"),
    ("[::1]:8444", "https://[::1]:8444/"),
    ("https://desktop.invalid", "https://desktop.invalid/"),
    ("https://desk.invalid/team/client/#session-1", "https://desk.invalid/team/client/#session-1")
  ] {
    #expect(client.address(input)?.absoluteString == output)
    #expect(client.address(output)?.absoluteString == output)
  }
  for bad in ["", "http://studio", "ftp://desk", "https://user:password@studio", "foo@desk",
              "https://desk/?authToken=oops", "desk#session?token", "desk#../secret", "desk:%38",
              "desk:", "desk:0", "desk:+2", "desk:65536", "desk:99999999999999999999999",
              "https://desk/../private", "desk//evil", "desk\\host", "desk/%2e%2e/", "999.999.1.1",
              "host\nsecond", "desk#token=abc", "bad..domain", "desk:5901#文"] {
    #expect(client.address(bad) == nil, "accepted \(bad)")
    #expect(DCVBookmark(client: client, address: bad, name: "") == nil)
  }
  let ssh = try #require(client.onHost(port: "8443", session: "work"))
  #expect(ssh == ServiceAddress(port: 8443, path: "/#work", scheme: "https"))
  #expect(ssh.destination == nil)
  #expect(client.onHost(port: "443", session: "a?authToken=x") == nil)
  #expect(client.onHost(port: "0", session: "") == nil)
}

@Test func dcvBookmarksAreIndependentOfSSHHosts() throws {
  let client = DCVClient()
  let first = try #require(DCVBookmark(client: client, address: "desk", name: "First"))
  let edited = try #require(DCVBookmark(client: client, address: "desk#work", name: " New "))
  var prefs = Preferences()
  prefs.saveDesktop(first, replacing: nil)
  prefs.saveDesktop(edited, replacing: first.id)
  prefs.saveDesktop(edited, replacing: nil)
  let restored = try JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(prefs))
  #expect(restored.dcvDesktops == [edited])
  #expect(restored.dcvDesktops?.first?.name == "New")
  #expect(restored.hosts.isEmpty && restored.lastHost == nil)
}
