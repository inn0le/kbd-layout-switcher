/// Turns HID interface add/remove events into layout-switch decisions.
///
/// A keyboard often shows up as several HID interfaces, so it counts as
/// connected while any of them is present. Disconnects are not applied right
/// away: on `.scheduleDisconnect` the caller calls `confirmDisconnect()` after
/// a delay, and cancels that call on every new `update`, so a quick
/// drop-and-return (firmware flash, hub hiccup, wake from sleep) switches nothing.
public struct ConnectionTracker: Sendable {
    public enum Action: Equatable, Sendable {
        case none
        case apply(connected: Bool, isStartup: Bool)
        case scheduleDisconnect
    }

    private var interfaces = Set<UInt64>()
    private var applied: Bool?

    public init() {}

    public mutating func update(added: [UInt64] = [], removed: [UInt64] = []) -> Action {
        interfaces.formUnion(added)
        interfaces.subtract(removed)
        let isConnected = !interfaces.isEmpty
        guard let applied else {
            self.applied = isConnected
            return .apply(connected: isConnected, isStartup: true)
        }
        if isConnected == applied { return .none }
        if isConnected {
            self.applied = true
            return .apply(connected: true, isStartup: false)
        }
        return .scheduleDisconnect
    }

    public mutating func confirmDisconnect() -> Action {
        guard interfaces.isEmpty, applied == true else { return .none }
        applied = false
        return .apply(connected: false, isStartup: false)
    }
}
