import Foundation

import SwitcherCore

// How often the process compares its executable and its config file with what
// it started from. New contents have to be seen twice in a row, so a change
// takes effect within two intervals.
private let restartCheckInterval: TimeInterval = 10

/// Ends the process when its executable or its config file is replaced, so
/// that an upgrade or an edit takes effect without the user doing anything.
/// Under launchd (KeepAlive) the exit is a restart; in a terminal the process
/// just ends with a message.
///
/// Runs on the main run loop, like everything else.
final class RestartWatch {
    private let executablePath: String?
    private var executable: FileWatch?
    private var config: (url: URL, file: FileWatch, reload: ConfigReload)?
    private var watcher: Watcher?

    /// Takes the executable's baseline right away, before any waiting for a
    /// config: a baseline taken later could already be the upgraded file,
    /// and the old code would then keep running unnoticed.
    init() {
        executablePath = currentExecutablePath()
        if let executablePath {
            executable = Self.watch(executablePath, .executable, what: "executable")
        } else {
            log("Cannot find the path of the executable, not watching it for upgrades")
        }
    }

    func start() {
        _ = Timer.scheduledTimer(withTimeInterval: restartCheckInterval, repeats: true) { [self] _ in
            checkExecutable()
            checkConfig()
        }
    }

    /// Starts watching the config the running `watcher` was started with.
    ///
    /// `baseline` is the file as it was just before `current` was read from
    /// it. Taken any later, it could already be a newer save, and the old
    /// settings would keep running unnoticed. If the file changed between the
    /// two, the next check sees new contents and settles it.
    func attach(_ watcher: Watcher, config current: Config, configURL: URL, baseline: FileVersion?) {
        self.watcher = watcher
        guard let file = baseline.map({ FileWatch(baseline: $0) })
            ?? Self.watch(configURL.path, .regular, what: "config") else { return }
        config = (configURL, file, ConfigReload(current: current, path: configURL.path))
    }

    private static func watch(_ path: String, _ kind: FileKind, what: String) -> FileWatch? {
        do {
            return FileWatch(baseline: try inspectFile(at: path, kind: kind))
        } catch {
            log("Cannot watch the \(what) for changes: \(error.message)")
            return nil
        }
    }

    private func checkExecutable() {
        guard let executablePath, var watch = executable else { return }
        defer { executable = watch }
        switch watch.poll(path: executablePath, kind: .executable) {
        case let .replaced(version):
            restart("The executable \(executablePath) was replaced "
                + "(running \(watch.baseline.shortDigest), installed \(version.shortDigest))")
        case let .unreadable(reason):
            log("Cannot inspect the executable, not watching for upgrades until it is back: \(reason)")
        case .readableAgain:
            log("The executable can be inspected again")
        case .nothing:
            break
        }
    }

    private func checkConfig() {
        guard let url = config?.url, var watch = config?.file, var reload = config?.reload else { return }
        defer { config = (url, watch, reload) }
        switch watch.poll(path: url.path, kind: .regular) {
        case let .replaced(version):
            switch reload.evaluate(loadConfig(at: url)) {
            case .restart:
                restart("Config \(url.path) changed")
            case .keep:
                watch.rebase(to: version)
            case let .report(message, notification):
                log(message)
                if let notification { notify(notification) }
                // Rebased, so the same unusable contents aren't reported again.
                watch.rebase(to: version)
            }
        case let .unreadable(reason):
            log("Cannot inspect the config, keeping the current settings: \(reason)")
        case .readableAgain:
            log("The config can be inspected again")
        case .nothing:
            break
        }
    }

    /// Does nothing while a disconnect is waiting to be confirmed: the new
    /// process would see the keyboard gone at startup and switch at once,
    /// skipping `disconnectDelay`. The replacement is reported again on the
    /// next check, so the restart is only put off.
    private func restart(_ reason: String) {
        guard watcher?.hasPendingDisconnect != true else { return }
        log("\(reason); exiting. Under launchd the process starts again at once; in a terminal, run it again")
        exit(0)
    }
}
