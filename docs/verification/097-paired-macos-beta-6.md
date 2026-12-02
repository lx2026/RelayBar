# Paired macOS Beta 6

Published on 2026-12-01 from `e5979d8c24340fe1b85da10095dd58eb4426b92d`. Each annotated Git tag resolves to that source commit.

| Public prerelease | Requirements | Archive bytes | SHA-256 |
| --- | --- | ---: | --- |
| [Frame 2.0.0 (34)](https://github.com/lx2026/RelayBar/releases/tag/frame-v2.0.0-beta.6) | Apple silicon, macOS 14+ | 5,174,558 | `8a025efd8ef761c4f481ef911751de82a2fff0e44ad7947b518f4c99a6688f1b` |
| [RelayBar 2.0.0 (35)](https://github.com/lx2026/RelayBar/releases/tag/v2.0.0-beta.6) | Apple silicon or Intel, macOS 13+ | 6,016,201 | `468e0692b12b6d9370423c4147e46c2bc4a03cdcd35a4ecab409313c4cf02b26` |

The full repository suite passed with warnings as errors. Frame ran 322 tests with 10 optional skips. RelayBar ran 480 with 38 optional skips. The mobile WebKit fixture passed 11 checks. A separate live run passed all seven OpenSSH tests and removed the disposable server and keys. Parity reported 36 of 36 cases with zero ledger rows to fix.

The maintainer checked the installed pair, Frame build 33 and RelayBar build 34, and approved publication. The distribution builds increment the build numbers. The release notes describe the large library’s first text search at 2.57–2.59 seconds against a 2.50-second target. [Performance evidence](096-large-libraries.md)

Apple accepted notarization submissions `94e34ad3-9bdf-427f-9a92-14c219625759` for Frame and `16ae1eaf-9da4-4c68-b541-9f4547df5cf5` for RelayBar. Each stapled ZIP was extracted and checked for Developer ID team, strict signatures, expected entitlements, renderer resources, notarization ticket and Gatekeeper acceptance. The extracted executables matched the dSYMs for all shipped architectures.

Frame was published and downloaded anonymously before RelayBar was published. Both public downloads matched their verified ZIPs byte for byte and passed the same extraction checks. GitHub listed both as prereleases and identified RelayBar 1.6.0 as latest stable.
