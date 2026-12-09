import SwiftUI
@testable import MobileUI

/// Reads the controls a SwiftUI view draws from the view values themselves, as its `body` builds them, without drawing
/// anything: each button with its symbol or title, role, help, accessibility label, button style, tint and whether it
/// is disabled, each menu, each context menu and each divider, in the order the view lays them out. A button keeps its
/// action, so a recorder can run a choice that shows nothing, such as Open. It descends into the bodies of the views
/// named in `opening` only, so a view of another concern (a chip, a switch) is not read. Nothing is shown and no action
/// runs.
@MainActor
struct ViewReader {
  struct Control {
    /// `contextMenu` starts the items of one view's context menu.
    enum Kind: Equatable { case button, menu, contextMenu, divider }
    var kind: Kind
    var title: String?
    var symbol: String?
    var help: String?
    var label: String?
    var style: String?
    var tint: String?
    var disabled = false
    /// Inside a menu, such as More.
    var inMenu = false
    /// Destructive, for a button with that role.
    var destructive = false
    var action: (() -> Void)?
  }

  private struct Environment {
    var disabled = false
    var help: String?
    var label: String?
    var style: String?
    var tint: String?
    var inMenu = false
  }

  /// Type name prefixes of the views whose bodies are read.
  let opening: [String]
  /// Names a colour, such as "amber", for a button style's tint.
  let colour: (Color) -> String

  func read(_ view: some View) -> [Control] {
    var controls: [Control] = []
    walk(view, Environment(), into: &controls)
    return controls
  }

  private func walk(_ value: Any, _ environment: Environment, into controls: inout [Control]) {
    let mirror = Mirror(reflecting: value)
    let name = Self.typeName(value)
    if name.hasPrefix("ModifiedContent<") {
      guard let content = Self.child(mirror, "content"), let modifier = Self.child(mirror, "modifier") else { return }
      walk(content, apply(modifier, to: environment), into: &controls)
      if Self.typeName(modifier).contains("ContextMenu") {
        controls.append(Control(kind: .contextMenu))
        var inner = Environment()
        inner.inMenu = true
        for child in Mirror(reflecting: modifier).children where Self.isValue(child.value) {
          walk(child.value, inner, into: &controls)
        }
      }
      return
    }
    if name.hasPrefix("HelpView<") {
      var inner = environment
      if let text = Self.child(mirror, "text") { inner.help = Self.string(text) }
      if let content = Self.child(mirror, "content") { walk(content, inner, into: &controls) }
      return
    }
    if name.hasPrefix("Button<") {
      let label = Self.child(mirror, "label")
      let symbol = label.flatMap(Self.symbol)
      controls.append(Control(kind: .button, title: symbol == nil ? label.flatMap(Self.string) : nil, symbol: symbol,
                              help: environment.help, label: environment.label, style: environment.style,
                              tint: environment.tint, disabled: environment.disabled, inMenu: environment.inMenu,
                              destructive: Self.child(mirror, "role").map { String(describing: $0).contains("destructive") }
                                ?? false,
                              action: Self.child(mirror, "action").flatMap(Self.closure)))
      return
    }
    if name == "Divider" {
      controls.append(Control(kind: .divider, inMenu: environment.inMenu))
      return
    }
    if name.hasPrefix("Menu<") {
      controls.append(Control(kind: .menu, symbol: Self.child(mirror, "label").flatMap(Self.symbol), help: environment.help,
                              label: environment.label, disabled: environment.disabled, inMenu: environment.inMenu))
      var inner = Environment()
      inner.inMenu = true
      inner.disabled = environment.disabled
      if let content = Self.child(mirror, "content") { walk(content, inner, into: &controls) }
      return
    }
    if let each = value as? any EachReadable {
      for child in each.readableChildren { walk(child, environment, into: &controls) }
      return
    }
    if !Self.isFramework(value) {
      guard opening.contains(where: { name.hasPrefix($0) }), let view = value as? any View,
            let body = Self.body(of: view) else { return }
      walk(body, environment, into: &controls)
      return
    }
    for child in mirror.children where Self.isValue(child.value) { walk(child.value, environment, into: &controls) }
  }

  private func apply(_ modifier: Any, to environment: Environment) -> Environment {
    var result = environment
    let name = Self.typeName(modifier)
    if name.hasPrefix("_EnvironmentKeyTransformModifier<Bool>"),
       let transform = Self.child(Mirror(reflecting: modifier), "transform") as? (inout Bool) -> Void {
      var enabled = true
      transform(&enabled)
      if !enabled { result.disabled = true }
    } else if name.hasPrefix("AccessibilityAttachmentModifier") {
      if let label = Self.accessibilityLabel(modifier) { result.label = label }
    } else if name.hasPrefix("ButtonStyleContainerModifier<") {
      let style = Self.child(Mirror(reflecting: modifier), "style")
      result.style = style.map(Self.typeName)
      if let style, let tint = Self.child(Mirror(reflecting: style), "tint") as? Color { result.tint = colour(tint) }
    }
    return result
  }

  // MARK: Reading values

  static func typeName(_ value: Any) -> String { String(describing: type(of: value)) }

  private static func isFramework(_ value: Any) -> Bool {
    let full = String(reflecting: type(of: value))
    return full.hasPrefix("SwiftUI.") || full.hasPrefix("Swift.") || full.hasPrefix("(")
  }

  /// A value worth descending into: a struct, tuple, enum or optional, never an object.
  private static func isValue(_ value: Any) -> Bool {
    switch Mirror(reflecting: value).displayStyle {
    case .struct?, .tuple?, .enum?, .optional?: true
    default: false
    }
  }

  /// The closure a button's action holds.
  private static func closure(_ action: Any) -> (() -> Void)? {
    let value = Mirror(reflecting: action).children.first?.value ?? action
    if let run = value as? () -> Void { return run }
    // A dynamic cast to a main-actor function type fails, so the closure is read from the value's inline storage once
    // its type is known to be exactly that.
    guard String(describing: type(of: value)) == "@MainActor () -> ()" else { return nil }
    var boxed = value
    let run = withUnsafePointer(to: &boxed) { UnsafeRawPointer($0).load(as: (@MainActor () -> Void).self) }
    return { MainActor.assumeIsolated { run() } }
  }

  private static func child(_ mirror: Mirror, _ label: String) -> Any? {
    mirror.children.first { $0.label == label }?.value
  }

  private static func body(of view: some View) -> Any? {
    func open<V: View>(_ view: V) -> Any? { V.Body.self == Never.self ? nil : view.body }
    return open(view)
  }

  /// The first system symbol's name in a value, such as an `Image(systemName:)` label.
  static func symbol(_ value: Any) -> String? {
    let mirror = Mirror(reflecting: value)
    if typeName(value) == "NamedImageProvider", let location = child(mirror, "location"),
       String(describing: location) == "system", let name = child(mirror, "name") as? String { return name }
    for item in mirror.children {
      if let found = symbol(item.value) { return found }
    }
    return nil
  }

  /// The text of the first `Text` in a value: its verbatim string or its localized key.
  static func string(_ value: Any) -> String? {
    let mirror = Mirror(reflecting: value)
    for item in mirror.children {
      if item.label == "verbatim", let text = item.value as? String { return text }
      if typeName(item.value) == "LocalizedStringKey", let key = child(Mirror(reflecting: item.value), "key") as? String {
        return key
      }
      if let found = string(item.value) { return found }
    }
    return nil
  }

  private static func accessibilityLabel(_ modifier: Any) -> String? {
    func find(_ value: Any, depth: Int) -> String? {
      guard depth < 12 else { return nil }
      if typeName(value).hasPrefix("AccessibilityLabelStorage"), let texts = child(Mirror(reflecting: value), "texts") {
        return string(texts)
      }
      for item in Mirror(reflecting: value).children {
        if let found = find(item.value, depth: depth + 1) { return found }
      }
      return nil
    }
    return find(modifier, depth: 0)
  }
}

/// A `ForEach`, read as the views it makes for each of its elements.
@MainActor protocol EachReadable { var readableChildren: [Any] { get } }
extension ForEach: EachReadable where Content: View {
  var readableChildren: [Any] { data.map { content($0) } }
}
