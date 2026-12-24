// `daemon --resign`, without touching the machine: the apps are directories in
// a temporary folder, and the commands are recorded instead of run. What the
// real security, codesign and launchctl do is measured in docs/daemon-link.md.

import CLIKit
import Foundation
import XCTest
@testable import DaemonKit

final class ResignTests: XCTestCase {
    private var dir: URL!
    private var ran: [Command] = []
    private var said: [String] = []

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("ResignTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: dir)
    }

    /// chord's `--resign`, on a machine whose login keychain holds `identities`
    /// and where only the commands in `working` (by file name) succeed.
    private func chord(identities: [String] = ["chord-dev"], working: Set<String> = ["codesign", "brew"],
                       agents: [String] = ["homebrew.mxcl.chord"]) -> Resign {
        let listed = identities.enumerated().map { i, name in
            "  \(i + 1)) \(String(repeating: "A", count: 40)) \"\(name)\"\n"
        }.joined()
        var resign = Resign(app: "chord", bundle: "Chord.app", identity: "chord-dev", agents: agents)
        resign.homebrew = dir.appendingPathComponent("homebrew").path
        resign.applications = dir.appendingPathComponent("Applications").path
        resign.home = dir.appendingPathComponent("home").path
        resign.say = { self.said.append($0) }
        resign.execute = { command in
            self.ran.append(command)
            let name = (command.path as NSString).lastPathComponent
            if name == "security" { return Command.Result(status: 0, output: "Policy: Code Signing\n" + listed) }
            return Command.Result(status: working.contains(name) ? 0 : 113)
        }
        return resign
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

        XCTAssertEqual(chord().run(), .ok("chord: restarted it with `brew services restart chord`"))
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

    func testAFailedCodesignIsExit1AndRestartsNothing() throws {
        try install("Applications/Chord.app")
        XCTAssertEqual(chord(working: ["brew"]).run(), .fail(1, "chord: codesign failed (exit 113)"))
        XCTAssertEqual(arguments(of: "brew"), [])
        XCTAssertEqual(arguments(of: "launchctl"), [])
    }

    func testWithoutBrewServicesTheAgentIsKickstarted() throws {
        try install("Applications/Chord.app")
        XCTAssertEqual(chord(working: ["codesign", "launchctl"]).run(),
                       .ok("chord: restarted it with `launchctl kickstart`, as homebrew.mxcl.chord"))
        XCTAssertEqual(arguments(of: "launchctl"), [["kickstart", "-k", "gui/\(getuid())/homebrew.mxcl.chord"]])
    }

    func testAFailedRestartIsStillExit0AndTriesEveryAgent() throws {
        try install("Applications/Chord.app")
        let outcome = chord(working: ["codesign"], agents: ["homebrew.mxcl.chord", "com.chord.chord"]).run()
        XCTAssertEqual(outcome.exitCode, 0)
        XCTAssertEqual(outcome.stderr, "chord: signed, but the daemon could not be restarted — "
            + "quit it if it is running, then start it with `chord`\n")
        XCTAssertEqual(arguments(of: "launchctl").map(\.last), [
            "gui/\(getuid())/homebrew.mxcl.chord", "gui/\(getuid())/com.chord.chord",
        ])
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
