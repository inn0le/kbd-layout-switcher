import Foundation
import Testing

@testable import SwitcherCore

// flock locks belong to the open file description, so a second acquire in the
// same process conflicts just like one from another process would.
@Suite struct InstanceLockTests {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("kbd-layout-switcher-tests-\(UUID().uuidString)")
        .appendingPathComponent("nested")

    func cleanUp() {
        try? FileManager.default.removeItem(at: directory.deletingLastPathComponent())
    }

    @Test func createsTheDirectoryAndRecordsThePID() throws {
        defer { cleanUp() }
        let lock = try InstanceLock.acquire(directory: directory, pid: 4242)
        defer { lock.release() }
        #expect(try String(contentsOf: lock.pidFileURL, encoding: .utf8) == "4242\n")
        #expect(lock.pidFileURL.lastPathComponent == ".pid")
    }

    @Test func secondAcquireNamesTheHolder() throws {
        defer { cleanUp() }
        let lock = try InstanceLock.acquire(directory: directory, pid: 4242)
        defer { lock.release() }
        #expect(throws: InstanceLockError.held(pid: 4242)) {
            try InstanceLock.acquire(directory: directory, pid: 5151)
        }
        // The loser must not overwrite the holder's PID.
        #expect(try String(contentsOf: lock.pidFileURL, encoding: .utf8) == "4242\n")
    }

    @Test func holderIsUnknownWithoutAPIDFile() throws {
        defer { cleanUp() }
        let lock = try InstanceLock.acquire(directory: directory, pid: 4242)
        defer { lock.release() }
        try FileManager.default.removeItem(at: lock.pidFileURL)
        #expect(throws: InstanceLockError.held(pid: nil)) {
            try InstanceLock.acquire(directory: directory)
        }
    }

    @Test func releaseLetsTheNextOneIn() throws {
        defer { cleanUp() }
        try InstanceLock.acquire(directory: directory, pid: 4242).release()
        let next = try InstanceLock.acquire(directory: directory, pid: 5151)
        defer { next.release() }
        #expect(try String(contentsOf: next.pidFileURL, encoding: .utf8) == "5151\n")
    }

    @Test func pathThatIsNotADirectoryFails() throws {
        defer { cleanUp() }
        let parent = directory.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        try Data().write(to: directory)
        #expect {
            try InstanceLock.acquire(directory: directory)
        } throws: { error in
            guard case .failed = error as? InstanceLockError else { return false }
            return true
        }
    }

    @Test func failureNamesTheRealReason() throws {
        // A directory that can't be opened: the message must carry the errno
        // of that open, not of something that ran afterwards.
        defer { cleanUp() }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: directory.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: directory.path) }
        #expect(throws: InstanceLockError.failed("opening \(directory.path): Permission denied")) {
            try InstanceLock.acquire(directory: directory)
        }
    }

    @Test func messages() {
        #expect(InstanceLockError.held(pid: 4242).message == "already running as process 4242")
        #expect(InstanceLockError.held(pid: nil).message == "already running")
        #expect(InstanceLockError.failed("locking /x: Permission denied").message == "locking /x: Permission denied")
    }
}
