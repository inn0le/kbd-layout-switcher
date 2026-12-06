import Foundation

import SwitcherCore

// Rotate the log to .log.1 past this size.
private let maxLogBytes: UInt64 = 1_000_000

private let logPathInHome = "Library/Logs/\(LaunchAgent.label).log"

// The log path as shown to the user.
let logDisplayPath = "~/" + logPathInHome

// launchd points both stdout and stderr at this file (the `plist` command
// writes it into the agent definition), so crash messages land there too.
let logFileURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(logPathInHome)

// Run from a terminal, nothing is rotated.
private let logRotator = LogRotator(
    url: logFileURL,
    maxBytes: maxLogBytes,
    descriptors: [STDOUT_FILENO, STDERR_FILENO]
)

func log(_ msg: String) {
    print("[\(Date())] \(msg)")
    fflush(stdout)
    rotateLog()
}

// For a message that ends `run` before it did anything. It goes to stderr,
// as an error should in a terminal. Under launchd stderr is the log file too,
// and an agent that fails this way is started again every 10 seconds, so the
// line counts towards rotation like any other.
func logFailure(_ msg: String) {
    fputs("kbd-layout-switcher: \(msg)\n", stderr)
    rotateLog()
}

private func rotateLog() {
    do {
        try logRotator.rotateIfNeeded()
    } catch {
        print("[\(Date())] Log rotation failed: \(error)")
        fflush(stdout)
    }
}

// Shows a macOS notification via osascript (a bare CLI binary can't use
// UNUserNotificationCenter). Text is passed as arguments, so no escaping needed.
// Whether the user wants notifications is the caller's business: this must
// work before any config has been read, to report a broken one.
func notify(_ text: NotificationText) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
    p.arguments = ["-e", "on run argv",
                   "-e", "display notification (item 2 of argv) with title (item 1 of argv)",
                   "-e", "end run",
                   text.title, text.body]
    do { try p.run() } catch { log("Notification failed: \(error)") }
}
