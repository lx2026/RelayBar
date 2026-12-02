import Foundation

/// The folder names a recursive scan does not enter: dependency, build and environment trees that hold many
/// files nobody browses. The rule is for folders a scan meets on its way down, never for the folder it starts
/// from, so a folder with one of these names is still listed and opens normally when chosen.
public enum SkippedFolders {
  public static let names: Set<String> = [
    "node_modules", "__pycache__", "venv", "env", "site-packages", "build", "dist", "target",
    "DerivedData", "Pods",
  ]

  /// True when a scan should not enter a folder with this name.
  public static func contains(_ name: some StringProtocol) -> Bool { names.contains(String(name)) }
}
