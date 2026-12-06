import Foundation

/// Size-capped rotation for a log file that descriptors write to directly
/// (stdout and stderr under launchd). On rotation the file is renamed to
/// `<name>.1`, replacing the previous one, and a fresh file is dup2'ed onto
/// every descriptor, so the logs take at most about 2 × `maxBytes`.
public struct LogRotator: Sendable {
    public let url: URL
    public let maxBytes: UInt64
    public let descriptors: [Int32]

    /// Opens a fresh log file for appending and returns its descriptor, or -1
    /// with `errno` set. Replaced in tests, to make exactly this step fail.
    var openLog: @Sendable (_ path: String) -> Int32 = { open($0, O_WRONLY | O_CREAT | O_APPEND, 0o644) }

    public init(url: URL, maxBytes: UInt64, descriptors: [Int32]) {
        self.url = url
        self.maxBytes = maxBytes
        self.descriptors = descriptors
    }

    public var backupURL: URL { url.appendingPathExtension("1") }

    /// Rotates when the first descriptor writes to `url` and the file is over
    /// the limit. Does nothing when it points elsewhere, e.g. a terminal.
    ///
    /// A descriptor on a file that has been deleted is treated as the log
    /// cleared with `rm`: output would go on into a file nobody can see, with
    /// no size cap, so a new file is started under the log's name.
    @discardableResult
    public func rotateIfNeeded() throws -> Bool {
        guard let fd = descriptors.first else { return false }
        var out = stat()
        guard fstat(fd, &out) == 0 else { return false }
        if (out.st_mode & S_IFMT) == S_IFREG, out.st_nlink == 0 {
            try redirectToNewFile(beforeFirstRedirect: {})
            return true
        }
        var file = stat()
        guard stat(url.path, &file) == 0,
              out.st_dev == file.st_dev, out.st_ino == file.st_ino,
              UInt64(out.st_size) > maxBytes else { return false }
        try rotate()
        return true
    }

    private func rotate() throws {
        let fm = FileManager.default
        if fm.fileExists(atPath: backupURL.path) { try fm.removeItem(at: backupURL) }
        try fm.moveItem(at: url, to: backupURL)

        // The descriptors now point at the renamed file; swap in a fresh one.
        // If that fails before any descriptor has moved, the log goes back
        // under its name. Left as the backup, it would keep receiving output
        // with rotateIfNeeded never matching it again, and grow without bound.
        try redirectToNewFile(beforeFirstRedirect: {
            try? FileManager.default.moveItem(at: backupURL, to: url)
        })
    }

    /// Points every descriptor at a new file under `url`. `undo` runs when
    /// this fails before the first descriptor has moved; after that,
    /// rotateIfNeeded keeps working off the new file, so nothing needs undoing.
    private func redirectToNewFile(beforeFirstRedirect undo: () -> Void) throws {
        let fd = openLog(url.path)
        guard fd >= 0 else {
            let code = errno
            undo()
            throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
        }
        defer { close(fd) }
        for (index, target) in descriptors.enumerated() where dup2(fd, target) < 0 {
            let code = errno
            if index == 0 {
                try? FileManager.default.removeItem(at: url)
                undo()
            }
            throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
        }
    }
}
