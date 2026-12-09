import AppKit
import HouseStyle
import ReaderKit
import SwiftUI

struct DocumentFindBar: View {
  @ObservedObject var find: DocumentFind
  /// The library whose find bar this is: its step buttons are the file actions at `.findBar`.
  let store: LibraryStore

  var body: some View {
    if find.isOpen {
      VStack(spacing: 0) {
      HStack(spacing: 10) {
        ReaderSearchField(placeholder: "Find in document", identifier: TypingGuard.findFieldIdentifier,
          value: find.query, focusRequest: find.focusRequest, focusOnMount: true, change: find.setQuery) { selector in
            switch selector {
            case #selector(NSResponder.cancelOperation(_:)): find.close()
            case #selector(NSResponder.insertNewline(_:)), #selector(NSResponder.insertLineBreak(_:)),
                 #selector(NSResponder.insertNewlineIgnoringFieldEditor(_:)):
              find.step(NSApp.currentEvent?.modifierFlags.contains(.shift) == true ||
                selector == #selector(NSResponder.insertLineBreak(_:)) ? -1 : 1)
            default: return false
            }
            return true
          }
          .frame(minWidth: 100, maxWidth: 300).frame(height: 28)
        .background(ReaderPalette.fill, in: RoundedRectangle(cornerRadius: ReaderMetrics.radius, style: .continuous))
        Text(find.status).font(.caption).foregroundStyle(ReaderPalette.muted).monospacedDigit()
        Spacer(minLength: 0)
        PlacedActions(store: store, place: .findBar(order: 0))
        Button("Done", action: find.close)
      }
      .controlSize(.small).padding(.horizontal, ReaderMetrics.readerLeading).padding(.vertical, 6)
      Divider()
      }
      .background(ReaderPalette.paper)
      .transition(.move(edge: .top).combined(with: .opacity))
    }
  }
}
