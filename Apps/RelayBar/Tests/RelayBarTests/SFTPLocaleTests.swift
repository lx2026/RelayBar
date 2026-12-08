import Foundation
import XCTest
@testable import RelayBar

/// A RelayBar opened from the Dock or Finder has no LANG or LC_* in its environment. OpenSSH's sftp then prints every
/// byte of a name outside ASCII as an octal escape, so the sftp child is given a UTF-8 character type of its own.
final class SFTPLocaleTests: XCTestCase {
    func testOnlyAnEnvironmentWithoutAUTF8CharacterTypeIsChanged() throws {
        let dock = ["PATH": "/usr/bin:/bin", "HOME": "/var/empty", "SSH_AUTH_SOCK": "/tmp/agent"]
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

    /// The `LC_CTYPE` given to `sftp` reaches the host through `SendEnv LC_*`; bash on a host without that locale warns,
    /// and the warning ends in "No such file or directory" (review of item 10). The classifiers are given the diagnostics
    /// as the service reads them, and must give what they give without the warning.
    func testAShellLocaleWarningLeavesEveryClassificationAsItWas() {
        let warnings = [
            "bash: warning: setlocale: LC_CTYPE: cannot change locale (C.UTF-8): No such file or directory",
            "-bash: warning: setlocale: LC_ALL: cannot change locale (en_US.UTF-8)",
            "/bin/bash: line 1: warning: setlocale: LANG: cannot change locale (C.UTF-8): No such file or directory\r",
        ]
        let failures = [
            "ssh: connect to host example.invalid port 22: Operation timed out\r\nConnection closed",
            "client_loop: send disconnect: Broken pipe\nConnection closed",
            "File \"/srv/notes/gone.md\" not found.",
            "remote rm \"/srv/notes/locked.md\": Permission denied",
            "Couldn't stat remote file: No such file or directory",
        ]
        for warning in warnings {
            for failure in failures {
                for raw in [warning + "\n" + failure, failure + "\n" + warning, warning + "\r\n" + failure] {
                    let read = SFTPRemoteFileService.withoutLocaleWarnings(raw)
                    XCTAssertEqual(SFTPRemoteFileService.friendlyMessage(from: read),
                                   SFTPRemoteFileService.friendlyMessage(from: failure), raw)
                    XCTAssertEqual(SFTPRemoteFileService.isExplicitDeleteRejection(read),
                                   SFTPRemoteFileService.isExplicitDeleteRejection(failure), raw)
                    XCTAssertEqual(ReaderRemoteHelper.lacksPython(status: 1, diagnostics: read),
                                   ReaderRemoteHelper.lacksPython(status: 1, diagnostics: failure), raw)
                }
            }
            // The warning alone: a delete that failed for another reason stays "outcome unknown".
            let read = SFTPRemoteFileService.withoutLocaleWarnings(warning)
            XCTAssertFalse(SFTPRemoteFileService.isExplicitDeleteRejection(read), warning)
            XCTAssertEqual(SFTPRemoteFileService.friendlyMessage(from: read), "The remote operation failed.")
        }
        // Without the filter, the warning outranked a timeout and a lost connection and made any delete a rejection.
        XCTAssertEqual(SFTPRemoteFileService.friendlyMessage(from: warnings[0] + "\n" + failures[0]), "The remote path wasn’t found.")
        XCTAssertTrue(SFTPRemoteFileService.isExplicitDeleteRejection(warnings[0]))
    }

    func testOnlyBashLocaleWarningsAreRemoved() {
        let kept = [
            "zsh: warning: setlocale: LC_CTYPE: cannot change locale (C.UTF-8): No such file or directory",
            "bash: warning: setlocale: PATH: cannot change locale (C.UTF-8): No such file or directory",
            "bash: warning: setlocale: LC_CTYPE: cannot change locale",
            "bash: warning: something else: No such file or directory",
            "rm /srv/bash: warning: setlocale: LC_CTYPE: cannot change locale (x): No such file or directory",
            "Couldn't stat remote file: No such file or directory",
            "sftp> rm \"/srv/notes/x.md\"",
            "",
        ]
        for line in kept {
            XCTAssertEqual(SFTPRemoteFileService.withoutLocaleWarnings(line), line)
        }
        XCTAssertEqual(SFTPRemoteFileService.withoutLocaleWarnings(kept.joined(separator: "\n")), kept.joined(separator: "\n"))
    }
}

