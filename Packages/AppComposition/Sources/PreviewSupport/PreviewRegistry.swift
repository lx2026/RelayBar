import Combine
import Composition
import Foundation

public struct PreviewDescriptor: Identifiable, Equatable, Codable, Sendable {
    public let id: String
    public let title: String
    public let extensions: Set<String>
    public let maximumBytes: Int64
    public init(id: String, title: String, extensions: Set<String>, maximumBytes: Int64) {
        self.id = id; self.title = title; self.extensions = extensions; self.maximumBytes = maximumBytes
    }
}

@MainActor
public struct PreviewResource<Content> {
    public let content: Content
    public let stop: @MainActor () -> Void
    public let dispose: @MainActor () async -> Void
    public init(_ content: Content, stop: @escaping @MainActor () -> Void = {}, dispose: @escaping @MainActor () async -> Void = {}) {
        self.content = content; self.stop = stop; self.dispose = dispose
    }
}

@MainActor
public final class PreviewSession<Content> {
    public let id = UUID()
    public let kind: String
    public let content: Content
    public private(set) var isClosed = false
    public var onClose: (@MainActor () -> Void)?
    fileprivate var unregister: (@MainActor () -> Void)?
    private let effects = EffectScope()
    private let stop: @MainActor () -> Void
    fileprivate init(kind: String, resource: PreviewResource<Content>) throws {
        self.kind = kind; content = resource.content; stop = resource.stop
        try effects.own(resource.dispose)
    }
    public func invalidate() {
        guard !isClosed else { return }
        isClosed = true
        stop()
        onClose?(); onClose = nil
    }
    public func close() async {
        invalidate()
        await effects.dispose()
        unregister?(); unregister = nil
    }
}

/// One preview format, as a feature gives it to its realm's preview formats key. It owns both its in-flight rendering
/// and every live result it produced; the feature that gave it ties both to its own scope, so withdrawing the feature
/// stops the format admitting requests at once and closes its results before the feature finishes unloading.
@MainActor
public final class PreviewFormat<Request, Content>: ClaimingEntry {
    public let descriptor: PreviewDescriptor
    fileprivate let render: @MainActor (Request) async throws -> PreviewResource<Content>
    fileprivate let effects = EffectScope()
    fileprivate var sessions: [UUID: PreviewSession<Content>] = [:]
    fileprivate var active = true
    fileprivate let ownerIsActive: @MainActor () -> Bool
    fileprivate init(_ descriptor: PreviewDescriptor, ownerIsActive: @escaping @MainActor () -> Bool,
                     render: @escaping @MainActor (Request) async throws -> PreviewResource<Content>) {
        self.descriptor = descriptor; self.ownerIsActive = ownerIsActive; self.render = render
    }
    fileprivate var isServing: Bool { active && ownerIsActive() }
    /// The extensions it serves: a second format of the same realm that claims one of them is refused, and its
    /// feature fails, saying which format claims it.
    public nonisolated var claims: Set<String> { descriptor.extensions }
    /// Stops admitting requests.
    fileprivate func invalidate() {
        active = false
        effects.invalidate()
    }
    /// Cancels in-flight rendering and closes every result this format produced.
    fileprivate func close() async {
        invalidate()
        await effects.dispose()
        for session in Array(sessions.values) { await session.close() }
        sessions.removeAll()
    }
}

public extension Contributor {
    /// Gives a preview format for the lifetime of the running feature. Its id is the descriptor's.
    @MainActor func register<Request, Content>(
        _ descriptor: PreviewDescriptor, in context: FeatureContext,
        render: @escaping @MainActor (Request) async throws -> PreviewResource<Content>
    ) throws where Entry == PreviewFormat<Request, Content> {
        guard descriptor.maximumBytes > 0, !descriptor.extensions.isEmpty else {
            throw CompositionError("Invalid preview registration \(descriptor.id).")
        }
        let format = PreviewFormat(descriptor, ownerIsActive: { [weak context] in context?.isActive == true }, render: render)
        try add(format, id: descriptor.id)
        do {
            try context.effect("\(descriptor.id) preview", cancel: { format.invalidate() }) { await format.close() }
        } catch {
            format.invalidate(); remove(descriptor.id)
            throw error
        }
    }
}

/// What the shell opens previews through: a view over one realm's preview formats. It outlives the features that give
/// formats; formats come and go with them. Two formats never share an extension: the kernel refuses the second, and its
/// feature fails with the reason. Each open result holds its format's entry, so the feature that gave it does not
/// finish unloading before the result is closed.
@MainActor
public final class FilePreviewRegistry<Request, Content>: ObservableObject {
    @Published public private(set) var descriptors: [PreviewDescriptor] = []
    private var formats: Contributions<PreviewFormat<Request, Content>>?
    private var serving: [String: PreviewFormat<Request, Content>] = [:]
    private var observation: ContributionObservation?

    public init() {}
    public convenience init(_ formats: Contributions<PreviewFormat<Request, Content>>) {
        self.init(); follow(formats)
    }

    /// Serves the formats of `formats` from now on. Following the same collection again does nothing.
    public func follow(_ formats: Contributions<PreviewFormat<Request, Content>>) {
        guard self.formats !== formats else { return }
        observation?.cancel()
        self.formats = formats
        observation = formats.observe { [weak self] in self?.publish($0.map(\.value)) }
        publish(formats.entries)
    }

    /// Stops following its collection, for an owner that is going; it then serves nothing.
    public func stopFollowing() {
        observation?.cancel(); observation = nil
        formats = nil
        publish([])
    }

    public func descriptor(for filename: String) -> PreviewDescriptor? {
        let ext = (filename as NSString).pathExtension.lowercased()
        return descriptors.first { $0.extensions.contains(ext) }
    }

    public func open(filename: String, bytes: Int64?, request: Request) async throws -> PreviewSession<Content> {
        guard let descriptor = descriptor(for: filename) else { throw CompositionError("Preview is disabled or unavailable for this file.") }
        return try await open(kind: descriptor.id, bytes: bytes, request: request)
    }

    public func open(kind: String, bytes: Int64?, request: Request) async throws -> PreviewSession<Content> {
        guard let format = serving[kind], format.isServing else {
            throw CompositionError("Preview is disabled or unavailable for this file.")
        }
        let descriptor = format.descriptor
        if let bytes, bytes > descriptor.maximumBytes { throw CompositionError("This file exceeds the \(descriptor.title) preview limit.") }
        let lease = formats?.lease(descriptor.id)
        let session: PreviewSession<Content>
        do {
            session = try await format.effects.run { [format] in
                let resource = try await format.render(request)
                guard format.active, !Task.isCancelled else { resource.stop(); await resource.dispose(); throw CancellationError() }
                let session = try PreviewSession(kind: descriptor.id, resource: resource)
                format.sessions[session.id] = session
                session.unregister = { [weak format, weak session] in
                    if let session { format?.sessions.removeValue(forKey: session.id) }
                    lease?.release()
                }
                return session
            }
        } catch {
            lease?.release()
            throw error
        }
        guard format.active, !Task.isCancelled else { await session.close(); throw CancellationError() }
        return session
    }

    /// How many results of `kind` are open: produced and not yet closed.
    public func openSessions(kind: String) -> Int { serving[kind]?.sessions.count ?? 0 }

    private func publish(_ entries: [PreviewFormat<Request, Content>]) {
        let kept = Dictionary(entries.map { ($0.descriptor.id, $0) }, uniquingKeysWith: { first, _ in first })
        serving = kept
        let next = kept.values.map(\.descriptor).sorted { $0.id < $1.id }
        if next != descriptors { descriptors = next }
    }
}
