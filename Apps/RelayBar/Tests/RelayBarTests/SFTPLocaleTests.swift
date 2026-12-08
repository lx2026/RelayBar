import Foundation
import XCTest
@testable import RelayBar

/// A RelayBar opened from the Dock or Finder has no LANG or LC_* in its environment. OpenSSH's sftp then prints every
/// byte of a name outside ASCII as an octal escape, so the sftp child is given a UTF-8 character type of its own.
final class SFTPLocaleTests: XCTestCase {
    func testOnlyAnEnvironmentWithoutAUTF8CharacterTypeIsChanged() throws {
        let dock = ["PATH": "/usr/bin:/bin", "HOME": "/Users/someone", "SSH_AUTH_SOCK": "/tmp/agent"]
        let given = try XCTUnwrap(SFTPRemoteFileService.sftpEnvironment(dock))
        XCTAssertEqual(given["LC_CTYPE"], "C.UTF-8")
        XCTAssertEqual(given.filter { $0.key != "LC_CTYPE" }, dock, "nothing else is set or taken away")
        XCTAssertNil(SFTPRemoteFileService.sftpEnvironment(dock.merging(["LANG": "en_US.UTF-8"]) { $1 }))
        XCTAssertNil(SFTPRemoteFileService.sftpEnvironment(dock.merging(["LC_CTYPE": "UTF-8"]) { $1 }))
        XCTAssertNil(SFTPRemoteFileService.sftpEnvironment(dock.merging(["LC_ALL": "de_DE.utf8"]) { $1 }))
        // A character type that is not UTF-8 is replaced; LC_ALL would override LC_CTYPE, so it is left out.
        let forced = try XCTUnwrap(SFTPRemoteFileService.sftpEnvironment(dock.merging(["LC_ALL": "C", "LANG": "en_US.UTF-8"]) { $1 }))
        XCTAssertNil(forced["LC_ALL"])
        XCTAssertEqual(forced["LC_CTYPE"], "C.UTF-8")
        XCTAssertEqual(forced["LANG"], "en_US.UTF-8")
        XCTAssertEqual(SFTPRemoteFileService.sftpEnvironment(dock.merging(["LANG": "C"]) { $1 })?["LC_CTYPE"], "C.UTF-8")
    }

    func testTheChildIsStartedWithTheEnvironmentGiven() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("SFTPLocale-\(UUID())")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let outputURL = directory.appendingPathComponent("stdout"), errorURL = directory.appendingPathComponent("stderr")
        XCTAssertTrue(FileManager.default.createFile(atPath: outputURL.path, contents: nil))
        XCTAssertTrue(FileManager.default.createFile(atPath: errorURL.path, contents: nil))
        let inputPipe = Pipe()
        let processIdentifier = try SFTPRemoteFileService.spawnProcess(
            executableURL: URL(fileURLWithPath: "/usr/bin/env"), arguments: [], inputPipe: inputPipe,
            outputURL: outputURL, errorURL: errorURL, environment: ["LC_CTYPE": "C.UTF-8", "PATH": "/usr/bin:/bin"])
        inputPipe.fileHandleForReading.closeFile()
        try inputPipe.fileHandleForWriting.close()
        var status: Int32 = 0
        while waitpid(processIdentifier, &status, 0) == -1 && errno == EINTR {}
        XCTAssertEqual(status, 0)
        let lines = Set(try String(contentsOf: outputURL, encoding: .utf8).split(separator: "\n").map(String.init))
        XCTAssertEqual(lines, ["LC_CTYPE=C.UTF-8", "PATH=/usr/bin:/bin"])
    }
}
