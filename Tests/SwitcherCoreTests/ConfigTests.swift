import Foundation
import Testing

@testable import SwitcherCore

@Suite struct ConfigTests {
    let expected = Config(
        keyboard: .init(vendorID: 0x1234, productID: 0xABCD),
        sources: .init(connected: "org.example.keyboardlayout.custom", disconnected: "com.apple.keylayout.Dvorak"),
        notifications: false,
        disconnectDelay: 2.5
    )

    func decode(_ text: String) throws(ConfigError) -> Config {
        try Config.decode(Data(text.utf8))
    }

    /// The body of a config with valid required keys, plus `extra` at the top level.
    func valid(_ extra: String = "") -> String {
        """
        {
          keyboard: { vendorID: 1, productID: 2 },
          sources: { connected: "a", disconnected: "b" },
          \(extra)
        }
        """
    }

    // The JSON5 features the documented example relies on. If Foundation drops
    // one of them, this is the test that says so.
    @Test func json5FeaturesOfTheExample() throws {
        let config = try decode("""
            {
              // line comment
              keyboard: { vendorID: 0x1234, productID: 0xABCD },
              /* block
                 comment */
              sources: {
                connected: "org.example.keyboardlayout.custom",
                disconnected: 'com.apple.keylayout.Dvorak',
              },
              notifications: false,
              disconnectDelay: 2.5,
            }
            """)
        #expect(config == expected)
    }

    @Test func plainJSONIsAccepted() throws {
        let config = try decode("""
            {
              "keyboard": { "vendorID": 4660, "productID": 43981 },
              "sources": {
                "connected": "org.example.keyboardlayout.custom",
                "disconnected": "com.apple.keylayout.Dvorak"
              },
              "notifications": false,
              "disconnectDelay": 2.5
            }
            """)
        #expect(config == expected)
    }

    @Test func optionalKeysHaveDefaults() throws {
        let config = try decode(valid())
        #expect(config.notifications == true)
        #expect(config.disconnectDelay == 1.0)
    }

    @Test func wholeNumberDelayIsAccepted() throws {
        #expect(try decode(valid("disconnectDelay: 0")).disconnectDelay == 0)
        #expect(try decode(valid("disconnectDelay: 60")).disconnectDelay == 60)
    }

    @Test func idBoundsAreAccepted() throws {
        let config = try decode("""
            { keyboard: { vendorID: 0, productID: 0xFFFF }, sources: { connected: "a", disconnected: "b" } }
            """)
        #expect(config.keyboard == .init(vendorID: 0, productID: 0xFFFF))
    }

    @Test(arguments: ["\"0x1234\"", "\"4660\"", "12.5", "true", "null", "[1]"])
    func idMustBeAWholeNumber(value: String) {
        #expect(throws: ConfigError.wrongType(key: "keyboard.vendorID", expected: "a whole number")) {
            try decode("""
                { keyboard: { vendorID: \(value), productID: 2 }, sources: { connected: "a", disconnected: "b" } }
                """)
        }
    }

    @Test(arguments: ["-1", "0x10000", "65536"])
    func idMustFitSixteenBits(value: String) {
        #expect(throws: ConfigError.outOfRange(key: "keyboard.productID", allowed: "0...0xFFFF")) {
            try decode("""
                { keyboard: { vendorID: 1, productID: \(value) }, sources: { connected: "a", disconnected: "b" } }
                """)
        }
    }

    @Test func layoutMustBeAString() {
        #expect(throws: ConfigError.wrongType(key: "sources.connected", expected: "a string")) {
            try decode("""
                { keyboard: { vendorID: 1, productID: 2 }, sources: { connected: 5, disconnected: "b" } }
                """)
        }
    }

    @Test func layoutMustNotBeEmpty() {
        #expect(throws: ConfigError.emptyValue(key: "sources.disconnected")) {
            try decode("""
                { keyboard: { vendorID: 1, productID: 2 }, sources: { connected: "a", disconnected: "" } }
                """)
        }
    }

    @Test func layoutsMustDiffer() {
        #expect(throws: ConfigError.sameSources) {
            try decode("""
                { keyboard: { vendorID: 1, productID: 2 }, sources: { connected: "a", disconnected: "a" } }
                """)
        }
    }

    @Test(arguments: ["-0.1", "60.5", "NaN", "Infinity"])
    func delayMustBeInRange(value: String) {
        #expect(throws: ConfigError.outOfRange(key: "disconnectDelay", allowed: "0...60")) {
            try decode(valid("disconnectDelay: \(value)"))
        }
    }

    @Test func delayMustBeANumber() {
        #expect(throws: ConfigError.wrongType(key: "disconnectDelay", expected: "a number")) {
            try decode(valid("disconnectDelay: \"1\""))
        }
    }

    @Test(arguments: ["1", "\"yes\"", "null"])
    func notificationsMustBeABoolean(value: String) {
        #expect(throws: ConfigError.wrongType(key: "notifications", expected: "true or false")) {
            try decode(valid("notifications: \(value)"))
        }
    }

    @Test func unknownTopLevelKeyIsAnError() {
        // A typo must not silently fall back to the default.
        #expect(throws: ConfigError.unknownKey("notification")) {
            try decode(valid("notification: false"))
        }
    }

    @Test func unknownNestedKeyIsAnError() {
        #expect(throws: ConfigError.unknownKey("keyboard.vendorId")) {
            try decode("""
                { keyboard: { vendorId: 1, productID: 2 }, sources: { connected: "a", disconnected: "b" } }
                """)
        }
    }

    @Test func missingKeysAreNamed() {
        #expect(throws: ConfigError.missingKey("keyboard")) {
            try decode("{ sources: { connected: \"a\", disconnected: \"b\" } }")
        }
        #expect(throws: ConfigError.missingKey("sources")) {
            try decode("{ keyboard: { vendorID: 1, productID: 2 } }")
        }
        #expect(throws: ConfigError.missingKey("keyboard.productID")) {
            try decode("{ keyboard: { vendorID: 1 }, sources: { connected: \"a\", disconnected: \"b\" } }")
        }
        #expect(throws: ConfigError.missingKey("sources.disconnected")) {
            try decode("{ keyboard: { vendorID: 1, productID: 2 }, sources: { connected: \"a\" } }")
        }
    }

    @Test func nestedValueMustBeAnObject() {
        #expect(throws: ConfigError.wrongType(key: "keyboard", expected: "an object")) {
            try decode("{ keyboard: 5, sources: { connected: \"a\", disconnected: \"b\" } }")
        }
    }

    @Test(arguments: ["[]", "5", "\"text\""])
    func fileMustContainAnObject(text: String) {
        #expect(throws: ConfigError.wrongType(key: "", expected: "an object")) {
            try decode(text)
        }
    }

    @Test(arguments: ["", "{", "{ keyboard: }", "not json"])
    func brokenSyntaxIsReported(text: String) {
        #expect {
            try decode(text)
        } throws: { error in
            guard case .syntax = error as? ConfigError else { return false }
            return true
        }
    }

    @Test func messagesNameTheKey() {
        #expect(ConfigError.missingKey("keyboard.vendorID").message == "keyboard.vendorID is missing")
        #expect(ConfigError.unknownKey("keyboard.vendorId").message == "unknown key keyboard.vendorId")
        #expect(ConfigError.wrongType(key: "notifications", expected: "true or false").message
            == "notifications must be true or false")
        #expect(ConfigError.wrongType(key: "", expected: "an object").message == "the file must contain an object")
        #expect(ConfigError.outOfRange(key: "disconnectDelay", allowed: "0...60").message
            == "disconnectDelay must be in 0...60")
        #expect(ConfigError.emptyValue(key: "sources.connected").message == "sources.connected must not be empty")
        #expect(ConfigError.syntax("oops").message == "not valid JSON5: oops")
    }
}

@Suite struct ConfigLoadTests {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("kbd-layout-switcher-tests-\(UUID().uuidString)")

    func file(_ text: String?) throws -> URL {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("config.json5")
        if let text { try Data(text.utf8).write(to: url) }
        return url
    }

    @Test func missingFile() throws {
        let url = try file(nil)
        defer { try? FileManager.default.removeItem(at: directory) }
        #expect(loadConfig(at: url) == .missing)
    }

    @Test func validFile() throws {
        let url = try file("{ keyboard: { vendorID: 1, productID: 2 }, sources: { connected: \"a\", disconnected: \"b\" } }")
        defer { try? FileManager.default.removeItem(at: directory) }
        #expect(loadConfig(at: url) == .loaded(Config(
            keyboard: .init(vendorID: 1, productID: 2),
            sources: .init(connected: "a", disconnected: "b"))))
    }

    @Test func invalidFileCarriesTheReason() throws {
        let url = try file("{ keyboard: { vendorID: 1, productID: 2 } }")
        defer { try? FileManager.default.removeItem(at: directory) }
        #expect(loadConfig(at: url) == .invalid("sources is missing"))
    }

    @Test func unreadablePathIsInvalidNotMissing() throws {
        // A directory where the file should be: it exists, but can't be read.
        let url = try file(nil)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        guard case let .invalid(reason) = loadConfig(at: url) else {
            Issue.record("expected .invalid, got \(loadConfig(at: url))")
            return
        }
        #expect(reason.hasPrefix("cannot be read: "))
        #expect(!reason.hasSuffix("."))
    }

    @Test func reasonsFromFoundationLoseTheirFinalPeriod() throws {
        // The reason is embedded into longer messages: "<reason>. Fix <path>".
        let url = try file("{ keyboard: }")
        defer { try? FileManager.default.removeItem(at: directory) }
        guard case let .invalid(reason) = loadConfig(at: url) else {
            Issue.record("expected .invalid, got \(loadConfig(at: url))")
            return
        }
        #expect(reason.hasPrefix("not valid JSON5: "))
        #expect(!reason.hasSuffix("."))
    }
}
