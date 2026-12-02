import BridgeProtocol
import FrameKit
import SwiftUI

struct FrameSettings: View {
  @ObservedObject var store: LibraryStore
  var body: some View {
    Form {
      Toggle("Show remote folders", isOn: Binding(get: { store.showsRemoteFolders }, set: { value in Task { await store.setShowsRemoteFolders(value) } }))
        .disabled(store.isFileOperation)
      Section("Previews") {
        ForEach(FrameComposition.descriptors) { descriptor in
          Toggle(descriptor.title, isOn: Binding(get: { store.previews.enabledKinds.contains(descriptor.id) }, set: { enabled in
            Task {
              do { try await store.previews.setEnabled(descriptor.id, enabled) }
              catch { store.errorMessage = error.localizedDescription }
            }
          }))
          if descriptor.maximumBytes < Int64.max {
            Picker("\(descriptor.title) size limit", selection: Binding(get: {
              store.previews.maximumBytes(descriptor.id) ?? descriptor.maximumBytes
            }, set: { bytes in
              Task {
                do { try await store.previews.setMaximumBytes(descriptor.id, bytes) }
                catch { store.errorMessage = error.localizedDescription }
              }
            })) {
              ForEach([1, 2, 5, 10], id: \.self) { mib in Text("\(mib) MiB").tag(Int64(mib * 1_024 * 1_024)) }
            }.disabled(!store.previews.enabledKinds.contains(descriptor.id))
          }
        }
      }
    }.formStyle(.grouped).frame(width: 420, height: 550)
      .task {
        do { try await store.previews.start() }
        catch { store.errorMessage = error.localizedDescription }
      }
  }
}
