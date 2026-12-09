#if os(macOS)
  import Foundation
  import OpenSSHTestServer
  import MarkdownRendering
  import PreviewSupport
  import RelayTransport
  import Testing
  @testable import MobileCore
  @testable import MobileUI

  private struct ParitySigner: SSHSigner {
    let key: SigningKey
    func signingKey() async throws -> SigningKey { key }
  }

  /// What Task 109 gave RelayBar's file window and Task 117 gives the mobile app on iPhone and iPad, against the
  /// repository's loopback SSH fixture.
  @MainActor struct RemoteFilesParityTests {
    /// A session to the fixture with its folder resolved as the host reports it.
    private func connect(port: UInt16, key: SigningKey, folder: URL) async throws -> (any RangeFiles, String) {
      var configuration = SessionConfiguration(
        host: "127.0.0.1", port: port, username: NSUserName()
      ) { _ in true }
      configuration.signer = ParitySigner(key: key)
      let session = SSHSession(configuration)
      _ = try await session.resume()
      let files = RemoteAdapter(session: session)
      return (files, try await files.resolve(folder.path))
    }

    // Item 1: a link the reader will not open shows a short notice saying so, in RelayBar's words.
    @Test func aLinkTheReaderWillNotOpenSaysWhy() async throws {
      let page = URL(string: "relay-document://origin/home/notes/report.md")!
      func link(_ text: String) -> ReaderLink {
        ReaderLink.classify(URL(string: text, relativeTo: page)!.absoluteURL, page: page, token: "token")
      }
      #expect(link("#setup") == .anchor("setup"))
      #expect(link("other.md") == .file("/home/notes/other.md"))
      #expect(link("../plan.md") == .file("/home/plan.md"))
      #expect(link("https://example.invalid/a") == .external(URL(string: "https://example.invalid/a")!))
      #expect(link("mailto:someone@example.invalid") == .external(URL(string: "mailto:someone@example.invalid")!))
      #expect(link("relay-document://elsewhere/home/notes/other.md")
        == .refused("Link Not Opened: RelayBar only opens absolute HTTP, HTTPS, and email links."))
      #expect(link("ftp://example.invalid/file")
        == .refused("Link Not Opened: RelayBar only opens absolute HTTP, HTTPS, and email links."))
      let wiki = MarkdownRenderer.page("See [[Other Note]].", options: .init(referenceToken: "token")).html
      let href = try #require(wiki.components(separatedBy: "href=\"").dropFirst().first?.split(separator: "\"").first)
      #expect(link(String(href)) == .refused("Wiki Link Not Opened: “Other Note”"))

      let peer = try OpenSSHFixture(forwarding: false)
      defer { peer.cleanup() }
      try await peer.start()
      let (files, root) = try await connect(port: peer.port, key: SigningKey(peer.signingKey), folder: peer.folder)
      let fm = FileManager.default
      try Data("# Report".utf8).write(to: peer.folder.appending(path: "report.md"))
      try Data("# Other".utf8).write(to: peer.folder.appending(path: "other.md"))
      try fm.createDirectory(at: peer.folder.appending(path: "sub/.relaybar"), withIntermediateDirectories: true)
      try Data("{}".utf8).write(to: peer.folder.appending(path: "sub/.relaybar/x.json"))
      let report = root + "/report.md"
      #expect(await ReaderLink.open(root + "/other.md", from: report, files: files) == .file(root + "/other.md"))
      #expect(await ReaderLink.open(root + "/missing.md", from: report, files: files)
        == .refused("Link Not Opened: “missing.md”"))
      #expect(await ReaderLink.open(root + "/sub", from: report, files: files) == .refused("Link Not Opened: “sub”"),
        "A folder is not opened from a link, as in RelayBar")
      #expect(await ReaderLink.open(root + "/sub/.relaybar/x.json", from: report, files: files)
        == .refused("Link Not Opened: “sub/.relaybar/x.json”"), "The reader's own folder is never opened")
    }

    // Item 2: a video being downloaded shows its percentage and bytes, and can be cancelled.
    @Test func aVideoBeingDownloadedSaysHowFarAndCanBeCancelled() async throws {
      let peer = try OpenSSHFixture(forwarding: false)
      defer { peer.cleanup() }
      try await peer.start()
      let (files, root) = try await connect(port: peer.port, key: SigningKey(peer.signingKey), folder: peer.folder)
      let size = 3 * MediaDownload.step + 4_096
      let bytes = Data((0..<size).map { UInt8($0 % 251) })
      try bytes.write(to: peer.folder.appending(path: "take.mp4"))
      let path = root + "/take.mp4"
      let source = try MediaSource(path: path, stamp: try await files.stat(path), files: files)
      let out = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
      try FileManager.default.createDirectory(at: out, withIntermediateDirectories: false)
      defer { try? FileManager.default.removeItem(at: out) }

      var lines: [String] = []
      let whole = out.appending(path: "take.mp4")
      try await MediaDownload.copy(source, to: whole) { lines.append(TransferProgress.describe($0, of: source.size)) }
      #expect(try Data(contentsOf: whole) == bytes)
      #expect(lines == ["33% · 1 MB of 3.1 MB", "66% · 2.1 MB of 3.1 MB", "99% · 3.1 MB of 3.1 MB",
                        "99% · 3.1 MB of 3.1 MB"])

      // Cancel after the first step: the copy stops and leaves nothing behind.
      let partial = out.appending(path: "partial.mp4")
      var steps = 0
      let started = AsyncStream<Void>.makeStream()
      let copy = Task {
        try await MediaDownload.copy(source, to: partial) { _ in
          steps += 1
          started.continuation.yield()
        }
      }
      for await _ in started.stream { break }
      copy.cancel()
      await #expect(throws: CancellationError.self) { try await copy.value }
      #expect(steps < 4)
      #expect(!FileManager.default.fileExists(atPath: partial.path))
    }

    // Item 3: a folder that fails offers Retry, Unpin for one of the host's Places, and Dismiss back to what was
    // shown before.
    @Test func aFolderThatFailsOffersRetryUnpinAndDismiss() async throws {
      // Unpin among them is read from the registry by `aFolderThatFailsOffersUnpinOnlyWhilePinned`.
      #expect(FolderScreen.failureActions([]) == ["Retry", "Dismiss"])
      #expect(RemoteFolderFailure.title == "Remote folder unavailable")

      let peer = try OpenSSHFixture(forwarding: false)
      defer { peer.cleanup() }
      try await peer.start()
      let (files, root) = try await connect(port: peer.port, key: SigningKey(peer.signingKey), folder: peer.folder)
      let gone = root + "/later"
      do {
        _ = try await files.listing(gone)
        Issue.record("A missing folder listed")
      } catch {
        #expect(HostFileReason.describe(error) == "No such file or folder.")
      }
      // Retry lists it once it is there.
      try FileManager.default.createDirectory(
        at: peer.folder.appending(path: "later"), withIntermediateDirectories: false)
      try Data().write(to: peer.folder.appending(path: "later/a.md"))
      #expect(try await files.listing(gone).rows.map(\.name) == ["a.md"])

      // Unpin takes it out of the host's Places.
      let host = UUID()
      var preferences = Preferences()
      preferences.togglePin(.init(path: gone, directory: true), host: host)
      #expect(preferences.places(for: host).map(\.path).contains(gone))
      preferences.togglePin(.init(path: gone, directory: true), host: host)
      #expect(!preferences.places(for: host).map(\.path).contains(gone))

      // Dismiss: the iPad goes back to the folder shown before, or to Start.
      var pad = PadSelection()
      pad.select(.folder(root), beside: false)
      pad.select(.folder(gone), beside: false)
      pad.back()
      #expect(pad.primary == .folder(root))
      pad.back()
      #expect(pad.primary == nil)
    }

    // Item 4: Go to with a file's path opens its folder with the file on show; a path that fails says why.
    @Test func goToAFilesPathOpensItsFolderWithTheFileOnShow() async throws {
      let peer = try OpenSSHFixture(forwarding: false)
      defer { peer.cleanup() }
      try await peer.start()
      let (files, root) = try await connect(port: peer.port, key: SigningKey(peer.signingKey), folder: peer.folder)
      try FileManager.default.createDirectory(
        at: peer.folder.appending(path: "notes"), withIntermediateDirectories: false)
      try Data("# Plan".utf8).write(to: peer.folder.appending(path: "notes/plan.md"))
      let folder = root + "/notes", file = folder + "/plan.md"

      let opening = try await PathOpening.open(file, files: files)
      #expect(opening == .file(folder: folder, path: file))
      #expect(try await PathOpening.open(folder, files: files) == .folder(folder))
      do {
        _ = try await PathOpening.open(root + "/notes/missing.md", files: files)
        Issue.record("A missing path opened")
      } catch {
        #expect(error.localizedDescription == "No such file or folder.")
      }

      // iPhone: the folder, then the file over it; a folder already on show is not opened twice.
      let document = Route.document(file)
      #expect(HostWorkspace.stack([], opening: opening, file: document) == [.folder(folder), document])
      #expect(HostWorkspace.stack([.folder(folder)], opening: opening, file: document) == [.folder(folder), document])
      #expect(HostWorkspace.stack([], opening: .folder(folder), file: document) == [.folder(folder)])

      // iPad: the file on show, with its folder the page Back returns to.
      var pad = PadSelection()
      pad.open(opening, file: document)
      #expect(pad.primary == document)
      pad.back()
      #expect(pad.primary == .folder(folder))
      var shown = PadSelection()
      shown.select(.folder(folder), beside: false)
      shown.open(opening, file: document)
      #expect(shown.previous.filter { $0 == .folder(folder) }.count == 1)
    }
  }
#endif
