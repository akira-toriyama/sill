// FileWatch — tests against the real kernel (kqueue on a per-test temp
// directory), not a mock: the point of the module is how it behaves under
// the exact syscall sequences editors and tools produce. CI only (the
// maintainer's machine is CommandLineTools-only; `import XCTest` needs Xcode).
//
// Every `onChange` below READS the file, and every expectation is an EXACT
// count checked after a quiet period — so a duplicate delivery, or a read
// that re-triggered the watcher, fails the test instead of passing it.

import XCTest
@testable import FileWatch

@MainActor
final class FileWatcherTests: XCTestCase {
    /// Short, so the suite stays fast; the semantics do not depend on it.
    private let window: Duration = .milliseconds(50)
    /// Several windows: long enough that a late duplicate would have landed.
    private let quiet: TimeInterval = 0.4

    // MARK: harness

    /// Records each delivery and what the file held at that moment, and the
    /// trace lines.
    @MainActor private final class Recorder {
        var contents: [String?] = []
        var lines: [String] = []
        var count: Int { contents.count }
        /// What the file held at the latest delivery (nil: it was missing).
        var last: String? { contents.last ?? nil }
    }

    private func makeDirectory() throws -> String {
        let dir = (NSTemporaryDirectory() as NSString)
            .appendingPathComponent("FileWatcherTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        return dir
    }

    private func watcher(_ path: String, _ recorder: Recorder,
                         trace: (@MainActor (String) -> Void)? = nil) -> FileWatcher {
        FileWatcher(path: path, debounce: window, trace: trace) {
            recorder.contents.append(try? String(contentsOfFile: path, encoding: .utf8))
        }
    }

    /// Runs the main run loop — which drains the main queue the watcher's
    /// sources and timer live on — for `seconds`.
    private func spin(_ seconds: TimeInterval) {
        RunLoop.current.run(until: Date().addingTimeInterval(seconds))
    }

    /// Waits until `recorder` has seen `n` deliveries (or `timeout` passes),
    /// then stays quiet a while longer, and requires EXACTLY `n`.
    private func expectDeliveries(_ n: Int, _ recorder: Recorder, timeout: TimeInterval = 3,
                                  file: StaticString = #filePath, line: UInt = #line) {
        let deadline = Date().addingTimeInterval(timeout)
        while recorder.count < n, Date() < deadline { spin(0.01) }
        spin(quiet)
        XCTAssertEqual(recorder.count, n, "deliveries", file: file, line: line)
    }

    // MARK: file operations, spelled as the tools do them

    private func create(_ path: String, _ text: String) {
        XCTAssertTrue(FileManager.default.createFile(atPath: path, contents: Data(text.utf8)))
    }

    /// Truncate + write on the SAME inode (`echo > f`, VS Code's default save).
    private func writeInPlace(_ path: String, _ text: String) throws {
        let handle = try XCTUnwrap(FileHandle(forWritingAtPath: path))
        try handle.truncate(atOffset: 0)
        try handle.write(contentsOf: Data(text.utf8))
        try handle.close()
    }

    /// Write a sibling temp file, rename it over the path (vim's default,
    /// most editors' "safe save", `sed -i`).
    private func replaceAtomically(_ path: String, _ text: String) {
        let temp = path + ".tmp-\(UUID().uuidString)"
        create(temp, text)
        XCTAssertEqual(rename(temp, path), 0)
    }

    private func remove(_ path: String) {
        XCTAssertEqual(unlink(path), 0)
    }

    /// `ln -sfn target link`: a new link renamed over the old one.
    private func pointLink(_ link: String, to target: String) {
        let temp = link + ".tmp-\(UUID().uuidString)"
        XCTAssertEqual(symlink(target, temp), 0)
        XCTAssertEqual(rename(temp, link), 0)
    }

    // MARK: saves

    func testInPlaceWriteDeliversOnce() throws {
        let dir = try makeDirectory(); defer { try? FileManager.default.removeItem(atPath: dir) }
        let path = dir + "/config.toml"
        create(path, "a = 1\n")
        let rec = Recorder()
        let w = watcher(path, rec)
        w.start(); defer { w.stop() }
        spin(0.05)

        try writeInPlace(path, "a = 2\n")
        expectDeliveries(1, rec)
        XCTAssertEqual(rec.last, "a = 2\n")
    }

    func testABurstOfWritesIsOneDeliveryOfTheLastContent() throws {
        let dir = try makeDirectory(); defer { try? FileManager.default.removeItem(atPath: dir) }
        let path = dir + "/config.toml"
        create(path, "a = 0\n")
        let rec = Recorder()
        let w = watcher(path, rec)
        w.start(); defer { w.stop() }
        spin(0.05)

        for i in 1...5 { try writeInPlace(path, "a = \(i)\n") }
        expectDeliveries(1, rec)
        XCTAssertEqual(rec.last, "a = 5\n")
    }

    func testAtomicReplaceDeliversAndKeepsFollowingThePath() throws {
        let dir = try makeDirectory(); defer { try? FileManager.default.removeItem(atPath: dir) }
        let path = dir + "/config.toml"
        create(path, "round = 0\n")
        let rec = Recorder()
        let w = watcher(path, rec)
        w.start(); defer { w.stop() }
        spin(0.05)

        // Every round replaces the inode; a watcher that followed the inode
        // would go deaf after the first one.
        for round in 1...3 {
            replaceAtomically(path, "round = \(round)\n")
            expectDeliveries(round, rec)
            XCTAssertEqual(rec.last, "round = \(round)\n")
        }
        // And an in-place write after the replaces still lands.
        try writeInPlace(path, "round = 4\n")
        expectDeliveries(4, rec)
    }

    func testBackupThenRewriteSaveIsOneDelivery() throws {
        let dir = try makeDirectory(); defer { try? FileManager.default.removeItem(atPath: dir) }
        let path = dir + "/config.toml"
        create(path, "old = true\n")
        let rec = Recorder()
        let w = watcher(path, rec)
        w.start(); defer { w.stop() }
        spin(0.05)

        // vim with `nowritebackup` off and `backupcopy=no`: the original is
        // renamed to the backup, then a new file is written at the path.
        XCTAssertEqual(rename(path, path + "~"), 0)
        create(path, "new = true\n")
        expectDeliveries(1, rec)
        XCTAssertEqual(rec.last, "new = true\n")
    }

    func testTouchDelivers() throws {
        // perch's `.attrib`: `touch config.toml` is a reload.
        let dir = try makeDirectory(); defer { try? FileManager.default.removeItem(atPath: dir) }
        let path = dir + "/config.toml"
        create(path, "a = 1\n")
        let rec = Recorder()
        let w = watcher(path, rec)
        w.start(); defer { w.stop() }
        spin(0.05)

        XCTAssertEqual(utimes(path, nil), 0)
        expectDeliveries(1, rec)
    }

    func testAWriteRightAfterStartIsNotLost() throws {
        // The kernel registers the sources a moment after `start()`; a write
        // in that gap raises no event and must be caught at registration.
        let dir = try makeDirectory(); defer { try? FileManager.default.removeItem(atPath: dir) }
        let path = dir + "/config.toml"
        create(path, "a = 1\n")
        let rec = Recorder()
        let w = watcher(path, rec)
        w.start(); defer { w.stop() }

        try writeInPlace(path, "a = 22\n")   // no spin: the main queue has not run yet
        expectDeliveries(1, rec)
        XCTAssertEqual(rec.last, "a = 22\n")
    }

    // MARK: a file that is empty for a while

    func testAnInPlaceSaveThatWritesLateDeliversOnceWithTheContent() throws {
        // `cat src > config.toml`: the shell truncates the file, then starts
        // `cat`. 1.4 s passed between the two on a fresh capsule VM.
        let dir = try makeDirectory(); defer { try? FileManager.default.removeItem(atPath: dir) }
        let path = dir + "/config.toml"
        create(path, "a = 1\n")
        let rec = Recorder()
        let w = watcher(path, rec)
        w.start(); defer { w.stop() }
        spin(0.05)

        let handle = try XCTUnwrap(FileHandle(forWritingAtPath: path))
        try handle.truncate(atOffset: 0)
        spin(1.5)
        try handle.write(contentsOf: Data("a = 2\n".utf8))
        try handle.close()
        expectDeliveries(1, rec)
        XCTAssertEqual(rec.contents, ["a = 2\n"], "the empty file must not be read")
    }

    func testANewFileThatIsWrittenLateDeliversOnceWithTheContent() throws {
        // The same command when config.toml does not exist yet.
        let dir = try makeDirectory(); defer { try? FileManager.default.removeItem(atPath: dir) }
        let path = dir + "/config.toml"
        let rec = Recorder()
        let w = watcher(path, rec)
        w.start(); defer { w.stop() }
        spin(0.05)

        create(path, "")
        spin(0.3)
        try writeInPlace(path, "a = 1\n")
        expectDeliveries(1, rec)
        XCTAssertEqual(rec.contents, ["a = 1\n"], "the empty file must not be read")
    }

    func testAFileEmptiedOnPurposeDeliversOnceAfterTheGrace() throws {
        let dir = try makeDirectory(); defer { try? FileManager.default.removeItem(atPath: dir) }
        let path = dir + "/config.toml"
        create(path, "a = 1\n")
        let rec = Recorder()
        let w = watcher(path, rec)
        w.start(); defer { w.stop() }
        spin(0.05)

        XCTAssertEqual(truncate(path, 0), 0)
        spin(1.5)
        XCTAssertEqual(rec.count, 0, "still inside the 3 s grace")
        // An event on the empty file does not extend the grace: it ends about
        // 1.5 s from here, and would end 3 s from here if it were extended.
        XCTAssertEqual(utimes(path, nil), 0)
        expectDeliveries(1, rec, timeout: 2.2)
        XCTAssertEqual(rec.last, "")

        // The app has read the file as empty, so there is nothing to wait for.
        XCTAssertEqual(utimes(path, nil), 0)
        expectDeliveries(2, rec, timeout: 1)
    }

    func testRemovingTheFileEndsTheGrace() throws {
        let dir = try makeDirectory(); defer { try? FileManager.default.removeItem(atPath: dir) }
        let path = dir + "/config.toml"
        create(path, "a = 1\n")
        let rec = Recorder()
        let w = watcher(path, rec)
        w.start(); defer { w.stop() }
        spin(0.05)

        XCTAssertEqual(truncate(path, 0), 0)
        spin(0.3)
        remove(path)
        expectDeliveries(1, rec, timeout: 1)
        XCTAssertNil(rec.last, "the app reloads and finds no file")
    }

    // MARK: missing files and directories

    func testAMissingFileIsPickedUpWhenCreated() throws {
        let dir = try makeDirectory(); defer { try? FileManager.default.removeItem(atPath: dir) }
        let path = dir + "/config.toml"
        let rec = Recorder()
        let w = watcher(path, rec)
        w.start(); defer { w.stop() }
        spin(0.05)

        create(path, "a = 1\n")
        expectDeliveries(1, rec)
        XCTAssertEqual(rec.last, "a = 1\n")

        try writeInPlace(path, "a = 2\n")
        expectDeliveries(2, rec)
    }

    func testMissingParentDirectoriesAreWaitedForWithoutCreatingThem() throws {
        let dir = try makeDirectory(); defer { try? FileManager.default.removeItem(atPath: dir) }
        let parent = dir + "/a/b"
        let path = parent + "/config.toml"
        let rec = Recorder()
        let w = watcher(path, rec)
        w.start(); defer { w.stop() }
        spin(0.05)
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir + "/a"),
                       "watching must not create directories")

        try FileManager.default.createDirectory(atPath: parent, withIntermediateDirectories: true)
        expectDeliveries(0, rec)   // a directory is not the file

        create(path, "a = 1\n")
        expectDeliveries(1, rec)
        try writeInPlace(path, "a = 2\n")
        expectDeliveries(2, rec)
    }

    func testRemovalDeliversAndALaterRecreationDelivers() throws {
        let dir = try makeDirectory(); defer { try? FileManager.default.removeItem(atPath: dir) }
        let path = dir + "/config.toml"
        create(path, "a = 1\n")
        let rec = Recorder()
        let w = watcher(path, rec)
        w.start(); defer { w.stop() }
        spin(0.05)

        remove(path)
        expectDeliveries(1, rec)
        XCTAssertNil(rec.last, "the app reloads and finds no file")

        create(path, "a = 3\n")
        expectDeliveries(2, rec)
        XCTAssertEqual(rec.last, "a = 3\n")
    }

    func testTheParentDirectoryMovedAwayAndBack() throws {
        let dir = try makeDirectory(); defer { try? FileManager.default.removeItem(atPath: dir) }
        let parent = dir + "/app"
        let path = parent + "/config.toml"
        try FileManager.default.createDirectory(atPath: parent, withIntermediateDirectories: true)
        create(path, "a = 1\n")
        let rec = Recorder()
        let w = watcher(path, rec)
        w.start(); defer { w.stop() }
        spin(0.05)

        XCTAssertEqual(rename(parent, dir + "/app.bak"), 0)
        expectDeliveries(1, rec)   // the path no longer resolves

        try FileManager.default.createDirectory(atPath: parent, withIntermediateDirectories: true)
        create(path, "a = 2\n")
        expectDeliveries(2, rec)
        XCTAssertEqual(rec.last, "a = 2\n")
    }

    // MARK: what is NOT a change

    func testSiblingChurnInTheSameDirectoryIsNotAChange() throws {
        // facet writes its config export next to config.toml; an editor
        // writes swap files there. Neither may reload the app.
        let dir = try makeDirectory(); defer { try? FileManager.default.removeItem(atPath: dir) }
        let path = dir + "/config.toml"
        create(path, "a = 1\n")
        let rec = Recorder()
        let w = watcher(path, rec)
        w.start(); defer { w.stop() }
        spin(0.05)

        let sibling = dir + "/export.toml"
        create(sibling, "x\n")
        replaceAtomically(sibling, "y\n")
        create(dir + "/.config.toml.swp", "swap")
        XCTAssertEqual(rename(sibling, dir + "/export.old"), 0)
        remove(dir + "/.config.toml.swp")
        expectDeliveries(0, rec)
    }

    // MARK: symlinks (a dotfiles checkout)

    func testASymlinkedFileFollowsTheTargetAndTheLink() throws {
        let dir = try makeDirectory(); defer { try? FileManager.default.removeItem(atPath: dir) }
        let targets = dir + "/dotfiles"
        try FileManager.default.createDirectory(atPath: targets, withIntermediateDirectories: true)
        create(targets + "/a.toml", "which = 'a'\n")
        create(targets + "/b.toml", "which = 'b'\n")
        let path = dir + "/config.toml"
        XCTAssertEqual(symlink(targets + "/a.toml", path), 0)
        let rec = Recorder()
        let w = watcher(path, rec)
        w.start(); defer { w.stop() }
        spin(0.05)

        replaceAtomically(targets + "/a.toml", "which = 'a2'\n")   // edited in the checkout
        expectDeliveries(1, rec)
        XCTAssertEqual(rec.last, "which = 'a2'\n")

        pointLink(path, to: targets + "/b.toml")                   // retargeted
        expectDeliveries(2, rec)
        XCTAssertEqual(rec.last, "which = 'b'\n")

        try writeInPlace(targets + "/b.toml", "which = 'b2'\n")    // the new target is watched
        expectDeliveries(3, rec)
    }

    func testASymlinkTargetThatComesBackLaterIsPickedUp() throws {
        // `git checkout` in a dotfiles repo can leave the target missing for
        // a while; the link's own directory sees nothing when it returns.
        let dir = try makeDirectory(); defer { try? FileManager.default.removeItem(atPath: dir) }
        let targets = dir + "/dotfiles/app"
        try FileManager.default.createDirectory(atPath: targets, withIntermediateDirectories: true)
        let target = targets + "/config.toml"
        create(target, "a = 1\n")
        let home = dir + "/home"
        try FileManager.default.createDirectory(atPath: home, withIntermediateDirectories: true)
        let path = home + "/config.toml"
        XCTAssertEqual(symlink("../dotfiles/app/config.toml", path), 0)   // relative, as stow writes them
        let rec = Recorder()
        let w = watcher(path, rec)
        w.start(); defer { w.stop() }
        spin(0.05)

        remove(target)
        expectDeliveries(1, rec)

        create(target, "a = 2\n")
        expectDeliveries(2, rec)
        XCTAssertEqual(rec.last, "a = 2\n")
    }

    // MARK: lifecycle

    func testStopSilencesAndStartTakesANewBaseline() throws {
        let dir = try makeDirectory(); defer { try? FileManager.default.removeItem(atPath: dir) }
        let path = dir + "/config.toml"
        create(path, "a = 1\n")
        let rec = Recorder()
        let w = watcher(path, rec)
        w.start()
        spin(0.05)
        try writeInPlace(path, "a = 2\n")
        w.stop()                          // drops the delivery that was pending
        XCTAssertFalse(w.isRunning)
        try writeInPlace(path, "a = 3\n")
        expectDeliveries(0, rec)

        w.start()
        XCTAssertTrue(w.isRunning)
        expectDeliveries(0, rec)          // the edits made while stopped are the baseline
        try writeInPlace(path, "a = 4\n")
        expectDeliveries(1, rec)
        w.stop()
    }

    func testStartAndStopAreIdempotent() throws {
        let dir = try makeDirectory(); defer { try? FileManager.default.removeItem(atPath: dir) }
        let path = dir + "/config.toml"
        create(path, "a = 1\n")
        let rec = Recorder()
        let w = watcher(path, rec)
        w.start(); w.start()
        spin(0.05)
        try writeInPlace(path, "a = 2\n")
        expectDeliveries(1, rec)          // two starts do not arm two watches
        w.stop(); w.stop()
        XCTAssertFalse(w.isRunning)
    }

    func testAReleasedWatcherDeliversNothing() throws {
        let dir = try makeDirectory(); defer { try? FileManager.default.removeItem(atPath: dir) }
        let path = dir + "/config.toml"
        create(path, "a = 1\n")
        let rec = Recorder()
        var w: FileWatcher? = watcher(path, rec)
        w?.start()
        spin(0.05)
        try writeInPlace(path, "a = 2\n")
        w = nil                           // released with a delivery pending
        XCTAssertNil(w)
        try writeInPlace(path, "a = 3\n")
        expectDeliveries(0, rec)
    }

    // MARK: surface

    func testARelativePathIsResolvedAgainstTheCurrentDirectory() {
        let w = FileWatcher(path: "config.toml") {}
        let cwd = FileManager.default.currentDirectoryPath as NSString
        XCTAssertEqual(w.path, cwd.appendingPathComponent("config.toml"))
        XCTAssertEqual(FileWatcher(path: "/etc/x.toml") {}.path, "/etc/x.toml")
        XCTAssertEqual(w.debounce, .milliseconds(150))
        XCTAssertFalse(w.isRunning)
    }

    func testTraceReportsTransitions() throws {
        let dir = try makeDirectory(); defer { try? FileManager.default.removeItem(atPath: dir) }
        let path = dir + "/config.toml"
        let rec = Recorder()
        let w = watcher(path, rec) { rec.lines.append($0) }
        w.start(); defer { w.stop() }
        spin(0.05)
        create(path, "a = 1\n")
        expectDeliveries(1, rec)
        remove(path)
        expectDeliveries(2, rec)

        XCTAssertEqual(rec.lines.first?.hasPrefix("waiting for \(path)"), true, "\(rec.lines)")
        XCTAssertTrue(rec.lines.contains("\(path) appeared"), "\(rec.lines)")
        XCTAssertTrue(rec.lines.contains("\(path) removed"), "\(rec.lines)")
    }
}
