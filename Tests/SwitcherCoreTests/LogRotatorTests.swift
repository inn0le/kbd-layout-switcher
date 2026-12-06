import Foundation
import Testing

@testable import SwitcherCore

/// Each test gets its own directory and descriptors, never the process's
/// stdout/stderr, so the suite is safe to run in parallel. A class rather
/// than a struct, so that `deinit` can remove the directory after each test.
@Suite final class LogRotatorTests {
    let dir: URL
    let logURL: URL

    init() throws {
        dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("LogRotatorTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        logURL = dir.appendingPathComponent("test.log")
    }

    deinit {
        try? FileManager.default.removeItem(at: dir)
    }

    func openAppend(_ url: URL) throws -> Int32 {
        let fd = open(url.path, O_WRONLY | O_CREAT | O_APPEND, 0o644)
        guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        return fd
    }

    func write(_ text: String, to fd: Int32) throws {
        try FileHandle(fileDescriptor: fd, closeOnDealloc: false).write(contentsOf: Data(text.utf8))
    }

    func contents(_ url: URL) throws -> String {
        try String(contentsOf: url, encoding: .utf8)
    }

    @Test func belowLimitDoesNothing() throws {
        let fd = try openAppend(logURL)
        defer { close(fd) }
        try write("short\n", to: fd)
        let rotator = LogRotator(url: logURL, maxBytes: 100, descriptors: [fd])

        #expect(try rotator.rotateIfNeeded() == false)
        #expect(!FileManager.default.fileExists(atPath: rotator.backupURL.path))
    }

    @Test func overLimitMovesToBackupAndRedirectsDescriptors() throws {
        let fd1 = try openAppend(logURL)
        let fd2 = try openAppend(logURL)
        defer { close(fd1); close(fd2) }
        let old = String(repeating: "x", count: 20) + "\n"
        try write(old, to: fd1)
        let rotator = LogRotator(url: logURL, maxBytes: 10, descriptors: [fd1, fd2])

        #expect(try rotator.rotateIfNeeded() == true)
        #expect(try contents(rotator.backupURL) == old)
        #expect(try contents(logURL) == "")

        try write("out\n", to: fd1)
        try write("err\n", to: fd2)
        #expect(try contents(logURL) == "out\nerr\n")
        #expect(try contents(rotator.backupURL) == old)
    }

    @Test func replacesExistingBackup() throws {
        try "older\n".write(to: logURL.appendingPathExtension("1"), atomically: true, encoding: .utf8)
        let fd = try openAppend(logURL)
        defer { close(fd) }
        try write("newer, long enough\n", to: fd)
        let rotator = LogRotator(url: logURL, maxBytes: 5, descriptors: [fd])

        #expect(try rotator.rotateIfNeeded() == true)
        #expect(try contents(rotator.backupURL) == "newer, long enough\n")
    }

    @Test func descriptorOnAnotherFileIsNeverRotated() throws {
        // Like a terminal run: the log file is big, but stdout isn't it.
        try String(repeating: "x", count: 50).write(to: logURL, atomically: true, encoding: .utf8)
        let fd = try openAppend(dir.appendingPathComponent("other.log"))
        defer { close(fd) }
        try write(String(repeating: "y", count: 50), to: fd)
        let rotator = LogRotator(url: logURL, maxBytes: 10, descriptors: [fd])

        #expect(try rotator.rotateIfNeeded() == false)
        #expect(!FileManager.default.fileExists(atPath: rotator.backupURL.path))
    }

    @Test func failureOnALaterDescriptorLeavesRotationWorking() throws {
        // -1 can't be a dup2 target. The first descriptor has moved by then,
        // and rotation is judged by the first one.
        let fd = try openAppend(logURL)
        defer { close(fd) }
        let old = String(repeating: "x", count: 20) + "\n"
        try write(old, to: fd)
        let rotator = LogRotator(url: logURL, maxBytes: 10, descriptors: [fd, -1])

        #expect(throws: POSIXError.self) { try rotator.rotateIfNeeded() }
        #expect(try contents(rotator.backupURL) == old)

        try write(String(repeating: "y", count: 20) + "\n", to: fd)
        #expect(try contents(logURL) == String(repeating: "y", count: 20) + "\n")
        // Over the limit again, and the rotator still sees it.
        #expect(throws: POSIXError.self) { try rotator.rotateIfNeeded() }
        #expect(try contents(rotator.backupURL) == String(repeating: "y", count: 20) + "\n")
    }

    @Test func failedOpenPutsTheLogBackUnderItsName() throws {
        // Left as the backup, the file would never be matched again and
        // would grow without bound.
        let fd = try openAppend(logURL)
        defer { close(fd) }
        let old = String(repeating: "x", count: 20) + "\n"
        try write(old, to: fd)
        var rotator = LogRotator(url: logURL, maxBytes: 10, descriptors: [fd])
        rotator.openLog = { _ in
            errno = ENOSPC
            return -1
        }

        #expect(throws: POSIXError(.ENOSPC)) { try rotator.rotateIfNeeded() }
        #expect(try contents(logURL) == old)
        #expect(!FileManager.default.fileExists(atPath: rotator.backupURL.path))
        // Still recognised as the log: the next call tries again.
        #expect(throws: POSIXError(.ENOSPC)) { try rotator.rotateIfNeeded() }
    }

    @Test func deletedLogIsStartedAfresh() throws {
        // The user cleared the log with rm while the agent was writing to it.
        let fd = try openAppend(logURL)
        defer { close(fd) }
        try write("old\n", to: fd)
        try FileManager.default.removeItem(at: logURL)
        let rotator = LogRotator(url: logURL, maxBytes: 1000, descriptors: [fd])

        #expect(try rotator.rotateIfNeeded() == true)
        try write("new\n", to: fd)
        #expect(try contents(logURL) == "new\n")
        #expect(!FileManager.default.fileExists(atPath: rotator.backupURL.path))
        #expect(try rotator.rotateIfNeeded() == false)
    }

    @Test func noDescriptorsDoesNothing() throws {
        let rotator = LogRotator(url: logURL, maxBytes: 0, descriptors: [])
        #expect(try rotator.rotateIfNeeded() == false)
    }
}
