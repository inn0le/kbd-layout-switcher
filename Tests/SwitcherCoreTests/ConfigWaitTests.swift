import Testing

@testable import SwitcherCore

@Suite struct ConfigWaitTests {
    let path = "/home/config.json5"
    let config = Config(keyboard: .init(vendorID: 1, productID: 2),
                        sources: .init(connected: "a", disconnected: "b"))

    @Test func usableConfigStartsRightAway() {
        var wait = ConfigWait(path: path)
        #expect(wait.observe(.loaded(config)) == .start(config))
    }

    @Test func missingFileIsLoggedOnceAndNeverNotified() {
        // A missing file is what a fresh install looks like.
        var wait = ConfigWait(path: path)
        #expect(wait.observe(.missing)
            == .report(message: "No config at /home/config.json5, waiting for it", notification: nil))
        #expect(wait.observe(.missing) == .nothing)
        #expect(wait.observe(.loaded(config)) == .start(config))
    }

    @Test func invalidFileIsLoggedAndNotifiedOnce() {
        var wait = ConfigWait(path: path)
        #expect(wait.observe(.invalid("sources is missing")) == .report(
            message: "Config /home/config.json5 is not usable: sources is missing; waiting for a fix",
            notification: NotificationText(title: "Config is not valid",
                                           body: "sources is missing. Fix /home/config.json5")))
        #expect(wait.observe(.invalid("sources is missing")) == .nothing)
    }

    @Test func nextProblemIsLoggedButNotNotifiedAgain() {
        var wait = ConfigWait(path: path)
        _ = wait.observe(.invalid("sources is missing"))
        #expect(wait.observe(.invalid("keyboard is missing")) == .report(
            message: "Config /home/config.json5 is not usable: keyboard is missing; waiting for a fix",
            notification: nil))
    }

    @Test func fileThatDisappearsIsReportedAgain() {
        var wait = ConfigWait(path: path)
        _ = wait.observe(.invalid("sources is missing"))
        #expect(wait.observe(.missing)
            == .report(message: "No config at /home/config.json5, waiting for it", notification: nil))
    }

    @Test func invalidAfterMissingIsNotified() {
        var wait = ConfigWait(path: path)
        _ = wait.observe(.missing)
        guard case let .report(_, notification) = wait.observe(.invalid("sources is missing")) else {
            Issue.record("expected a report")
            return
        }
        #expect(notification != nil)
    }
}
