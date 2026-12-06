import Foundation
import MachO

import SwitcherCore

/// The path this process was started with, made absolute. Symlinks are
/// deliberately not resolved: after `brew upgrade` the stable link in `bin`
/// is the same path leading to a new file, and that is what has to be noticed.
func currentExecutablePath() -> String? {
    var size: UInt32 = 0
    _ = _NSGetExecutablePath(nil, &size)   // fails on purpose; reports the size needed
    var buffer = [CChar](repeating: 0, count: Int(size))
    guard _NSGetExecutablePath(&buffer, &size) == 0 else { return nil }
    return URL(fileURLWithPath: String(cString: buffer)).path
}

// Holds the default config file and the instance lock. The lock always goes
// here, even with --config: two watchers get in each other's way whatever
// configs they read.
let configDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent(Config.directoryInHome)

func configURL(override path: String?) -> URL {
    guard let path else { return configDirectoryURL.appendingPathComponent(Config.fileName) }
    return URL(fileURLWithPath: path).standardizedFileURL
}
