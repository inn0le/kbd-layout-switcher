import Foundation
import Testing

@testable import SwitcherCore

@Suite struct FileWatchTests {
    func version(_ digest: String, inode: UInt64 = 1) -> FileVersion {
        FileVersion(stamp: FileStamp(device: 1, inode: inode, size: 10, modifiedSeconds: 100, modifiedNanoseconds: 0),
                    digest: digest)
    }

    func watch() -> FileWatch {
        FileWatch(baseline: version("original"))
    }

    @Test func sameContentsIsNothing() {
        var watch = watch()
        #expect(watch.observe(.success(version("original"))) == .nothing)
    }

    @Test func touchedFileWithSameContentsIsNothing() {
        // New metadata, same bytes: a touch or an identical rebuild.
        var watch = watch()
        #expect(watch.observe(.success(version("original", inode: 2))) == .nothing)
        #expect(watch.observe(.success(version("original", inode: 2))) == .nothing)
    }

    @Test func newContentsCountOnTheSecondPoll() {
        var watch = watch()
        #expect(watch.observe(.success(version("new"))) == .nothing)
        #expect(watch.observe(.success(version("new"))) == .replaced(version("new")))
    }

    @Test func contentsStillChangingAreNotAReplacement() {
        // A file being written shows different bytes on each poll.
        var watch = watch()
        #expect(watch.observe(.success(version("half"))) == .nothing)
        #expect(watch.observe(.success(version("whole"))) == .nothing)
        #expect(watch.observe(.success(version("whole"))) == .replaced(version("whole")))
    }

    @Test func goingBackToTheOriginalForgetsTheCandidate() {
        var watch = watch()
        _ = watch.observe(.success(version("new")))
        #expect(watch.observe(.success(version("original"))) == .nothing)
        #expect(watch.observe(.success(version("new"))) == .nothing)
    }

    @Test func replacementIsReportedUntilRebased() {
        // Lets the caller put the restart off to a later poll.
        var watch = watch()
        _ = watch.observe(.success(version("new")))
        #expect(watch.observe(.success(version("new"))) == .replaced(version("new")))
        #expect(watch.observe(.success(version("new"))) == .replaced(version("new")))
    }

    @Test func rebaseMakesTheReplacementTheBaseline() {
        var watch = watch()
        _ = watch.observe(.success(version("new")))
        _ = watch.observe(.success(version("new")))
        watch.rebase(to: version("new"))
        #expect(watch.baseline == version("new"))
        #expect(watch.observe(.success(version("new"))) == .nothing)
        #expect(watch.observe(.success(version("original"))) == .nothing)
        #expect(watch.observe(.success(version("original"))) == .replaced(version("original")))
    }

    @Test func unreadableFileIsReportedOncePerOutage() {
        var watch = watch()
        #expect(watch.observe(.failure(FileInspectionError("gone"))) == .unreadable("gone"))
        #expect(watch.observe(.failure(FileInspectionError("gone"))) == .nothing)
        #expect(watch.observe(.success(version("original"))) == .readableAgain)
        #expect(watch.observe(.failure(FileInspectionError("gone again"))) == .unreadable("gone again"))
    }

    @Test func unreadableFileIsNotAReplacementAndForgetsTheCandidate() {
        // Mid-upgrade the path may briefly not exist.
        var watch = watch()
        _ = watch.observe(.success(version("new")))
        _ = watch.observe(.failure(FileInspectionError("gone")))
        #expect(watch.observe(.success(version("new"))) == .readableAgain)
        #expect(watch.observe(.success(version("new"))) == .replaced(version("new")))
    }
}

@Suite struct FileInspectionTests {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("kbd-layout-switcher-tests-\(UUID().uuidString)")

    func write(_ name: String, _ text: String, mode: Int = 0o644) throws -> String {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent(name)
        try Data(text.utf8).write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: url.path)
        return url.path
    }

    func cleanUp() {
        try? FileManager.default.removeItem(at: directory)
    }

    @Test func digestIsSHA256OfTheContents() throws {
        defer { cleanUp() }
        let path = try write("file", "hello")
        let version = try inspectFile(at: path, kind: .regular)
        #expect(version.digest == "2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824")
        #expect(version.shortDigest == "2cf24dba5fb0")
        #expect(version.stamp.size == 5)
    }

    @Test func contentsAreNotReadWhileTheStampIsKnown() throws {
        defer { cleanUp() }
        let path = try write("file", "hello")
        let stamp = try inspectFile(at: path, kind: .regular).stamp
        // A made-up digest comes back untouched: proof that nothing was hashed.
        let version = try inspectFile(at: path, kind: .regular, known: (stamp, "known"))
        #expect(version == FileVersion(stamp: stamp, digest: "known"))
    }

    @Test func rewrittenFileIsReadAgain() throws {
        defer { cleanUp() }
        let path = try write("file", "hello")
        let stamp = try inspectFile(at: path, kind: .regular).stamp
        _ = try write("file", "hello, world")
        let version = try inspectFile(at: path, kind: .regular, known: (stamp, "known"))
        #expect(version.digest != "known")
        #expect(version.stamp != stamp)
    }

    @Test func symlinkIsFollowedSoRepointingItShowsANewFile() throws {
        // What `brew upgrade` does to the link in bin.
        defer { cleanUp() }
        let old = try write("v1", "old build", mode: 0o755)
        let new = try write("v2", "new build", mode: 0o755)
        let link = directory.appendingPathComponent("link").path
        try FileManager.default.createSymbolicLink(atPath: link, withDestinationPath: old)
        let before = try inspectFile(at: link, kind: .executable)

        try FileManager.default.removeItem(atPath: link)
        try FileManager.default.createSymbolicLink(atPath: link, withDestinationPath: new)
        let after = try inspectFile(at: link, kind: .executable, known: (before.stamp, before.digest))

        #expect(after.stamp != before.stamp)
        #expect(after.digest != before.digest)
        #expect(after.digest == (try inspectFile(at: new, kind: .executable)).digest)
    }

    @Test func missingFileIsAnError() {
        #expect(throws: FileInspectionError.self) {
            try inspectFile(at: directory.appendingPathComponent("nope").path, kind: .regular)
        }
    }

    @Test func directoryIsAnError() throws {
        defer { cleanUp() }
        _ = try write("file", "hello")
        #expect(throws: FileInspectionError("\(directory.path) is not a regular file")) {
            try inspectFile(at: directory.path, kind: .regular)
        }
    }

    @Test func executableKindNeedsAnExecutableBit() throws {
        defer { cleanUp() }
        let path = try write("file", "hello", mode: 0o644)
        #expect(throws: FileInspectionError("\(path) is not executable")) {
            try inspectFile(at: path, kind: .executable)
        }
        #expect(throws: Never.self) {
            try inspectFile(at: path, kind: .regular)
        }
    }

    @Test func pollUsesTheFile() throws {
        defer { cleanUp() }
        let path = try write("file", "hello")
        var watch = FileWatch(baseline: try inspectFile(at: path, kind: .regular))
        #expect(watch.poll(path: path, kind: .regular) == .nothing)

        _ = try write("file", "hello, world")
        #expect(watch.poll(path: path, kind: .regular) == .nothing)
        guard case .replaced = watch.poll(path: path, kind: .regular) else {
            Issue.record("expected the second poll to report the replacement")
            return
        }
    }
}
