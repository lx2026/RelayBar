import PreviewSupport
import Composition
import Foundation
import ReaderCore

/// Prompt Search for one realm, written once for both worlds: the text library search reads for an image or a video
/// besides its name. On this Mac that is its companion files and a PNG's text chunks; on a host it asks the session for
/// companion text. Every read goes through the search's access, which checks the file is as it was listed; the search
/// caches what it reads, and this feature reads and never writes anything.
enum ReaderPromptSearch {
  /// Companion characters searched per asset.
  static let textBudget = PreviewLimits.companionCharacters

  /// Images and videos with something to read: companions, or a PNG's own text.
  static func reads(_ file: SearchFile, kinds: KindCatalog) -> Bool {
    kinds.facts(file.file.kind).isMedia && !file.isArchived && (!file.companions.isEmpty || isPNG(file.file))
  }

  static func isPNG(_ file: ViewerFile) -> Bool { (file.name as NSString).pathExtension.lowercased() == "png" }

  /// The source of one place: on a host, the companion text the session gives; on this Mac, each companion file and a
  /// PNG's text chunks, within the companion budgets. The text is read again when the asset or any of its companions
  /// changes, or a companion is added, removed or renamed. A companion that could not be read, or a read cancelled part
  /// way, makes the text incomplete, so it is not cached.
  @MainActor static func source(_ work: ReaderFeatureWork, remote: Bool, kinds: KindCatalog) -> SearchTextSourceContribution {
    let read: @Sendable (SearchFile, any SearchTextAccess) async throws -> SearchTextResult = { file, access in
      guard file.file.isOnHost == remote else { throw CompositionError("Search location changed.") }
      return remote ? await hostText(file, access) : await localText(file, access)
    }
    let owned: @Sendable (SearchFile, any SearchTextAccess) async throws -> SearchTextResult? = { file, access in
      // Owned by the feature, so it is joined before the feature finishes unloading; a withdrawn feature or a
      // cancelled caller gets an error, never text.
      let text = try await work.run(roots: []) { try await read(file, access) }
      guard await work.isActive else { throw CancellationError() }
      return text
    }
    // A host reads each asset's companions in one request, so only this Mac reads in batches.
    var batch: (@Sendable (any SearchTextAccess) -> SearchTextBatch)?
    if !remote {
      batch = { access in { files in try await work.readSearchBatch(files) { file in try await read(file, access) } } }
    }
    return SearchTextSourceContribution(
      id: "prompt-search", order: 2,
      reads: { reads($0, kinds: kinds) }, stamp: { $0.groupStamp }, read: owned, batch: batch)
  }

  private static func hostText(_ file: SearchFile, _ access: any SearchTextAccess) async -> SearchTextResult {
    let texts = await access.hostCompanionText(of: file)
    let complete = !Task.isCancelled && !texts.contains { $0 == nil }
    return SearchTextResult(text: texts.compactMap { $0 }.joined(separator: "\n"), isComplete: complete)
  }

  private static func localText(_ file: SearchFile, _ access: any SearchTextAccess) async -> SearchTextResult {
    var remaining = textBudget
    var complete = true
    var parts = await CompanionText.read(file.companions, remaining: &remaining) { companion in
      do { return try await access.text(of: companion) } catch {
        complete = false
        return nil
      }
    }.map(\.text)
    if isPNG(file.file), remaining > 0 {
      do {
        // Lent bytes: the chunks are copied out as strings, and the bytes are dropped before this read returns.
        let data = try await access.lentBytes(of: file.file, limit: Int(file.file.size))
        let chunks = SearchReadTiming.measure("prompt") { PNGTextReader.read(data: data) }
        parts.append(String(chunks.values.joined(separator: "\n").prefix(remaining)))
      } catch {
        complete = false
      }
    }
    return SearchTextResult(text: parts.joined(separator: "\n"), isComplete: complete)
  }
}

/// Prompt Search, written once against the realm's media source and mounted in both worlds while its plugin is on.
struct PromptSearchFeature: Feature {
  /// The kinds of the reader's plugins: which files are images and videos.
  @Constant var kinds: KindCatalog
  @Need(ReaderServices.MediaSource.self) var source
  @Contribute(ReaderKeys.SearchTextSources.self) var search

  func run(_ context: FeatureContext) async throws {
    let work = ReaderFeatureWork(context, access: source.access)
    try context.effect("prompt search", cancel: { work.cancel() }) {}
    let contribution = ReaderPromptSearch.source(work, remote: source.isRemote, kinds: kinds)
    try search.add(contribution, order: contribution.order)
  }
}
