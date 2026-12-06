import FrameKit
import SwiftUI

/// The reader's pane of the app's Settings: whether remote folders show, and each preview format with its size limit.
/// The window that shows it sets its size.
/// It works on the reader's settings whether or not the reader is open; `reader` is the open reader's store, whose file
/// operations hold the remote switch still while they run.
public struct FrameSettings: View {
  @ObservedObject var settings: ReaderSettings
  let reader: LibraryStore?
  let failed: @MainActor (Error) -> Void

  public init(settings: ReaderSettings, reader: LibraryStore?, failed: @escaping @MainActor (Error) -> Void) {
    self.settings = settings; self.reader = reader; self.failed = failed
  }

  public var body: some View {
    Form {
      if let reader { BusyReader(reader: reader) { remoteFolders(busy: $0) } } else { remoteFolders(busy: false) }
      Section("Previews") {
        ForEach(FrameComposition.descriptors) { descriptor in
          Toggle(descriptor.title, isOn: Binding(get: { settings.isEnabled(descriptor.id) }, set: { enabled in
            Task {
              do { try await settings.setEnabled(descriptor.id, enabled) }
              catch { failed(error) }
            }
          }))
          if descriptor.maximumBytes < Int64.max {
            Picker("\(descriptor.title) size limit", selection: Binding(get: {
              settings.maximumBytes(descriptor.id) ?? descriptor.maximumBytes
            }, set: { bytes in
              Task {
                do { try await settings.setMaximumBytes(descriptor.id, bytes) }
                catch { failed(error) }
              }
            })) {
              // Every format's own maximum, which is also its default, is among the choices.
              ForEach([1, 2, 5, 10, 20, 50, 100].filter { Int64($0) << 20 <= descriptor.maximumBytes }, id: \.self) { mib in
                Text("\(mib) MiB").tag(Int64(mib) << 20)
              }
            }.disabled(!settings.isEnabled(descriptor.id))
          }
        }
      }
    }.formStyle(.grouped)
      .task {
        do { try settings.load() }
        catch { failed(error) }
      }
  }

  private func remoteFolders(busy: Bool) -> some View {
    Toggle("Show remote folders", isOn: Binding(get: { settings.showsRemoteFolders }, set: { value in
      Task {
        do { try await settings.setShowsRemoteFolders(value) }
        catch { failed(error) }
      }
    })).disabled(busy)
  }
}

/// Redraws its content as the open reader's file operations start and finish.
private struct BusyReader<Content: View>: View {
  @ObservedObject var reader: LibraryStore
  @ViewBuilder let content: (Bool) -> Content
  var body: some View { content(reader.isFileOperation) }
}
