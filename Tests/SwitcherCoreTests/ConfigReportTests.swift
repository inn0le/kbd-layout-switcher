import Testing

@testable import SwitcherCore

@Suite struct ConfigReportTests {
    let path = "/home/config.json5"
    let config = Config(
        keyboard: .init(vendorID: 0x1234, productID: 0xAB),
        sources: .init(connected: "org.example.keyboardlayout.custom", disconnected: "com.apple.keylayout.Dvorak"),
        notifications: false,
        disconnectDelay: 2.5
    )
    let installed = LayoutState(installed: true, enabled: true)
    let disabled = LayoutState(installed: true, enabled: false)
    let absent = LayoutState(installed: false, enabled: false)

    func report(connected: LayoutState, disconnected: LayoutState, keyboard: Bool = true) -> ConfigReport {
        configReport(path: path, load: .loaded(config)) { _ in
            SystemState(keyboardConnected: keyboard, connectedLayout: connected, disconnectedLayout: disconnected)
        }
    }

    @Test func workingSetup() {
        // The Apple layout is disabled while the keyboard is connected; that is normal.
        let result = report(connected: installed, disconnected: disabled)
        #expect(result.ok)
        #expect(result.lines == [
            "Config /home/config.json5: valid",
            "Keyboard 0x1234:0x00AB: connected",
            "Layout while connected: org.example.keyboardlayout.custom (enabled)",
            "Layout while disconnected: com.apple.keylayout.Dvorak (not enabled now; it is enabled when needed)",
            "Notifications: off",
            "Disconnect delay: 2.5 s",
        ])
    }

    @Test func disconnectedKeyboardIsNotAProblem() {
        let result = report(connected: installed, disconnected: installed, keyboard: false)
        #expect(result.ok)
        #expect(result.lines[1] == "Keyboard 0x1234:0x00AB: not connected")
    }

    @Test func thirdPartyLayoutNotEnabledIsAProblemWithAHint() {
        let result = report(connected: disabled, disconnected: installed)
        #expect(!result.ok)
        #expect(result.lines[2] == "Layout while connected: org.example.keyboardlayout.custom "
            + "(not enabled; add it in System Settings > Keyboard > Input Sources, then reconnect the keyboard)")
    }

    @Test func layoutNotInstalledIsAProblem() {
        let result = report(connected: installed, disconnected: absent)
        #expect(!result.ok)
        #expect(result.lines[3] == "Layout while disconnected: com.apple.keylayout.Dvorak "
            + "(not installed; check the ID with `kbd-layout-switcher sources`)")
    }

    @Test func missingConfigSaysHowToCreateIt() {
        let result = configReport(path: path, load: .missing) { _ in
            Issue.record("the system must not be queried without a config")
            return SystemState(keyboardConnected: false, connectedLayout: absent, disconnectedLayout: absent)
        }
        #expect(!result.ok)
        #expect(result.lines.first == "Config /home/config.json5: not found")
        #expect(result.lines.count == 2)
    }

    @Test func invalidConfigShowsTheReason() {
        let result = configReport(path: path, load: .invalid("unknown key keyboard.vendorId")) { _ in
            Issue.record("the system must not be queried without a config")
            return SystemState(keyboardConnected: false, connectedLayout: absent, disconnectedLayout: absent)
        }
        #expect(!result.ok)
        #expect(result.text == "Config /home/config.json5: unknown key keyboard.vendorId")
    }
}
