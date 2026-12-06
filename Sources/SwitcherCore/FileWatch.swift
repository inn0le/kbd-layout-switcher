import CryptoKit
import Foundation

/// The cheap part of a file's identity. It changes whenever the file may have
/// changed: a new inode after a rename or after a symlink was pointed
/// elsewhere, a new size or modification time after a rewrite in place.
public struct FileStamp: Equatable, Sendable {
    public var device: Int64
    public var inode: UInt64
    public var size: Int64
    public var modifiedSeconds: Int
    public var modifiedNanoseconds: Int

    public init(device: Int64, inode: UInt64, size: Int64, modifiedSeconds: Int, modifiedNanoseconds: Int) {
        self.device = device
        self.inode = inode
        self.size = size
        self.modifiedSeconds = modifiedSeconds
        self.modifiedNanoseconds = modifiedNanoseconds
    }
}

/// A file identified by its contents. The digest is what decides: a touch, or
/// a rebuild that produced the same bytes, changes the stamp and is not a new
/// version.
public struct FileVersion: Equatable, Sendable {
    public var stamp: FileStamp
    /// SHA-256 of the contents, in hex.
    public var digest: String

    public init(stamp: FileStamp, digest: String) {
        self.stamp = stamp
        self.digest = digest
    }

    /// Enough of the digest to tell two versions apart in a log.
    public var shortDigest: String { String(digest.prefix(12)) }
}

public enum FileKind: Sendable {
    case regular
    /// Also has to carry an executable bit, so that the process never gives
    /// way to a file that couldn't be started.
    case executable
}

public struct FileInspectionError: Error, Equatable, Sendable {
    public var message: String

    public init(_ message: String) {
        self.message = message
    }
}

/// Inspects the file at `path`, following symlinks on purpose: after a Homebrew
/// upgrade the stable link in `bin` is the same path leading to a new file.
///
/// The contents are read only when the stamp differs from `known.stamp`;
/// otherwise `known.digest` is taken to still describe them.
public func inspectFile(at path: String, kind: FileKind,
                        known: (stamp: FileStamp, digest: String)? = nil) throws(FileInspectionError) -> FileVersion {
    var info = stat()
    guard stat(path, &info) == 0 else {
        // Copied first: building the message runs other code, which may overwrite it.
        let code = errno
        throw FileInspectionError("\(path): \(String(cString: strerror(code)))")
    }
    guard (info.st_mode & S_IFMT) == S_IFREG else { throw FileInspectionError("\(path) is not a regular file") }
    if kind == .executable, info.st_mode & 0o111 == 0 {
        throw FileInspectionError("\(path) is not executable")
    }
    let stamp = FileStamp(device: Int64(info.st_dev), inode: UInt64(info.st_ino), size: Int64(info.st_size),
                          modifiedSeconds: info.st_mtimespec.tv_sec, modifiedNanoseconds: info.st_mtimespec.tv_nsec)
    if let known, known.stamp == stamp { return FileVersion(stamp: stamp, digest: known.digest) }

    let data: Data
    do {
        data = try Data(contentsOf: URL(fileURLWithPath: path), options: .mappedIfSafe)
    } catch {
        throw FileInspectionError("\(path): \(error.localizedDescription)")
    }
    let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    return FileVersion(stamp: stamp, digest: digest)
}

/// Notices when a file gets new contents, by being polled.
///
/// New contents count only once two polls in a row saw the same ones, so a
/// file that is still being written is never acted on half-finished. A file
/// that can't be inspected is not a replacement: in the middle of an upgrade
/// the path may briefly not exist.
public struct FileWatch: Sendable {
    public enum Step: Equatable, Sendable {
        case nothing
        /// Reported on every poll for as long as the new contents stay and
        /// `rebase` isn't called, so acting on it can be put off to a later poll.
        case replaced(FileVersion)
        /// Reported once per outage, not on every poll.
        case unreadable(String)
        case readableAgain
    }

    public private(set) var baseline: FileVersion
    /// The latest stamp seen with the baseline contents. While the file still
    /// looks like that, it isn't read again.
    private var known: FileStamp
    private var candidate: FileVersion?
    private var failing = false

    public init(baseline: FileVersion) {
        self.baseline = baseline
        self.known = baseline.stamp
    }

    public mutating func poll(path: String, kind: FileKind) -> Step {
        do {
            return observe(.success(try inspectFile(at: path, kind: kind, known: (known, baseline.digest))))
        } catch {
            return observe(.failure(error))
        }
    }

    public mutating func observe(_ result: Result<FileVersion, FileInspectionError>) -> Step {
        guard case let .success(current) = result else {
            candidate = nil
            guard !failing, case let .failure(error) = result else { return .nothing }
            failing = true
            return .unreadable(error.message)
        }
        let recovered = failing
        failing = false
        if current.digest == baseline.digest {
            known = current.stamp
            candidate = nil
            return recovered ? .readableAgain : .nothing
        }
        if candidate?.digest == current.digest { return .replaced(current) }
        candidate = current
        return recovered ? .readableAgain : .nothing
    }

    /// Accepts `version` as what the file is supposed to hold from now on: for
    /// a replacement that was looked at and calls for no restart.
    public mutating func rebase(to version: FileVersion) {
        baseline = version
        known = version.stamp
        candidate = nil
    }
}
