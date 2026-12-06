import Testing

@testable import SwitcherCore

@Suite struct ConfigReloadTests {
    let path = "/home/config.json5"
    let current = Config(keyboard: .init(vendorID: 1, productID: 2),
                         sources: .init(connected: "a", disconnected: "b"))

    func reload() -> ConfigReload {
        ConfigReload(current: current, path: path)
    }

    @Test func differentSettingsRestart() {
        var changed = current
        changed.disconnectDelay = 5
        var reload = reload()
        #expect(reload.evaluate(.loaded(changed)) == .restart)
    }

    @Test func sameSettingsAreKept() {
        // E.g. only a comment or the formatting changed.
        var reload = reload()
        #expect(reload.evaluate(.loaded(current)) == .keep)
    }

    @Test func unusableFileKeepsRunningAndNotifiesOnce() {
        var reload = reload()
        #expect(reload.evaluate(.invalid("sources is missing")) == .report(
            message: "Config /home/config.json5 changed but is not usable: sources is missing; "
                + "still running with the previous settings",
            notification: NotificationText(title: "Config is not valid",
                                           body: "sources is missing. Fix /home/config.json5")))
        #expect(reload.evaluate(.invalid("keyboard is missing")) == .report(
            message: "Config /home/config.json5 changed but is not usable: keyboard is missing; "
                + "still running with the previous settings",
            notification: nil))
    }

    @Test func notifiesAgainAfterTheFileWasUsableInBetween() {
        var reload = reload()
        _ = reload.evaluate(.invalid("sources is missing"))
        _ = reload.evaluate(.loaded(current))
        guard case let .report(_, notification) = reload.evaluate(.invalid("sources is missing")) else {
            Issue.record("expected a report")
            return
        }
        #expect(notification != nil)
    }

    @Test func missingFileKeepsRunningWithoutNotification() {
        var reload = reload()
        #expect(reload.evaluate(.missing) == .report(
            message: "Config /home/config.json5 is gone; still running with the previous settings",
            notification: nil))
    }
}
