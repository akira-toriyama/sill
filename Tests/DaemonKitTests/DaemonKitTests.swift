// DaemonKit — unit tests. Every lock and status file lives in a per-test
// temporary directory, never at /tmp/<app>.lock. A second "daemon" is a
// second open file description in this process: flock locks conflict across
// descriptions even within one process, which is what lets these tests stand
// in for two processes. The cross-process measurements (a daemon started
// through a symlink, killed, started twice) are in docs/daemon-link.md.
//
// DistributedNotificationCenter delivery is not tested here: a CI runner's
// session is not guaranteed to run distnoted. The capsule VM measurement in
// docs/daemon-link.md covers it.

import CLIKit
import Foundation
import XCTest
@testable import DaemonKit

final class DaemonKitTests: XCTestCase {
    private var dir: URL!
    private var holders: [ClaimHolder] = []

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("DaemonKitTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        holders.forEach { $0.release() }
        holders = []
        try? FileManager.default.removeItem(at: dir)
    }

    private func path(_ name: String) -> String {
        dir.appendingPathComponent(name).path
    }

    private func link(_ app: String = "perch") -> DaemonLink {
        DaemonLink(app: app, controlName: "com.\(app).app.control",
                   statusPath: path("\(app).status"), lockPath: path("\(app).lock"))
    }

    /// A daemon's claim that this test releases in tearDown.
    private func hold(_ link: DaemonLink) throws -> ClaimHolder {
        let holder = try ClaimHolder(path: link.lockPath, trace: nil)
        holders.append(holder)
        return holder
    }

    private func contents(_ p: String) -> String? {
        try? String(contentsOfFile: p, encoding: .utf8)
    }

    // MARK: - the family defaults

    func testDefaultsAreTheFamilyTmpFiles() {
        let l = DaemonLink(app: "perch", controlName: "com.perch.app.control")
        XCTAssertEqual(l.lockPath, "/tmp/perch.lock")
        XCTAssertEqual(l.statusPath, "/tmp/perch.status")
        XCTAssertEqual(l.controlName, "com.perch.app.control")

        let facet = DaemonLink(app: "facet", controlName: "com.facet.app.control",
                               statusPath: "/tmp/facet-status.json")
        XCTAssertEqual(facet.statusPath, "/tmp/facet-status.json")
        XCTAssertEqual(facet.lockPath, "/tmp/facet.lock")
    }

    // MARK: - probe

    func testNoLockFileIsNotRunningAndProbeCreatesNothing() throws {
        let l = link()
        XCTAssertEqual(try l.probe(), .notRunning)
        XCTAssertFalse(FileManager.default.fileExists(atPath: l.lockPath))
    }

    func testAnUnlockedFileIsNotRunningWhateverItSays() throws {
        // A daemon that died leaves its file and pid behind; only the lock counts.
        let l = link()
        try "4242\n".write(toFile: l.lockPath, atomically: false, encoding: .utf8)
        XCTAssertEqual(try l.probe(), .notRunning)
    }

    func testAHeldLockIsRunningWithThePidTheDaemonWrote() throws {
        let l = link()
        let holder = try hold(l)
        XCTAssertEqual(try l.probe(), .running(pid: getpid()))
        XCTAssertEqual(contents(l.lockPath), "\(getpid())\n")

        holder.release()
        XCTAssertEqual(try l.probe(), .notRunning)
    }

    func testAProbeLeavesNoLockBehind() throws {
        let l = link()
        try "".write(toFile: l.lockPath, atomically: false, encoding: .utf8)
        for _ in 0..<3 { XCTAssertEqual(try l.probe(), .notRunning) }
        // Had a probe kept its shared lock, this exclusive one would fail.
        XCTAssertNoThrow(try hold(l))
    }

    func testAProbeThatCannotTellThrows() throws {
        // Never "running" by default: each of these used to fail open.
        let l = link()
        try FileManager.default.createDirectory(atPath: l.lockPath, withIntermediateDirectories: false)
        XCTAssertThrowsError(try l.probe()) { error in
            XCTAssertEqual(error as? DaemonLink.LockFileError,
                           DaemonLink.LockFileError(path: l.lockPath, reason: "not a regular file"))
        }
    }

    func testAProbeRefusesASymlinkAndAFifo() throws {
        let target = path("elsewhere")
        try "keep\n".write(toFile: target, atomically: false, encoding: .utf8)
        let symlinked = link("viaSymlink")
        try FileManager.default.createSymbolicLink(atPath: symlinked.lockPath, withDestinationPath: target)
        XCTAssertThrowsError(try symlinked.probe()) { error in
            XCTAssertTrue((error as? DaemonLink.LockFileError)?.reason.hasPrefix("open: ") ?? false, "\(error)")
        }

        // A FIFO would block a plain open() forever; O_NONBLOCK lets the
        // regular-file check refuse it instead.
        let fifo = link("viaFifo")
        XCTAssertEqual(mkfifo(fifo.lockPath, 0o644), 0)
        XCTAssertThrowsError(try fifo.probe()) { error in
            XCTAssertEqual((error as? DaemonLink.LockFileError)?.reason, "not a regular file")
        }
    }

    // MARK: - claim

    func testASecondDaemonIsRefusedWithTheFirstOnesPid() throws {
        let l = link()
        _ = try hold(l)
        switch LockFile.acquire(l.lockPath, attempts: 2, retryInterval: 1_000) {
        case .success(let fd):
            close(fd)
            XCTFail("a second exclusive lock was granted")
        case .failure(let error):
            XCTAssertEqual(error, .alreadyRunning(pid: getpid(), path: l.lockPath))
            XCTAssertEqual(error.description,
                           "another daemon is already running (pid \(getpid()), lock \(l.lockPath))")
        }
        // The refused attempt did not disturb the holder.
        XCTAssertEqual(try l.probe(), .running(pid: getpid()))
    }

    func testAClaimRidesOutAProbesSharedLock() throws {
        // A probe holds LOCK_SH for microseconds. A daemon starting in that
        // instant must not mistake it for another daemon.
        let l = link()
        try "".write(toFile: l.lockPath, atomically: false, encoding: .utf8)
        let probeFD = open(l.lockPath, O_RDONLY)
        XCTAssertEqual(flock(probeFD, LOCK_SH | LOCK_NB), 0)

        // The defaults `claim` uses: ~100 ms of retries.
        let done = expectation(description: "claimed")
        let path = l.lockPath
        DispatchQueue.global().async {
            if case .success(let fd) = LockFile.acquire(path) {
                close(fd)
                done.fulfill()
            }
        }
        usleep(20_000)
        close(probeFD)          // the probe ends
        wait(for: [done], timeout: 5)
    }

    func testTheLockDescriptorIsNotInheritedByChildren() throws {
        let holder = try hold(link())
        let flags = fcntl(holder.heldDescriptor, F_GETFD)
        XCTAssertNotEqual(flags, -1)
        XCTAssertNotEqual(flags & FD_CLOEXEC, 0, "a shell action would keep the daemon 'running' after it dies")
    }

    func testAClaimNeverFollowsASymlink() throws {
        // A link planted at the lock path must not lead `claim` to truncate
        // the file it points at.
        let target = path("victim")
        try "precious\n".write(toFile: target, atomically: false, encoding: .utf8)
        let l = link()
        try FileManager.default.createSymbolicLink(atPath: l.lockPath, withDestinationPath: target)
        XCTAssertThrowsError(try ClaimHolder(path: l.lockPath, trace: nil)) { error in
            guard case .lockFile(let e)? = error as? DaemonLink.ClaimError else {
                return XCTFail("\(error)")
            }
            XCTAssertTrue(e.reason.hasPrefix("open: "), e.reason)
        }
        XCTAssertEqual(contents(target), "precious\n")
    }

    func testAClaimWhereNoFileCanBeMadeFailsLoudly() {
        let l = DaemonLink(app: "perch", controlName: "x", lockPath: path("missing-dir/perch.lock"))
        XCTAssertThrowsError(try l.claim()) { error in
            guard case .lockFile(let e)? = error as? DaemonLink.ClaimError else {
                return XCTFail("\(error)")
            }
            XCTAssertEqual(e.path, l.lockPath)
            XCTAssertTrue(e.reason.hasPrefix("open: "), e.reason)
        }
    }

    func testANewDaemonTakesOverADeadOnesFile() throws {
        let l = link()
        try "4242\n".write(toFile: l.lockPath, atomically: false, encoding: .utf8)
        _ = try hold(l)
        XCTAssertEqual(contents(l.lockPath), "\(getpid())\n")
    }

    func testClaimIsIdempotentWithinAProcess() throws {
        // The public claim holds its lock until this test process exits; the
        // path is unique to this test.
        let l = link("idempotent")
        let traced = Lines()
        try l.claim(trace: { traced.append($0) })
        XCTAssertNoThrow(try l.claim())
        XCTAssertEqual(try l.probe(), .running(pid: getpid()))
        XCTAssertEqual(traced.all, ["claimed \(l.lockPath) (pid \(getpid()))"])
    }

    func testAClaimByAnotherHolderIsRefusedThroughThePublicAPI() throws {
        let l = link()
        _ = try hold(l)
        XCTAssertThrowsError(try l.claim()) { error in
            XCTAssertEqual(error as? DaemonLink.ClaimError, .alreadyRunning(pid: getpid(), path: l.lockPath))
        }
    }

    // MARK: - repair when the file is taken away (kqueue: macOS)

    private func waitUntil(_ what: String, _ condition: () -> Bool) {
        for _ in 0..<200 where !condition() { usleep(10_000) }
        XCTAssertTrue(condition(), what)
    }

    func testARemovedLockFileIsLockedAgain() throws {
        // `rm`, or macOS's daily clean-up of /tmp, under a running daemon.
        let l = link()
        _ = try hold(l)
        XCTAssertEqual(unlink(l.lockPath), 0)
        waitUntil("the lock file was not re-created") {
            (try? l.probe()) == .running(pid: getpid())
        }
        XCTAssertEqual(contents(l.lockPath), "\(getpid())\n")
        // …and it still keeps a second daemon out.
        if case .success(let fd) = LockFile.acquire(l.lockPath, attempts: 1) {
            close(fd)
            XCTFail("a second daemon claimed the re-created file")
        }
    }

    func testARenamedLockFileIsLockedAgain() throws {
        let l = link()
        _ = try hold(l)
        XCTAssertEqual(rename(l.lockPath, path("moved.lock")), 0)
        waitUntil("the lock file was not re-created") {
            (try? l.probe()) == .running(pid: getpid())
        }
    }

    // MARK: - status

    func testStatusRoundTrips() throws {
        let l = link()
        XCTAssertNil(l.readStatus())
        try l.writeStatus("perch: running\nhotkey: cmd-;")
        XCTAssertEqual(l.readStatus(), "perch: running\nhotkey: cmd-;")
    }

    // MARK: - the CLIKit outcomes

    func testNoDaemonIsExit3WithTheFamilyMessage() {
        let refused = link().requireRunning()
        XCTAssertEqual(refused, CLIKit.Outcome(
            exitCode: 3,
            stderr: "perch: no daemon running — start it with `perch` (or `PERCH_DEBUG=1 perch`) first\n"))
    }

    func testARunningDaemonLetsTheVerbThrough() throws {
        let l = link()
        _ = try hold(l)
        XCTAssertNil(l.requireRunning())
    }

    func testAnUnreadableLockIsExit3SayingWhy() throws {
        let l = link()
        try FileManager.default.createDirectory(atPath: l.lockPath, withIntermediateDirectories: false)
        XCTAssertEqual(l.requireRunning(), CLIKit.Outcome(
            exitCode: 3,
            stderr: "perch: cannot tell whether a daemon is running — \(l.lockPath): not a regular file\n"))
    }

    func testShowStatusIgnoresAStaleFileWhenNoDaemonRuns() throws {
        let l = link()
        try l.writeStatus("perch: running\n")      // left behind by a dead daemon
        XCTAssertEqual(l.showStatus().exitCode, 3)
        XCTAssertEqual(l.showStatus().stdout, "")
    }

    func testShowStatusPrintsTheFileOnce() throws {
        let l = link()
        _ = try hold(l)
        XCTAssertEqual(l.showStatus(), .ok("perch: running (no status written yet)"))

        try l.writeStatus("perch: running\nlast: grid")
        XCTAssertEqual(l.showStatus(), CLIKit.Outcome(exitCode: 0, stdout: "perch: running\nlast: grid\n"))

        try l.writeStatus("2026-12-15T00:00:00Z\tresumed bindings=3\n")   // chord's line ends in \n
        XCTAssertEqual(l.showStatus(), CLIKit.Outcome(exitCode: 0, stdout: "2026-12-15T00:00:00Z\tresumed bindings=3\n"))
    }

    func testSendWithoutADaemonPostsNothingAndExits3() {
        XCTAssertEqual(link().send("reload").exitCode, 3)
    }

    func testDoctorCheck() throws {
        let l = link()
        XCTAssertEqual(l.doctorCheck(), .info("Daemon", "not running — start it with `perch`"))
        _ = try hold(l)
        XCTAssertEqual(l.doctorCheck(), .info("Daemon", "running (pid \(getpid()))"))

        let broken = link("broken")
        try FileManager.default.createDirectory(atPath: broken.lockPath, withIntermediateDirectories: false)
        XCTAssertEqual(broken.doctorCheck(label: "daemon"), .verdict(
            false, "daemon", "cannot tell whether it is running — \(broken.lockPath): not a regular file"))
    }

    // MARK: - the observer's message

    func testAMessageKeepsStringsAndNumbers() {
        let note = Notification(
            name: Notification.Name("com.wand.app.control"), object: "show-menu",
            userInfo: ["items": "/tmp/items.toml", "x": 512.0, "y": -40.5, "count": 3, "skip": [1, 2]])
        XCTAssertEqual(DaemonLink.Message(note), DaemonLink.Message(
            command: "show-menu", strings: ["items": "/tmp/items.toml"],
            numbers: ["x": 512, "y": -40.5, "count": 3]))

        let bare = Notification(name: Notification.Name("com.perch.app.control"), object: nil)
        XCTAssertEqual(DaemonLink.Message(bare), DaemonLink.Message(command: ""))
    }
}

/// Trace lines collected from the claim's private queue.
private final class Lines: @unchecked Sendable {
    private let lock = NSLock()
    private var lines: [String] = []

    func append(_ line: String) {
        lock.lock(); defer { lock.unlock() }
        lines.append(line)
    }

    var all: [String] {
        lock.lock(); defer { lock.unlock() }
        return lines
    }
}
