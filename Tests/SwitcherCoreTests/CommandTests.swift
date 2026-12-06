import Testing

@testable import SwitcherCore

@Suite struct CommandTests {
    @Test func noArgumentsIsAnError() {
        // The watcher must never start by accident.
        #expect(parseCommand([]) == .failure(.missingCommand))
    }

    @Test func runWithoutConfigPath() {
        #expect(parseCommand(["run"]) == .success(.run(configPath: nil)))
    }

    @Test func runWithConfigPath() {
        #expect(parseCommand(["run", "--config", "/tmp/c.json5"]) == .success(.run(configPath: "/tmp/c.json5")))
    }

    @Test func configWithAndWithoutPath() {
        #expect(parseCommand(["config"]) == .success(.config(configPath: nil)))
        #expect(parseCommand(["config", "--config", "c.json5"]) == .success(.config(configPath: "c.json5")))
    }

    @Test func commandsWithoutOptions() {
        #expect(parseCommand(["plist"]) == .success(.plist))
        #expect(parseCommand(["keyboards"]) == .success(.keyboards))
        #expect(parseCommand(["sources"]) == .success(.sources))
    }

    @Test(arguments: ["version", "--version"])
    func versionSpellings(name: String) {
        #expect(parseCommand([name]) == .success(.version))
    }

    @Test(arguments: ["help", "-h", "--help"])
    func helpSpellings(name: String) {
        #expect(parseCommand([name]) == .success(.help))
    }

    @Test(arguments: ["bogus", "--list", "--sources", ""])
    func unknownCommand(name: String) {
        #expect(parseCommand([name]) == .failure(.unknownCommand(name)))
    }

    @Test(arguments: [["run", "--config"], ["run", "--config", ""], ["config", "--config"]])
    func configOptionNeedsAValue(arguments: [String]) {
        #expect(parseCommand(arguments) == .failure(.missingValue(option: "--config")))
    }

    @Test func extraArgumentsAreRejected() {
        #expect(parseCommand(["run", "extra"]) == .failure(.unexpectedArgument("extra")))
        #expect(parseCommand(["run", "--config", "a", "b"]) == .failure(.unexpectedArgument("b")))
        #expect(parseCommand(["plist", "--config", "a"]) == .failure(.unexpectedArgument("--config")))
        #expect(parseCommand(["version", "now"]) == .failure(.unexpectedArgument("now")))
    }

    @Test func errorMessages() {
        #expect(CommandError.missingCommand.message == "missing command")
        #expect(CommandError.unknownCommand("bogus").message == "unknown command \"bogus\"")
        #expect(CommandError.unexpectedArgument("extra").message == "unexpected argument \"extra\"")
        #expect(CommandError.missingValue(option: "--config").message == "--config needs a value")
    }

    @Test(arguments: ["run", "plist", "keyboards", "sources", "config", "version", "help", "--config"])
    func usageMentions(word: String) {
        #expect(usageText.contains(word))
    }
}
