/// What a running watcher does when its config file has new contents. The
/// config is never swapped in place: a usable new one restarts the process,
/// an unusable one leaves the old settings running.
public struct ConfigReload: Sendable {
    public enum Step: Equatable, Sendable {
        case restart
        /// The new contents mean the same settings, e.g. only a comment changed.
        case keep
        /// Write `message` to the log and show `notification`, if any.
        case report(message: String, notification: NotificationText?)
    }

    private let current: Config
    private let path: String
    private var notified = false

    public init(current: Config, path: String) {
        self.current = current
        self.path = path
    }

    /// An unusable file is notified about once; the next notification can
    /// come only after the file was usable in between.
    public mutating func evaluate(_ load: ConfigLoad) -> Step {
        switch load {
        case let .loaded(config):
            notified = false
            return config == current ? .keep : .restart
        case .missing:
            return .report(message: "Config \(path) is gone; still running with the previous settings",
                           notification: nil)
        case let .invalid(reason):
            let notification = notified ? nil : invalidConfigNotification(path: path, reason: reason)
            notified = true
            return .report(
                message: "Config \(path) changed but is not usable: \(reason); still running with the previous settings",
                notification: notification)
        }
    }
}
