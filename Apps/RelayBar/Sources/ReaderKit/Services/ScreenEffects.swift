import AppKit
import PreviewSupport
import ReaderCore
import UniformTypeIdentifiers

/// RelayBar's one seam for every effect that can put something on the screen or start another app: its alerts, its
/// open and save panels, Finder, opening a file or a link in another app, a window brought forward, made key or taken to
/// full screen, the app coming forward, joining the Dock or quitting, and the About panel. Nothing else in RelayBar calls
/// AppKit for these (`ScreenEffectsTests` scans for it). In a test process each refuses, records what was asked and
/// fails the test that asked (`ScreenEffectRefusals`), so a test that forgot to give its own answers puts nothing on the
/// owner's screen. A window that stays off screen (`StaysOffScreen`, as every test's window does) may still be ordered.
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

  /// Brings `window` forward and makes it key; out of the Dock first when `restoringFromDock` and it is there.
  @MainActor public static func bringForward(_ window: NSWindow, restoringFromDock: Bool = false) {
    guard window is StaysOffScreen || ScreenEffectRefusals.allows("the window “\(window.title)” coming forward") else { return }
    if restoringFromDock, window.isMiniaturized { window.deminiaturize(nil) }
    window.makeKeyAndOrderFront(nil)
  }

  /// Takes `window` into full screen, or out of it.
  @MainActor public static func toggleFullScreen(_ window: NSWindow) {
    guard window is StaysOffScreen || ScreenEffectRefusals.allows("the window “\(window.title)” going full screen") else { return }
    window.toggleFullScreen(nil)
  }

  /// Sends `window` to the Dock, as a double click on its title bar may.
  @MainActor public static func minimize(_ window: NSWindow) {
    guard window is StaysOffScreen || ScreenEffectRefusals.allows("the window “\(window.title)” going to the Dock") else { return }
    window.performMiniaturize(nil)
  }

  /// Zooms `window`, as a double click on its title bar may.
  @MainActor public static func zoom(_ window: NSWindow) {
    guard window is StaysOffScreen || ScreenEffectRefusals.allows("the window “\(window.title)” zooming") else { return }
    window.performZoom(nil)
  }

  /// Makes RelayBar the active app, over the app in front, as the separate reader app did. A window shown from the
  /// popover was asked for by the person, but the click on the status item does not give the app the system's leave to
  /// come forward, so `activate()` alone leaves the window behind the app in front with the keyboard there. The
  /// deprecated `activate(ignoringOtherApps:)` is called through its selector. In a test process that cannot become
  /// active (`QuietWindow` makes it so) there is nothing to do and nothing is refused.
  @MainActor public static func activate(overOtherApps: Bool = true) {
    let app = NSApplication.shared
    if TestProcess.isRunning, app.activationPolicy() == .prohibited { return }
    guard ScreenEffectRefusals.allows("RelayBar coming forward") else { return }
    let selector = NSSelectorFromString("activateIgnoringOtherApps:")
    guard overOtherApps, app.responds(to: selector) else { app.activate(); return }
    typealias Activate = @convention(c) (AnyObject, Selector, Bool) -> Void
    unsafeBitCast(app.method(for: selector), to: Activate.self)(app, selector, true)
  }

  /// Puts RelayBar in the Dock with a menu bar (`.regular`) or takes it out (`.accessory`).
  @MainActor public static func setActivationPolicy(_ policy: NSApplication.ActivationPolicy) {
    guard ScreenEffectRefusals.allows("RelayBar \(policy == .regular ? "joining" : "leaving") the Dock") else { return }
    NSApplication.shared.setActivationPolicy(policy)
  }

  /// Shows RelayBar's windows again after Hide, without making it active.
  @MainActor public static func unhideWithoutActivation() {
    guard ScreenEffectRefusals.allows("RelayBar's windows unhidden") else { return }
    NSApplication.shared.unhideWithoutActivation()
  }

  /// A menu put on the screen from code, below `view` at `point`, as a pull-down button shows its menu.
  @MainActor public static func popUp(_ menu: NSMenu, at point: NSPoint, in view: NSView) {
    let name = (view as? NSControl)?.toolTip ?? view.accessibilityLabel() ?? menu.title
    guard ScreenEffectRefusals.allows("the menu “\(name)” shown from code") else { return }
    menu.popUp(positioning: nil, at: point, in: view)
  }

  /// The standard About panel.
  @MainActor public static func showAboutPanel() {
    guard ScreenEffectRefusals.allows("the About panel") else { return }
    NSApplication.shared.orderFrontStandardAboutPanel(nil)
  }

  /// Quits RelayBar, through `applicationShouldTerminate`.
  @MainActor public static func quit() {
    guard ScreenEffectRefusals.allows("RelayBar quitting") else { return }
    NSApplication.shared.terminate(nil)
  }

  /// The system's standard items of the app and Window menus, each sent along the responder chain and enabled by
  /// AppKit as a person chooses it.
  public enum StandardItem: Sendable {
    case hide, hideOthers, showAll, minimize, zoom, bringAllToFront

    var action: Selector {
      switch self {
      case .hide: #selector(NSApplication.hide(_:))
      case .hideOthers: #selector(NSApplication.hideOtherApplications(_:))
      case .showAll: #selector(NSApplication.unhideAllApplications(_:))
      case .minimize: #selector(NSWindow.performMiniaturize(_:))
      case .zoom: #selector(NSWindow.performZoom(_:))
      case .bringAllToFront: #selector(NSApplication.arrangeInFront(_:))
      }
    }
  }

  /// A standard menu item: no target, so AppKit sends and enables it as usual. In a test process its target is one that
  /// refuses it, so a test that performs it hides, shows or arranges nothing.
  @MainActor public static func standardItem(_ standard: StandardItem, title: String, key: String,
                                             modifiers: NSEvent.ModifierFlags = .command) -> NSMenuItem {
    let item = NSMenuItem(title: title, action: standard.action, keyEquivalent: key)
    item.keyEquivalentModifierMask = key.isEmpty ? [] : modifiers
    if TestProcess.isRunning { item.target = RefusingStandardItems.shared }
    return item
  }

  /// Starts the owner's interface check, which drives a copy of the app on screen; never in a test process.
  public static func allowsInterfaceCheck() -> Bool { ScreenEffectRefusals.allows("the interface check") }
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

/// The target of the standard menu items in a test process: each refuses, naming the item.
@MainActor private final class RefusingStandardItems: NSObject, NSMenuItemValidation {
  static let shared = RefusingStandardItems()
  func validateMenuItem(_ menuItem: NSMenuItem) -> Bool { true }
  private func refuse(_ sender: Any?) { _ = ScreenEffectRefusals.allows("the menu item “\((sender as? NSMenuItem)?.title ?? "")”") }
  @objc func hide(_ sender: Any?) { refuse(sender) }
  @objc func hideOtherApplications(_ sender: Any?) { refuse(sender) }
  @objc func unhideAllApplications(_ sender: Any?) { refuse(sender) }
  @objc func performMiniaturize(_ sender: Any?) { refuse(sender) }
  @objc func performZoom(_ sender: Any?) { refuse(sender) }
  @objc func arrangeInFront(_ sender: Any?) { refuse(sender) }
}
