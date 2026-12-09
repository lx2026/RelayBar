import PreviewSupport
import SwiftUI

/// The mobile app's one seam for every effect that can put something on the screen beyond its own views or start another
/// app: the share sheet, sharing a text, Save to Files and opening a link elsewhere. Nothing else in the app calls UIKit
/// or SwiftUI for these (`ScreenEffectsTests` scans for it). In a test process each refuses, records what was asked and
/// fails the test that asked (`ScreenEffectRefusals`), so a test that reached one puts nothing on the owner's screen.
enum ScreenEffects {
  /// Opens `url` in the app that takes it, such as the browser for a link.
  @MainActor static func open(_ url: URL, with openURL: OpenURLAction) {
    guard ScreenEffectRefusals.allows("another app opening \(url.absoluteString)") else { return }
    openURL(url)
  }

  /// A view's way to open a link elsewhere: the environment's opener, used only through `open(_:with:)`.
  @MainActor struct LinkOpener: DynamicProperty {
    @Environment(\.openURL) private var openURL
    func callAsFunction(_ url: URL) { ScreenEffects.open(url, with: openURL) }
  }

  /// The share item for `text`, which offers the share sheet when the person taps it.
  @MainActor static func shareLink(_ text: String) -> some View { ShareLink(item: text) }

  /// Whether the share sheet may show `file`.
  static func presentsShareSheet(_ file: URL) -> Bool {
    ScreenEffectRefusals.allows("the share sheet for \(file.lastPathComponent)")
  }

  /// Whether Save to Files may show for `file`.
  static func presentsSaveToFiles(_ file: URL) -> Bool {
    ScreenEffectRefusals.allows("Save to Files for \(file.lastPathComponent)")
  }
}

#if os(iOS)
  extension View {
    /// Save to Files for `file`, shown while `isPresented`.
    func savingToFiles(_ isPresented: Binding<Bool>, file: URL?, name: String, failed: @escaping (Error) -> Void) -> some View {
      fileExporter(isPresented: isPresented, item: file.map(OriginalFile.init), contentTypes: [.data], defaultFilename: name) {
        if case .failure(let error) = $0 { failed(error) }
      }
    }

    /// The share sheet for `file`, shown while `isPresented`.
    func sharing(_ isPresented: Binding<Bool>, file: URL?) -> some View {
      sheet(isPresented: isPresented) { if let file { ActivitySheet(file: file) } }
    }
  }

  private struct ActivitySheet: UIViewControllerRepresentable {
    let file: URL
    func makeUIViewController(context: Context) -> UIActivityViewController {
      UIActivityViewController(activityItems: [file], applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
  }
#endif
