import Combine
import Composition
import Foundation

/// Waits until `value` gives something, looking again only when one of `changes` announces a change: the objects' own
/// signal, not a poll. The limit is time the Mac is awake (`SuspendingClock`), so a Mac that sleeps through the wait,
/// or a processor slowed meanwhile, does not end it; only a change that never comes does. The limit only catches a
/// hang: the value is looked at on each change, so a long limit costs nothing when the change comes. Fifteen seconds
/// was too short for a 400-page PDF's search on a Mac running other builds (load average about 30).
///
/// `objectWillChange` is sent before the change is made, and the change is made in the same turn of the main actor;
/// the stream's element is taken in a later turn, so the value is read after the change.
@MainActor func whenChanged<T>(
  _ changes: [ObservableObjectPublisher], within limit: Duration = .seconds(120), what: String = "the change",
  _ value: () -> T?
) async throws -> T {
  if let found = value() { return found }
  let (stream, announce) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
  let subscriptions = changes.map { $0.sink { announce.yield() } }
  let limitTask = Task {
    try? await Task.sleep(for: limit, clock: .suspending)
    announce.finish()
  }
  defer {
    limitTask.cancel()
    subscriptions.forEach { $0.cancel() }
    announce.finish()
  }
  for await _ in stream {
    if let found = value() { return found }
  }
  if let found = value() { return found }
  throw CompositionError("Timed out waiting for \(what).")
}

/// Waits until the runtime publishes the service of `key` in `realm`: through its port, which announces each binding.
@MainActor func whenServed<K: ServiceKey>(
  _ runtime: FeatureRuntime, _ key: K.Type, realm: String?, within limit: Duration = .seconds(120)
) async throws -> K.Value {
  let port = runtime.port(key, realm: realm)
  return try await whenChanged([port.objectWillChange], within: limit, what: "\(key)") { port.value }
}
