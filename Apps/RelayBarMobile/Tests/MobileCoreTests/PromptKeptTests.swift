import Foundation
import ReaderCore
import Testing

@testable import MobileCore

/// Every image `prompt:` found at `8e6d4d5` is still found: the parsed prompt it matched then is kept first, as then,
/// however long the image's companions or its ComfyUI graph make the wider text that follows it.
@Test func anImageWithALongCompanionAndALargeGraphIsStillFoundByItsParsedPrompt() {
  let parameters = "a lighthouse at dusk, oil painting\nNegative prompt: blur\nSteps: 20, Sampler: Euler a"
  let companion = String(repeating: "notes about the shoot ", count: 400)
  let graph = "{\"nodes\": [" + String(repeating: "{\"type\": \"KSampler\", \"widgets\": [1, 2, 3]},", count: 300) + "]}"
  var doc = ReadDocument(
    path: "/images/one.png", format: .image,
    file: CachedFile(stamp: FileStamp(size: 1, modified: 1, directory: false), data: Data(), date: Date()), title: "one.png")
  doc.details = ["parameters": parameters, "workflow": graph]
  // The wider text, as `PromptText` gives it: the companion first, then the PNG chunks in key order.
  doc.promptText = companion + "\n" + parameters + "\n" + graph
  #expect(doc.promptText!.count > 3 * PromptSearchFeature.keptCharacters)
  #expect(!String(doc.promptText!.prefix(PromptSearchFeature.keptCharacters)).contains("lighthouse"),
          "the case the review found: the parsed prompt sits past the first 4,096 characters of the wider text")

  let kept = try! #require(PromptSearchFeature.kept(doc))
  #expect(kept.hasPrefix(doc.imagePrompt!), "the parsed prompt comes first and whole")
  #expect(kept.localizedCaseInsensitiveContains("lighthouse at dusk"))
  // The wider matching stays: text only the companion or the graph holds is found too.
  #expect(kept.localizedCaseInsensitiveContains("notes about the shoot"))
  #expect(kept.count <= 2 * PromptSearchFeature.keptCharacters + 1)
}

/// An image with no parsed prompt keeps its wider text, and one with neither keeps nothing.
@Test func anImageWithoutAParsedPromptKeepsItsWiderTextAndOneWithNeitherNothing() {
  var doc = ReadDocument(
    path: "/images/two.png", format: .image,
    file: CachedFile(stamp: FileStamp(size: 1, modified: 1, directory: false), data: Data(), date: Date()), title: "two.png")
  #expect(PromptSearchFeature.kept(doc) == nil)
  doc.promptText = "a companion's words"
  #expect(PromptSearchFeature.kept(doc) == "a companion's words")
}
