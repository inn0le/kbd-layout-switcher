import Foundation

public enum InstanceLockError: Error, Equatable, Sendable {
    /// Another process holds the lock. `pid` comes from the `.pid` file and is
    /// nil when that can't be read: flock itself doesn't name the owner.
    case held(pid: Int32?)
    case failed(String)

    public var message: String {
        switch self {
        case let .held(pid?): "already running as process \(pid)"
        case .held(nil): "already running"
        case let .failed(reason): reason
        }
    }
}

/// An exclusive advisory lock on a directory, so that only one watcher runs.
///
/// The directory is locked rather than a file in it: editors save by renaming
/// a new file into place, which would leave a lock on a file behind. The
/// kernel drops the lock when the process exits, however it exits.
public struct InstanceLock: Sendable {
    public static let pidFileName = ".pid"

    public let directory: URL
    private let descriptor: Int32

    public var pidFileURL: URL { directory.appendingPathComponent(Self.pidFileName) }

    /// Creates the directory if needed, locks it without blocking, and records
    /// `pid` in the `.pid` file.
    public static func acquire(directory: URL, pid: Int32 = getpid()) throws(InstanceLockError) -> InstanceLock {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        } catch {
            throw .failed("creating \(directory.path): \(error.localizedDescription)")
        }
        // Symlinks are followed: a config directory is often a link into a
        // dotfiles repository. O_CLOEXEC keeps the lock out of child processes.
        // errno is copied right after each failing call: building the message
        // runs other code, which may overwrite it.
        let descriptor = open(directory.path, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        guard descriptor >= 0 else {
            let code = errno
            throw .failed(posixFailure("opening \(directory.path)", code))
        }
        guard flock(descriptor, LOCK_EX | LOCK_NB) == 0 else {
            let code = errno
            close(descriptor)
            if code == EWOULDBLOCK { throw .held(pid: readPID(in: directory)) }
            throw .failed(posixFailure("locking \(directory.path)", code))
        }
        let lock = InstanceLock(directory: directory, descriptor: descriptor)
        if let failure = lock.writePID(pid) {
            close(descriptor)
            throw failure
        }
        return lock
    }

    /// Drops the lock. The `.pid` file stays: removing it could delete the
    /// file of a process that took the lock in the meantime.
    public func release() {
        close(descriptor)
    }

    private func writePID(_ pid: Int32) -> InstanceLockError? {
        let path = pidFileURL.path
        let file = open(path, O_WRONLY | O_CREAT | O_TRUNC | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard file >= 0 else {
            let code = errno
            return .failed(posixFailure("writing \(path)", code))
        }
        defer { close(file) }
        let text = Array("\(pid)\n".utf8)
        let written = write(file, text, text.count)
        guard written == text.count else {
            let code = errno
            // A short write sets no errno; whatever is there belongs to an earlier call.
            return .failed(written < 0 ? posixFailure("writing \(path)", code) : "writing \(path): short write")
        }
        return nil
    }
}

private func readPID(in directory: URL) -> Int32? {
    let url = directory.appendingPathComponent(InstanceLock.pidFileName)
    guard let text = try? String(contentsOf: url, encoding: .utf8),
          let pid = Int32(text.trimmingCharacters(in: .whitespacesAndNewlines)), pid > 0 else { return nil }
    return pid
}

private func posixFailure(_ operation: String, _ code: Int32) -> String {
    "\(operation): \(String(cString: strerror(code)))"
}
