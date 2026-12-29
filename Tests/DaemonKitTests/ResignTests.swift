// `daemon --resign`, without touching the machine: the apps are directories in
// a temporary folder, the commands are recorded instead of run, and a daemon is
// a lock on a file there, with a made-up pid in it. What the real security,
// codesign, brew and launchctl do is measured in docs/daemon-link.md.

import CLIKit
import Foundation
import XCTest
@testable import DaemonKit

final class ResignTests: XCTestCase {
    private var dir: URL!
    private var ran: [Command] = []
    private var said: [String] = []
    /// The signals sent, by pid.
    private var terminated: [Int32] = []
    /// The labels that launchd has loaded; `brew` stands for `brew services`.
    private var loaded: Set<String> = []
    /// What the daemon does on `quit` and on SIGTERM, and what a command that
    /// starts one does.
    private var onQuit: () -> Void = {}
    private var onTerminate: () -> Void = {}
    private var onStart: () -> Void = {}
    private var onPause: () -> Void = {}
    /// The descriptor that holds the lock while a daemon runs.
    private var daemon: Int32?

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("ResignTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        stopDaemon()
        try? FileManager.default.removeItem(at: dir)
    }

    private var link: DaemonLink {
        DaemonLink(app: "chord", controlName: "sill.test.\(dir.lastPathComponent)",
                   lockPath: dir.appendingPathComponent("chord.lock").path)
    }

    /// chord's `--resign`, on a machine whose login keychain holds `identities`
    /// and where only the commands in `working` (by file name) succeed.
    private func chord(identities: [String] = ["chord-dev"],
                       working: Set<String> = ["codesign", "brew", "launchctl", "open"]) -> Resign {
        let listed = identities.enumerated().map { i, name in
            "  \(i + 1)) \(String(repeating: "A", count: 40)) \"\(name)\"\n"
        }.joined()
        var resign = Resign(link: link, bundle: "Chord.app", identity: "chord-dev", otherAgents: ["com.chord.chord"])
        resign.homebrew = dir.appendingPathComponent("homebrew").path
        resign.applications = dir.appendingPathComponent("Applications").path
        resign.home = dir.appendingPathComponent("home").path
        resign.say = { self.said.append($0) }
        resign.quit = { self.onQuit() }
        resign.terminate = { self.terminated.append($0); self.onTerminate() }
        resign.pause = { self.onPause() }
        resign.execute = { command in
            self.ran.append(command)
            let name = (command.path as NSString).lastPathComponent
            switch (name, command.arguments.first) {
            case ("security", _):
                return Command.Result(status: 0, output: "Policy: Code Signing\n" + listed)
            case ("brew", _) where command.arguments[1] == "info":
                return Command.Result(status: 0, output: #"[{"name":"chord","loaded":\#(self.loaded.contains("brew"))}]"#)
            case ("launchctl", "print"):
                let label = (command.arguments[1] as NSString).lastPathComponent
                return Command.Result(status: self.loaded.contains(label) ? 0 : 113)
            default:
                guard working.contains(name) else { return Command.Result(status: 113) }
                if name != "codesign" { self.onStart() }
                return Command.Result(status: 0)
            }
        }
        return resign
    }

    private func startDaemon(_ pid: Int32) {
        guard daemon == nil, case let .success(fd) = LockFile.acquire(link.lockPath) else {
            return XCTFail("a daemon already holds the lock")
        }
        LockFile.writePid(fd, pid)
        daemon = fd
    }

    private func stopDaemon() {
        if let daemon { close(daemon) }
        daemon = nil
    }

    /// The commands that start a daemon, as a user types them.
    private var starts: [String] {
        ran.map(\.typed).filter {
            $0.hasPrefix("open ") || $0.hasPrefix("brew services restart") || $0.hasPrefix("launchctl kickstart")
        }
    }

    @discardableResult
    private func install(_ path: String) throws -> String {
        let url = dir.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url.path
    }

    private func arguments(of name: String) -> [[String]] {
        ran.filter { ($0.path as NSString).lastPathComponent == name }.map(\.arguments)
    }

    // MARK: - which app

    func testTheNewestCellarVersionIsSigned() throws {
        try install("homebrew/Cellar/chord/1.2.0/Chord.app")
        let newest = try install("homebrew/Cellar/chord/1.10.0/Chord.app")
        try install("Applications/Chord.app")

        XCTAssertEqual(chord().run().exitCode, 0)
        XCTAssertEqual(arguments(of: "codesign"), [["--force", "--sign", "chord-dev", newest]])
        XCTAssertEqual(said.first, "chord: found \(newest)")
    }

    func testACellarVersionWithoutTheAppIsPassedOver() throws {
        let kept = try install("homebrew/Cellar/chord/1.2.0/Chord.app")
        try install("homebrew/Cellar/chord/1.10.0")
        XCTAssertEqual(chord().installedApp(), kept)
    }

    func testWithoutHomebrewTheApplicationsFoldersAreSearchedInOrder() throws {
        let user = try install("home/Applications/Chord.app")
        XCTAssertEqual(chord().installedApp(), user)
        let shared = try install("Applications/Chord.app")
        XCTAssertEqual(chord().installedApp(), shared)
    }

    func testNoAppIsExit1AndRunsNothing() {
        let outcome = chord().run()
        XCTAssertEqual(outcome.exitCode, 1)
        XCTAssertTrue(outcome.stderr.hasPrefix("chord: no Chord.app in "), outcome.stderr)
        XCTAssertTrue(outcome.stderr.contains("`brew install akira-toriyama/tap/chord`"), outcome.stderr)
        XCTAssertEqual(ran, [])
    }

    // MARK: - which identity

    func testAnIdentityWithALongerNameIsNotThisOne() throws {
        try install("Applications/Chord.app")
        let outcome = chord(identities: ["chord-dev 2", "my chord-dev", "chord-de"]).run()
        XCTAssertEqual(outcome.exitCode, 1)
        XCTAssertTrue(outcome.stderr.hasPrefix(#"chord: no signing identity named "chord-dev""#), outcome.stderr)
        XCTAssertEqual(arguments(of: "codesign"), [], "signed with someone else's identity")
    }

    func testTheIdentityIsFoundAmongOthers() throws {
        try install("Applications/Chord.app")
        XCTAssertEqual(chord(identities: ["chord-dev 2", "chord-dev"]).run().exitCode, 0)
    }

    func testAMissingIdentityNamesTheScriptThatHomebrewShips() throws {
        try install("Applications/Chord.app")
        XCTAssertTrue(chord(identities: []).run().stderr.contains("\n  ./setup-signing-cert.sh\n"))

        try install("homebrew/share/chord")
        let script = dir.appendingPathComponent("homebrew/share/chord/setup-signing-cert.sh")
        try Data().write(to: script)
        XCTAssertTrue(chord(identities: []).run().stderr.contains("\n  \(script.path)\n  chord daemon --resign\n"))
    }

    // MARK: - signing and restarting

    func testAFailedCodesignIsExit1AndLeavesTheDaemonAlone() throws {
        try install("Applications/Chord.app")
        startDaemon(812)
        onQuit = { XCTFail("told the daemon to quit") }
        XCTAssertEqual(chord(working: ["brew", "open"]).run(), .fail(1, "chord: codesign failed (exit 113)"))
        XCTAssertEqual(starts, [])
    }

    func testWithNoDaemonAndNoAgentNothingIsStartedOrRegistered() throws {
        try install("Applications/Chord.app")
        XCTAssertEqual(chord().run(),
                       .ok("chord: no daemon was running, so none was started — start it with `chord`"))
        XCTAssertEqual(starts, [])
    }

    func testADaemonStartedByHandIsReplacedWithoutRegisteringAnAgent() throws {
        let app = try install("Applications/Chord.app")
        startDaemon(812)
        onQuit = stopDaemon
        onStart = { self.startDaemon(900) }
        XCTAssertEqual(chord().run(), .ok("chord: restarted it with `open -g -n \(app)`"))
        XCTAssertEqual(starts, ["open -g -n \(app)"])
        XCTAssertEqual(terminated, [])
    }

    func testADaemonStartedByHandIsStoppedBeforeTheServiceRestarts() throws {
        try install("Applications/Chord.app")
        loaded = ["brew", "com.chord.chord"]
        startDaemon(812)
        onQuit = stopDaemon
        onStart = { self.startDaemon(900) }
        XCTAssertEqual(chord().run(), .ok("chord: restarted it with `brew services restart chord`"))
        XCTAssertEqual(starts, ["brew services restart chord"])
    }

    func testALoadedServiceIsStartedWhenItsDaemonIsDown() throws {
        try install("Applications/Chord.app")
        loaded = ["brew"]
        onStart = { self.startDaemon(900) }
        XCTAssertEqual(chord().run(), .ok("chord: restarted it with `brew services restart chord`"))
    }

    func testAnotherLoadedAgentIsKickstarted() throws {
        try install("Applications/Chord.app")
        loaded = ["com.chord.chord"]
        startDaemon(812)
        // launchd starts the next daemon as soon as this one exits.
        onQuit = { self.stopDaemon(); self.startDaemon(850) }
        let kickstart = "launchctl kickstart gui/\(getuid())/com.chord.chord"
        XCTAssertEqual(chord().run(), .ok("chord: restarted it with `\(kickstart)`"))
        XCTAssertEqual(starts, [kickstart])
    }

    func testADaemonThatDoesNotHearQuitIsTerminated() throws {
        try install("Applications/Chord.app")
        startDaemon(812)
        onTerminate = stopDaemon
        onStart = { self.startDaemon(900) }
        XCTAssertEqual(chord().run().stderr, "")
        XCTAssertEqual(terminated, [812])
    }

    func testADaemonThatExitsAfterTheLastReadIsNotSignalled() throws {
        try install("Applications/Chord.app")
        startDaemon(812)
        var reads = 0
        onPause = {
            reads += 1
            if reads == 100 { self.stopDaemon() }
        }
        onStart = { self.startDaemon(900) }
        XCTAssertEqual(chord().run().stderr, "")
        XCTAssertEqual(terminated, [], "812 may be another process by now")
    }

    func testADaemonWhoseLockCannotBeReadAnyMoreIsNotSignalled() throws {
        let app = try install("Applications/Chord.app")
        startDaemon(812)
        onQuit = {
            unlink(self.link.lockPath)
            mkdir(self.link.lockPath, 0o755)
        }
        XCTAssertEqual(chord().run().stderr,
                       "chord: signed, but the old daemon is still running — stop it, then run `open -g -n \(app)`\n")
        XCTAssertEqual(terminated, [])
    }

    func testThePidInAnotherAccountsFileIsNotRead() throws {
        startDaemon(812)
        XCTAssertEqual(LockFile.readPid(daemon!), 812)
        XCTAssertNil(LockFile.readPid(daemon!, owner: getuid() + 1))
    }

    func testAnOldDaemonThatStaysIsNotCalledRestarted() throws {
        let app = try install("Applications/Chord.app")
        startDaemon(812)
        XCTAssertEqual(chord().run(), CLIKit.Outcome(exitCode: 0, stderr: "chord: signed, but the old daemon is still "
            + "running — stop it with `kill -9 812`, then run `open -g -n \(app)`\n"))
        XCTAssertEqual(starts, [])
    }

    func testAFailedStartIsNotCalledRestarted() throws {
        try install("Applications/Chord.app")
        loaded = ["brew"]
        startDaemon(812)
        onQuit = stopDaemon
        XCTAssertEqual(chord(working: ["codesign"]).run(), CLIKit.Outcome(exitCode: 0, stderr:
            "chord: signed, but `brew services restart chord` failed (exit 113) — run it yourself to see why\n"))
    }

    func testANewDaemonThatExitsAtOnceIsNotCalledRestarted() throws {
        try install("Applications/Chord.app")
        loaded = ["brew"]
        startDaemon(812)
        onQuit = stopDaemon
        onStart = {
            self.startDaemon(900)
            var reads = 0
            self.onPause = {
                reads += 1
                if reads == 5 { self.stopDaemon() }
            }
        }
        XCTAssertEqual(chord().run(), CLIKit.Outcome(exitCode: 0, stderr: "chord: signed, but no daemon stayed up after "
            + "`brew services restart chord` — /tmp/chord.log may say why; run it again once that is fixed\n"))
    }

    func testAnUnreadableLockStartsNothing() throws {
        try install("Applications/Chord.app")
        try install("chord.lock")
        XCTAssertEqual(chord().run().stderr, "chord: signed, but cannot tell whether a daemon is running — "
            + "\(link.lockPath): not a regular file\n")
        XCTAssertEqual(starts, [])
    }

    // MARK: - the commands

    func testNamesAreReadFromFindIdentitysList() {
        // Two self-signed identities. macOS 26.5 adds the remark, 26.7.3 does not.
        let list = """

            Policy: Code Signing
              Matching identities
              1) 71BCDA52BCF7006223CEB64C9D16A8586A494640 "chord-dev"
              2) E156A5BC1DCE5967BF67EB5CBFD31A0FBBCAD541 "chord-dev 2" (CSSMERR_TP_NOT_TRUSTED)
                 2 identities found

              Valid identities only
                 0 valid identities found

            """
        XCTAssertEqual(Resign.identities(in: list), ["chord-dev", "chord-dev 2"])
    }

    func testACommandReportsItsStatusAndOutput() {
        let echo = Command("/bin/sh", ["-c", "echo out; echo err >&2; exit 4"], .captured).run()
        XCTAssertEqual(echo.status, 4)
        XCTAssertEqual(echo.output, "out\n")
        XCTAssertEqual(Command("/nonexistent", [], .discarded).run().status, -1)
    }
}
