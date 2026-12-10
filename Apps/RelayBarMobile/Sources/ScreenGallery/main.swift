#if os(macOS)
  import Foundation
  import MobileGallery

  do {
    try await MobileGallery.write(
      to: URL(
        fileURLWithPath: CommandLine.arguments.dropFirst().first ?? ".build/screens",
        isDirectory: true), only: Set(CommandLine.arguments.dropFirst(2)))
  } catch {
    FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
    exit(EXIT_FAILURE)
  }
#endif
