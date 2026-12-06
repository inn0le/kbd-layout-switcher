import Foundation

import SwitcherCore

/// The `config` command: prints what `run` would work with and returns the
/// exit status, non-zero when the watcher couldn't do its job.
func configCommand(configPath: String?) -> Int32 {
    let url = configURL(override: configPath)
    let report = configReport(path: url.path, load: loadConfig(at: url)) { config in
        SystemState(
            keyboardConnected: isKeyboardConnected(config.keyboard),
            connectedLayout: layoutState(config.sources.connected),
            disconnectedLayout: layoutState(config.sources.disconnected)
        )
    }
    print(report.text)
    return report.ok ? 0 : 1
}
