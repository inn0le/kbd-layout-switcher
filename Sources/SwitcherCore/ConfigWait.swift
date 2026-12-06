/// What `run` does on each look at the config file while it has no usable
/// config. It keeps waiting instead of exiting, so that under launchd a missing
/// or broken file doesn't turn into a restart loop.
public struct ConfigWait: Sendable {
    public enum Step: Equatable, Sendable {
        case start(Config)
        /// Write `message` to the log and show `notification`, if any.
        case report(message: String, notification: NotificationText?)
        case nothing
    }

    private let path: String
    private var last: ConfigLoad?
    private var notified = false

    public init(path: String) {
        self.path = path
    }

    /// Reports each distinct problem once. A missing file is never notified
    /// about: that is what a fresh install looks like. An invalid one is, but
    /// only the first time, however many edits it takes to fix it.
    public mutating func observe(_ load: ConfigLoad) -> Step {
        if case let .loaded(config) = load { return .start(config) }
        guard load != last else { return .nothing }
        last = load
        guard case let .invalid(reason) = load else {
            return .report(message: "No config at \(path), waiting for it", notification: nil)
        }
        let notification = notified ? nil : invalidConfigNotification(path: path, reason: reason)
        notified = true
        return .report(message: "Config \(path) is not usable: \(reason); waiting for a fix",
                       notification: notification)
    }
}
