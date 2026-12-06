import Testing

@testable import SwitcherCore

@Suite struct NotificationTextTests {
    @Test func connectedNamesTheNewLayout() {
        #expect(switchNotification(connected: true, layoutName: "Custom")
            == NotificationText(title: "Keyboard connected", body: "Layout: Custom"))
    }

    @Test func disconnectedNamesTheNewLayout() {
        #expect(switchNotification(connected: false, layoutName: "Dvorak")
            == NotificationText(title: "Keyboard disconnected", body: "Layout: Dvorak"))
    }

    @Test func failurePointsToTheLog() {
        let text = failureNotification(layoutID: "org.example.keyboardlayout.custom",
                                       logPath: "~/Library/Logs/example.log")
        #expect(text == NotificationText(
            title: "Layout switch failed",
            body: "Could not switch to org.example.keyboardlayout.custom. See ~/Library/Logs/example.log"))
    }
}
