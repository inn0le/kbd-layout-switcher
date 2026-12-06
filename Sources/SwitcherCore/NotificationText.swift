/// Title and body of a notification shown to the user.
public struct NotificationText: Equatable, Sendable {
    public var title: String
    public var body: String

    public init(title: String, body: String) {
        self.title = title
        self.body = body
    }
}

/// Shown after a switch that followed the keyboard being connected or
/// disconnected. `layoutName` is the display name of the layout switched to.
public func switchNotification(connected: Bool, layoutName: String) -> NotificationText {
    NotificationText(title: connected ? "Keyboard connected" : "Keyboard disconnected",
                     body: "Layout: \(layoutName)")
}

/// Shown when the config file exists but can't be used.
public func invalidConfigNotification(path: String, reason: String) -> NotificationText {
    NotificationText(title: "Config is not valid", body: "\(reason). Fix \(path)")
}

/// Shown when a switch fails. The ID rather than the display name: a layout
/// that can't be found has no name to show.
public func failureNotification(layoutID: String, logPath: String) -> NotificationText {
    NotificationText(title: "Layout switch failed",
                     body: "Could not switch to \(layoutID). See \(logPath)")
}
