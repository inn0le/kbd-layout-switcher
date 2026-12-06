// Enables one input source and disables another when a specific keyboard
// is connected, and reverses it when the keyboard is disconnected.
// The decisions live in SwitcherCore; this target only talks to macOS.
//
// Only command dispatch belongs here. Globals declared in this file would be
// initialized in statement order, so code in other files could read them too
// early; anywhere else they are initialized lazily.

import Foundation

import SwitcherCore

switch parseCommand(Array(CommandLine.arguments.dropFirst())) {
case .failure(.missingCommand):
    fputs(usageText + "\n", stderr)
    exit(usageExitCode)
case let .failure(error):
    fputs("kbd-layout-switcher: \(error.message)\n\n\(usageText)\n", stderr)
    exit(usageExitCode)
case .success(.help):
    print(usageText)
case .success(.version):
    print(version)
case .success(.keyboards):
    exit(listKeyboards())
case .success(.sources):
    exit(listSources())
case let .success(.run(configPath)):
    runCommand(configPath: configPath)
case let .success(.config(configPath)):
    exit(configCommand(configPath: configPath))
case .success(.plist):
    exit(plistCommand())
}
