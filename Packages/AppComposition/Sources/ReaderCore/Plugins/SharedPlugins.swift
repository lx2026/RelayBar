import Composition

/// The plugins both apps have, each one definition of everything the apps already share about it, in its own file in
/// this folder. A part still separate per app is added in that app's file beside it (`Plugin.adding`), and the app
/// mounts the result.
public enum SharedPlugins {}
