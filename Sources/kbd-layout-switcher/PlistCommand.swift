import Foundation

import SwitcherCore

/// The `plist` command: prints the launchd agent definition and returns the
/// exit status. It writes no file and doesn't talk to launchd; installing the
/// agent is the user's two commands.
func plistCommand() -> Int32 {
    // The path the command was started by, symlinks left as they are: after a
    // Homebrew install that is the stable link in bin, not a versioned
    // directory that the next upgrade removes.
    guard let program = currentExecutablePath() else {
        fputs("kbd-layout-switcher plist: cannot find the path of this program\n", stderr)
        return 1
    }
    do {
        print(try LaunchAgent(program: program, logPath: logFileURL.path).render(), terminator: "")
        return 0
    } catch {
        fputs("kbd-layout-switcher plist: \(error.message)\n", stderr)
        return 1
    }
}
