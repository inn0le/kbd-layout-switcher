import Foundation
import Testing

@testable import SwitcherCore

@Suite struct LaunchAgentTests {
    let agent = LaunchAgent(program: "/opt/homebrew/bin/kbd-layout-switcher",
                            logPath: "/Users/me/Library/Logs/kbd-layout-switcher.log")

    @Test func matchesTheGoldenFile() throws {
        let url = try #require(Bundle.module.url(forResource: "agent", withExtension: "plist",
                                                 subdirectory: "Fixtures"))
        #expect(try agent.render() == String(contentsOf: url, encoding: .utf8))
    }

    @Test func isAPropertyListLaunchdCanRead() throws {
        let parsed = try PropertyListSerialization.propertyList(from: Data(agent.render().utf8), format: nil)
        let plist = try #require(parsed as? [String: Any])
        #expect(plist["Label"] as? String == "kbd-layout-switcher")
        #expect(plist["ProgramArguments"] as? [String] == ["/opt/homebrew/bin/kbd-layout-switcher", "run"])
        #expect(plist["RunAtLoad"] as? Bool == true)
        #expect(plist["KeepAlive"] as? Bool == true)
        #expect(plist["StandardOutPath"] as? String == "/Users/me/Library/Logs/kbd-layout-switcher.log")
        #expect(plist["StandardErrorPath"] as? String == "/Users/me/Library/Logs/kbd-layout-switcher.log")
        #expect(plist.count == 6)
    }

    @Test func xmlSpecialCharactersSurvive() throws {
        let odd = LaunchAgent(program: "/Users/a&b/<bin>/kbd-layout-switcher", logPath: "/Users/a&b/log")
        let parsed = try PropertyListSerialization.propertyList(from: Data(odd.render().utf8), format: nil)
        let plist = try #require(parsed as? [String: Any])
        #expect(plist["ProgramArguments"] as? [String] == ["/Users/a&b/<bin>/kbd-layout-switcher", "run"])
        #expect(plist["StandardOutPath"] as? String == "/Users/a&b/log")
    }

    @Test func pathsMustBeAbsolute() {
        // launchd runs agents with "/" as the working directory and doesn't expand "~".
        #expect(throws: LaunchAgentError.notAbsolute(name: "program", path: "bin/kbd-layout-switcher")) {
            try LaunchAgent(program: "bin/kbd-layout-switcher", logPath: "/log").render()
        }
        #expect(throws: LaunchAgentError.notAbsolute(name: "log", path: "~/Library/Logs/x.log")) {
            try LaunchAgent(program: "/bin/x", logPath: "~/Library/Logs/x.log").render()
        }
    }

    @Test func controlCharactersAreRejected() {
        #expect(throws: LaunchAgentError.notRepresentable(name: "program", path: "/bin/x\ny")) {
            try LaunchAgent(program: "/bin/x\ny", logPath: "/log").render()
        }
    }

    @Test func messages() {
        #expect(LaunchAgentError.notAbsolute(name: "log", path: "x").message == "the log path \"x\" is not absolute")
        #expect(LaunchAgentError.notRepresentable(name: "program", path: "/x").message
            == "the program path \"/x\" contains characters a property list cannot hold")
    }
}
