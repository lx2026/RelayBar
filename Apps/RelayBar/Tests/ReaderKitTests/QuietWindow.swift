import AppKit
import CompositionFixtures
import ReaderKit

/// The reader's tests make the shared quiet window (`CompositionFixtures.QuietWindow`): it never appears, is never key
/// or main, and making one stops the test process from activating itself. This subclass adds only the reader's stage
/// timings for drawing, which the opening-time tests read.
@MainActor
final class QuietWindow: CompositionFixtures.QuietWindow {
  override func displayIfNeeded() {
    ReaderStage.measure("windowDisplay") { super.displayIfNeeded() }
  }
  override func update() {
    ReaderStage.measure("windowUpdate") { super.update() }
  }
}
