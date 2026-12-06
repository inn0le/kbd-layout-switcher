import Testing

@testable import SwitcherCore

@Suite struct ConnectionTrackerTests {
    /// A tracker that has already applied "connected" with two HID interfaces.
    func connectedTracker() -> ConnectionTracker {
        var t = ConnectionTracker()
        _ = t.update(added: [1, 2])
        return t
    }

    @Test func startupWithoutKeyboard() {
        var t = ConnectionTracker()
        #expect(t.update() == .apply(connected: false, isStartup: true))
    }

    @Test func startupWithKeyboard() {
        var t = ConnectionTracker()
        #expect(t.update(added: [1, 2]) == .apply(connected: true, isStartup: true))
    }

    @Test func startupSecondDrainChangesNothing() {
        var t = ConnectionTracker()
        _ = t.update(added: [1])
        #expect(t.update(removed: []) == .none)
    }

    @Test func losingOneOfSeveralInterfacesIsIgnored() {
        var t = connectedTracker()
        #expect(t.update(removed: [1]) == .none)
    }

    @Test func disconnectIsDeferredThenConfirmed() {
        var t = connectedTracker()
        #expect(t.update(removed: [1, 2]) == .scheduleDisconnect)
        #expect(t.confirmDisconnect() == .apply(connected: false, isStartup: false))
    }

    @Test func quickReconnectCancelsDisconnect() {
        var t = connectedTracker()
        #expect(t.update(removed: [1, 2]) == .scheduleDisconnect)
        #expect(t.update(added: [3]) == .none)
        #expect(t.confirmDisconnect() == .none)
    }

    @Test func reconnectAfterConfirmedDisconnect() {
        var t = connectedTracker()
        _ = t.update(removed: [1, 2])
        _ = t.confirmDisconnect()
        #expect(t.update(added: [3]) == .apply(connected: true, isStartup: false))
    }

    @Test func confirmWithoutPendingDisconnectDoesNothing() {
        var t = ConnectionTracker()
        _ = t.update()
        #expect(t.confirmDisconnect() == .none)
    }

    @Test func confirmBeforeStartupDoesNothing() {
        var t = ConnectionTracker()
        #expect(t.confirmDisconnect() == .none)
    }
}
