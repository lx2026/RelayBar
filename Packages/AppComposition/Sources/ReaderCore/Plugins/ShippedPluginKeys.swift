/// Every plugin either app ships that takes a key, by its declaration of those keys: one line each. A plugin with a
/// key adds its declaration's line here and changes no core file.
extension PluginKeys {
    public static let shipped: [PluginKeys] = [relayBarFileActions, mobileFileActions]
}
