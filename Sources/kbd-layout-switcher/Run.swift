import Foundation

import SwitcherCore

// How often `run` looks at the config file while it has no usable config.
private let configPollInterval: TimeInterval = 2

/// The `run` command: takes the instance lock, waits for a usable config and
/// starts the watcher. Returns only by exiting the process, which also happens
/// on purpose when the executable or the config is replaced (see RestartWatch).
func runCommand(configPath: String?) -> Never {
    do {
        // The lock isn't kept in a variable: its descriptor stays open, and
        // the lock held, until the process exits.
        _ = try InstanceLock.acquire(directory: configDirectoryURL)
    } catch {
        logFailure(error.message)
        exit(1)
    }

    let restart = RestartWatch()
    restart.start()
    startWatcherWhenConfigIsUsable(at: configURL(override: configPath), restart: restart)
    CFRunLoopRun()
    log("Run loop ended unexpectedly")
    exit(1)
}

private func startWatcherWhenConfigIsUsable(at url: URL, restart: RestartWatch) {
    var wait = ConfigWait(path: url.path)
    // True once the watcher has been started.
    func poll() -> Bool {
        // Inspected before it is read: see RestartWatch.attach.
        let baseline = try? inspectFile(at: url.path, kind: .regular)
        switch wait.observe(loadConfig(at: url)) {
        case let .start(config):
            log("Config loaded from \(url.path)")
            let watcher = Watcher(config: config)
            watcher.start()
            restart.attach(watcher, config: config, configURL: url, baseline: baseline)
            return true
        case let .report(message, notification):
            log(message)
            if let notification { notify(notification) }
            return false
        case .nothing:
            return false
        }
    }

    guard !poll() else { return }
    // A run loop timer, not a dispatch one: it also keeps CFRunLoopRun from
    // returning while there is nothing else to wait for.
    _ = Timer.scheduledTimer(withTimeInterval: configPollInterval, repeats: true) { timer in
        if poll() { timer.invalidate() }
    }
}
