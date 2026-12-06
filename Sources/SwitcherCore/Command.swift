/// A parsed command line, without the program name.
public enum Command: Equatable, Sendable {
    /// Watch the keyboard. `configPath` replaces the default config location.
    case run(configPath: String?)
    case plist
    case keyboards
    case sources
    case config(configPath: String?)
    case version
    case help
}

public enum CommandError: Error, Equatable, Sendable {
    case missingCommand
    case unknownCommand(String)
    case unexpectedArgument(String)
    case missingValue(option: String)

    public var message: String {
        switch self {
        case .missingCommand: "missing command"
        case let .unknownCommand(name): "unknown command \"\(name)\""
        case let .unexpectedArgument(argument): "unexpected argument \"\(argument)\""
        case let .missingValue(option): "\(option) needs a value"
        }
    }
}

/// Exit status for a command line that can't be parsed: EX_USAGE from sysexits.h.
public let usageExitCode: Int32 = 64

public let usageText = """
    kbd-layout-switcher swaps one keyboard layout for another while a specific
    keyboard is connected.

    Usage:
      kbd-layout-switcher <command> [--config <path>]

    Commands:
      run        watch the keyboard and switch layouts
      plist      print a launchd agent definition to stdout
      keyboards  list connected keyboards with their IDs
      sources    list input source IDs
      config     check the config file and the layouts it names
      version    print the version
      help       print this text

    --config <path> is accepted by run and config. The default is
    ~/.config/kbd-layout-switcher/config.json5.
    """

/// Parses the arguments after the program name. There is no default command:
/// an empty list is an error, so the watcher never starts by accident.
public func parseCommand(_ arguments: [String]) -> Result<Command, CommandError> {
    guard let name = arguments.first else { return .failure(.missingCommand) }
    let rest = Array(arguments.dropFirst())
    switch name {
    case "run": return configPath(in: rest).map { Command.run(configPath: $0) }
    case "config": return configPath(in: rest).map { Command.config(configPath: $0) }
    case "plist": return bare(.plist, rest)
    case "keyboards": return bare(.keyboards, rest)
    case "sources": return bare(.sources, rest)
    case "version", "--version": return bare(.version, rest)
    case "help", "-h", "--help": return .success(.help)
    default: return .failure(.unknownCommand(name))
    }
}

private func bare(_ command: Command, _ rest: [String]) -> Result<Command, CommandError> {
    if let extra = rest.first { return .failure(.unexpectedArgument(extra)) }
    return .success(command)
}

private func configPath(in rest: [String]) -> Result<String?, CommandError> {
    guard let first = rest.first else { return .success(nil) }
    guard first == "--config" else { return .failure(.unexpectedArgument(first)) }
    guard rest.count > 1, !rest[1].isEmpty else { return .failure(.missingValue(option: "--config")) }
    if rest.count > 2 { return .failure(.unexpectedArgument(rest[2])) }
    return .success(rest[1])
}
