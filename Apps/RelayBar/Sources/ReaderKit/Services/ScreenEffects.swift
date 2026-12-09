import AppKit
import PreviewSupport
import ReaderCore
import UniformTypeIdentifiers

/// RelayBar's one seam for every effect that can put something on the screen or start another app: its alerts, its
/// open and save panels, Finder, and opening a file or a link in another app. Nothing else in RelayBar calls AppKit for
/// these (`ScreenEffectsTests` scans for it). In a test process each refuses, records what was asked and stops the run
/// (`ScreenEffectRefusals`), so a test that forgot to give its own answers puts nothing on the owner's screen.
public enum ScreenEffects {
  /// An alert, as RelayBar asks a question.
  public struct Alert: Sendable {
    public var title: String
    public var message: String
    public var isWarning: Bool
    /// The buttons, the first the default one.
    public var buttons: [String]
    /// The button drawn as destructive, if any.
    public var destructive: Int?
    public init(title: String, message: String = "", isWarning: Bool = false, buttons: [String], destructive: Int? = nil) {
      self.title = title; self.message = message; self.isWarning = isWarning; self.buttons = buttons; self.destructive = destructive
    }
  }

  /// Shows `alert` app-modal and answers the index of the button chosen; nil when refused in a test process.
  @MainActor public static func ask(_ alert: Alert) -> Int? {
    guard ScreenEffectRefusals.allows("the alert “\(alert.title)”") else { return nil }
    let shown = NSAlert()
    shown.messageText = alert.title
    shown.informativeText = alert.message
    if alert.isWarning { shown.alertStyle = .warning }
    for (index, title) in alert.buttons.enumerated() {
      shown.addButton(withTitle: title).hasDestructiveAction = index == alert.destructive
    }
    let answer = shown.runModal().rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
    return alert.buttons.indices.contains(answer) ? answer : nil
  }

  /// An open or a save panel.
  public struct Panel: Sendable {
    public enum Kind: Sendable { case open, save }
    public var kind: Kind
    public var title: String
    public var prompt: String
    public var message: String = ""
    public var choosesFiles = true
    public var choosesFolders = false
    /// Left as AppKit has them when nil.
    public var createsFolders: Bool?
    public var resolvesAliases: Bool?
    public var contentTypes: [UTType] = []
    /// A save panel's name for the file.
    public var name: String = ""
    public init(_ kind: Kind, title: String, prompt: String) { self.kind = kind; self.title = title; self.prompt = prompt }
  }

  /// Shows `panel` app-modal and answers what was chosen; nil when cancelled, or refused in a test process.
  @MainActor public static func choose(_ panel: Panel) -> URL? {
    guard ScreenEffectRefusals.allows("the panel “\(panel.title)”") else { return nil }
    switch panel.kind {
    case .save:
      let shown = NSSavePanel()
      shown.title = panel.title; shown.prompt = panel.prompt
      shown.nameFieldStringValue = panel.name
      if let createsFolders = panel.createsFolders { shown.canCreateDirectories = createsFolders }
      shown.isExtensionHidden = false
      if !panel.contentTypes.isEmpty { shown.allowedContentTypes = panel.contentTypes }
      return shown.runModal() == .OK ? shown.url : nil
    case .open:
      let shown = NSOpenPanel()
      shown.title = panel.title; shown.prompt = panel.prompt
      if !panel.message.isEmpty { shown.message = panel.message }
      shown.canChooseFiles = panel.choosesFiles; shown.canChooseDirectories = panel.choosesFolders
      if let createsFolders = panel.createsFolders { shown.canCreateDirectories = createsFolders }
      if let resolvesAliases = panel.resolvesAliases { shown.resolvesAliases = resolvesAliases }
      shown.allowsMultipleSelection = false
      if !panel.contentTypes.isEmpty { shown.allowedContentTypes = panel.contentTypes }
      return shown.runModal() == .OK ? shown.url : nil
    }
  }

  /// Shows `urls` selected in Finder.
  public static func revealInFinder(_ urls: [URL]) {
    guard ScreenEffectRefusals.allows("Finder showing \(urls.map(\.lastPathComponent).joined(separator: ", "))") else { return }
    NSWorkspace.shared.activateFileViewerSelecting(urls)
  }

  /// Opens `url` in the app that takes it: a file in its default app, a link in the browser.
  @discardableResult public static func open(_ url: URL) -> Bool {
    guard ScreenEffectRefusals.allows("another app opening \(url.isFileURL ? url.lastPathComponent : url.absoluteString)") else {
      return false
    }
    return NSWorkspace.shared.open(url)
  }
}

public extension ReaderPanels {
  /// The upload and download panels, the replace alerts, the export panels and an action's question, through the
  /// screen effects.
  static var live: ReaderPanels {
    ReaderPanels(chooseUploadFile: {
      var panel = ScreenEffects.Panel(.open, title: "Choose a file to upload", prompt: "Choose")
      panel.resolvesAliases = true
      return ScreenEffects.choose(panel)
    }, confirmUploadReplacement: { name in
      ScreenEffects.ask(.init(
        title: "Replace “\(name)” on the remote server?",
        message: "RelayBar stages the complete upload before replacing this named item. "
          + "Another remote client can still change that name during the final check.",
        isWarning: true, buttons: ["Replace", "Cancel"])) == 0
    }, chooseFolderDownload: { name in
      var panel = ScreenEffects.Panel(.open, title: "Choose where to download \(name)", prompt: "Choose")
      panel.choosesFiles = false; panel.choosesFolders = true; panel.createsFolders = true
      guard let parent = ScreenEffects.choose(panel) else { return nil }
      let destination = parent.appendingPathComponent(name, isDirectory: true)
      if FileManager.default.fileExists(atPath: destination.path) {
        guard ScreenEffects.ask(.init(
          title: "Replace “\(name)”?", message: "RelayBar will keep the existing folder until the new download finishes.",
          isWarning: true, buttons: ["Replace", "Cancel"])) == 0 else { return nil }
      }
      return destination
    }, chooseExportFile: { photo in
      var panel = ScreenEffects.Panel(.save, title: "Export", prompt: "Export")
      panel.name = photo.name
      panel.createsFolders = true
      panel.contentTypes = [UTType(filenameExtension: (photo.name as NSString).pathExtension) ?? .data]
      return ScreenEffects.choose(panel)
    }, chooseExportFolder: { photo in
      var panel = ScreenEffects.Panel(.open, title: "Export", prompt: "Export Here")
      panel.message = "Includes \(photo.companions.count) companion files."
      panel.choosesFiles = false; panel.choosesFolders = true; panel.createsFolders = true
      return ScreenEffects.choose(panel)
    }, confirmExportReplacement: { names in
      ScreenEffects.ask(.init(
        title: "Replace exported files?",
        message: "These files and all their metadata will be replaced:\n" + names.joined(separator: "\n"),
        buttons: ["Replace", "Cancel"])) == 0
    }, confirmAction: { question in
      ScreenEffects.ask(.init(
        title: question.title, message: [question.subject, question.message].filter { !$0.isEmpty }.joined(separator: "\n"),
        isWarning: true, buttons: [question.confirm, "Cancel"], destructive: question.isDestructive ? 0 : nil)) == 0
    })
  }
}
