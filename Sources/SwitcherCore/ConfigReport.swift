/// Whether an input source exists on this Mac and is in the user's Input Sources.
public struct LayoutState: Equatable, Sendable {
    public var installed: Bool
    public var enabled: Bool

    public init(installed: Bool, enabled: Bool) {
        self.installed = installed
        self.enabled = enabled
    }
}

/// What the system says about the things a config names.
public struct SystemState: Equatable, Sendable {
    public var keyboardConnected: Bool
    public var connectedLayout: LayoutState
    public var disconnectedLayout: LayoutState

    public init(keyboardConnected: Bool, connectedLayout: LayoutState, disconnectedLayout: LayoutState) {
        self.keyboardConnected = keyboardConnected
        self.connectedLayout = connectedLayout
        self.disconnectedLayout = disconnectedLayout
    }
}

/// The output of the `config` command.
public struct ConfigReport: Equatable, Sendable {
    public var lines: [String]
    /// False when the watcher couldn't do its job with this config.
    public var ok: Bool

    public var text: String { lines.joined(separator: "\n") }
}

/// Describes the config at `path` and, when it is valid, the state of the
/// keyboard and layouts it names. `system` is asked only for a valid config.
///
/// This is where a skipped switch gets explained: the watcher itself only
/// logs it, so that connecting the keyboard never nags.
public func configReport(path: String, load: ConfigLoad, system: (Config) -> SystemState) -> ConfigReport {
    switch load {
    case .missing:
        return ConfigReport(lines: [
            "Config \(path): not found",
            "Create it with the IDs from `kbd-layout-switcher keyboards` and `kbd-layout-switcher sources`.",
        ], ok: false)
    case let .invalid(reason):
        return ConfigReport(lines: ["Config \(path): \(reason)"], ok: false)
    case let .loaded(config):
        let state = system(config)
        let connected = describe(config.sources.connected, state.connectedLayout)
        let disconnected = describe(config.sources.disconnected, state.disconnectedLayout)
        let keyboard = "\(hexID(config.keyboard.vendorID)):\(hexID(config.keyboard.productID))"
        return ConfigReport(lines: [
            "Config \(path): valid",
            "Keyboard \(keyboard): \(state.keyboardConnected ? "connected" : "not connected")",
            "Layout while connected: \(config.sources.connected) (\(connected.text))",
            "Layout while disconnected: \(config.sources.disconnected) (\(disconnected.text))",
            "Notifications: \(config.notifications ? "on" : "off")",
            "Disconnect delay: \(config.disconnectDelay) s",
        ], ok: connected.ok && disconnected.ok)
    }
}

private func describe(_ id: String, _ state: LayoutState) -> (text: String, ok: Bool) {
    guard state.installed else {
        return ("not installed; check the ID with `kbd-layout-switcher sources`", false)
    }
    if state.enabled { return ("enabled", true) }
    // An Apple layout is disabled while the other one is in use; that is the
    // normal resting state, not a problem.
    if isAppleLayout(id) { return ("not enabled now; it is enabled when needed", true) }
    return ("not enabled; add it in System Settings > Keyboard > Input Sources, then reconnect the keyboard", false)
}
