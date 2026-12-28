// dispatch → Outcome, end to end on the app grammars: which handler ran, what
// help and version print, and the exact stderr line of every usage error.
// Modelled on chord's CLIDispatchTests (chord d90962b), whose dispatch /
// SubcommandOutcome / applyOutcome shape this module lifted.
//
// `CLIKit.finish` exits the process, so no test calls it; what it writes is
// exactly an Outcome's two strings, and those are what these tests pin.

import XCTest
@testable import CLIKit

final class DispatchTests: XCTestCase {

    /// XCTest runs every test method on the main thread; `assumeIsolated` says
    /// so to the compiler. (A `@MainActor` test class would say it too, but
    /// swift-corelibs-xctest cannot discover one, and this pure module's
    /// suite also runs on Linux.)
    private func dispatch(_ argv: [String], _ g: CLIKit.Grammar) -> CLIKit.Outcome? {
        MainActor.assumeIsolated { CLIKit.dispatch(argv, g) }
    }

    private func usage(_ argv: [String], _ g: CLIKit.Grammar, _ line: String,
                       file: StaticString = #filePath, line l: UInt = #line) {
        XCTAssertEqual(dispatch(argv, g), .fail(2, line), file: file, line: l)
    }

    // MARK: bare · help · version

    func testBareReturnsNilSoTheAppRunsItsDaemon() {
        XCTAssertNil(dispatch([], Fixture.chord))
    }

    func testVersion() {
        XCTAssertEqual(dispatch(["--version"], Fixture.chord), .ok("chord 1.0.0"))
        XCTAssertEqual(dispatch(["-V"], Fixture.chord), .ok("chord 1.0.0"))
    }

    func testHelpIsTheRenderedHelp() {
        XCTAssertEqual(dispatch(["--help"], Fixture.chord), .ok(CLIKit.help(Fixture.chord)))
        XCTAssertEqual(dispatch(["-h"], Fixture.chord), .ok(CLIKit.help(Fixture.chord)))
        XCTAssertEqual(dispatch(["query", "--help"], Fixture.chord),
                       .ok(CLIKit.help(Fixture.chord, domain: "query")))
    }

    // MARK: handlers

    func testTheVerbsHandlerRunsWithItsValues() {
        XCTAssertEqual(dispatch(["tome", "--open", "--items", "m.toml", "--at", "-1", "2"], Fixture.wand),
                       .ok("tome --open --at[-1,2] --items[m.toml] --open[]"))
        XCTAssertEqual(dispatch(["query", "--recent-fires", "--limit", "10"], Fixture.chord),
                       .ok("query --recent-fires --limit[10] --recent-fires[]"))
    }

    func testAStandaloneModifierRunsItsOwnHandler() {
        XCTAssertEqual(dispatch(["overlay", "--theme", ""], Fixture.perch), .ok("overlay --theme --theme[]"))
        XCTAssertEqual(dispatch(["overlay", "--grid", "--theme", "dracula"], Fixture.perch),
                       .ok("overlay --grid --grid[] --theme[dracula]"))
    }

    func testAHandlersOutcomeIsReturnedAsIs() {
        let g = CLIKit.Grammar(tool: "t", version: "0", summary: "s", bare: "b", domains: [
            CLIKit.Domain("d", "d", verbs: [
                CLIKit.Verb("--fail", "fail", needsDaemon: true) { _ in .fail(3, "t: no daemon running") },
                CLIKit.Verb("--printed", "printed") { _ in .code(1) },
            ]),
        ])
        XCTAssertEqual(dispatch(["d", "--fail"], g),
                       CLIKit.Outcome(exitCode: 3, stdout: "", stderr: "t: no daemon running\n"))
        XCTAssertEqual(dispatch(["d", "--printed"], g), CLIKit.Outcome(exitCode: 1))
    }

    /// `dispatch` asserts that this is nil: an exit 3 help does not list means
    /// the table lacks a `needsDaemon`.
    func testAnExit3TheTableDoesNotDeclareIsReported() {
        let refused = CLIKit.Outcome.fail(3, "no daemon running")
        func report(_ g: CLIKit.Grammar, _ domain: String, _ verb: String,
                    _ outcome: CLIKit.Outcome? = nil) -> String? {
            g.undeclaredDaemonExit(outcome ?? refused, of: CLIKit.Invocation(domain: domain, verb: verb, flags: [:]))
        }
        XCTAssertEqual(report(Fixture.chord, "config", "--show"),
                       "`chord config --show` exited 3 but does not declare `needsDaemon: true`, "
                         + "which is what lists exit 3 in help")
        XCTAssertNil(report(Fixture.chord, "config", "--show", .code(1)))
        XCTAssertNil(report(Fixture.chord, "daemon", "--show"))
        XCTAssertNil(report(Fixture.perch, "overlay", "--theme"))
        // wand gives 3 a second meaning in `exitCodes`, so help lists it.
        XCTAssertNil(report(Fixture.wand, "cast", "--record"))
    }

    // MARK: without domains

    func testWithoutDomainsTheHandlerRunsForEveryArgvBareIncluded() {
        let g = Fixture.glance
        XCTAssertEqual(dispatch([], g), .ok(""))
        XCTAssertEqual(dispatch(["--markdown", "--at", "-1", "2"], g), .ok("--at[-1,2] --markdown[]"))
        XCTAssertEqual(dispatch(["--copy", "--help"], g), .ok(CLIKit.help(g)))
        XCTAssertEqual(dispatch(["-V"], g), .ok("glance 1.0.0"))
    }

    func testWithoutDomainsUsageErrorLines() {
        let g = Fixture.glance
        usage(["--bogus"], g, "glance: unknown flag '--bogus'. See `glance --help`.")
        usage(["--markdwon"], g,
              "glance: unknown flag '--markdwon' (did you mean '--markdown'?). See `glance --help`.")
        usage(["--at", "800"], g, "glance: '--at' needs 2 values (X Y), got 1. See `glance --help`.")
        usage(["--title"], g, "glance: '--title' needs 1 value (TEXT), got 0. See `glance --help`.")
        usage(["--copy", "--copy"], g, "glance: '--copy' is given twice. See `glance --help`.")
        usage(["notes.md"], g,
              "glance: unexpected argument 'notes.md': no flag before it takes a value. See `glance --help`.")
    }

    // MARK: no command, no flag

    func testNoCommandAnswersHelpAndVersionOnly() {
        let g = Fixture.noCommand
        XCTAssertNil(dispatch([], g))
        XCTAssertEqual(dispatch(["--help"], g), .ok(CLIKit.help(g)))
        XCTAssertEqual(dispatch(["--version"], g), .ok("myapp 0.1.0"))
        usage(["--foo"], g, "myapp: unknown flag '--foo'. See `myapp --help`.")
        usage(["--versoin"], g,
              "myapp: unknown flag '--versoin' (did you mean `myapp --version`?). See `myapp --help`.")
        usage(["config"], g, "myapp: unexpected argument 'config'. See `myapp --help`.")
        usage(["--version", "x"], g, "myapp: unexpected argument 'x'. See `myapp --help`.")
    }

    func testAFlaglessActionRunsForABareArgvOnly() {
        let g = Fixture.flagless
        XCTAssertEqual(dispatch([], g), .ok(""))
        XCTAssertEqual(dispatch(["--help"], g), .ok(CLIKit.help(g)))
        XCTAssertEqual(dispatch(["--version"], g), .ok("once 0.1.0"))
        usage(["--foo"], g, "once: unknown flag '--foo'. See `once --help`.")
        usage(["foo"], g, "once: unexpected argument 'foo': no flag before it takes a value. See `once --help`.")
    }

    // MARK: usage errors — one line on stderr, exit 2, pointing at the help that answers it

    func testUsageErrorLines() {
        let c = Fixture.chord
        usage(["--validate"], c,
              "chord: '--validate' needs a domain before it: `chord config --validate`. See `chord --help`.")
        usage(["--show"], c,
              "chord: '--show' needs a domain before it: `chord config --show` or `chord daemon --show`. "
                + "See `chord --help`.")
        usage(["--bogus"], c, "chord: unknown flag '--bogus'. Domains: config daemon query. See `chord --help`.")
        usage(["--valdate"], c,
              "chord: unknown flag '--valdate' (did you mean `chord config --validate`?). "
                + "Domains: config daemon query. See `chord --help`.")
        usage(["--sho"], c,
              "chord: unknown flag '--sho' (did you mean `chord config --show` or `chord daemon --show`?). "
                + "Domains: config daemon query. See `chord --help`.")
        usage(["--versoin"], c,
              "chord: unknown flag '--versoin' (did you mean `chord --version`?). "
                + "Domains: config daemon query. See `chord --help`.")
        usage(["confg"], c,
              "chord: unknown domain 'confg' (did you mean 'config'?). Domains: config daemon query. "
                + "See `chord --help`.")
        usage(["frobnicate"], c,
              "chord: unknown domain 'frobnicate'. Domains: config daemon query. See `chord --help`.")
        usage(["--help", "config"], c, "chord: unexpected argument 'config'. See `chord --help`.")
        usage(["config", "foo"], c,
              "chord: unexpected argument 'foo': no flag before it takes a value. See `chord config --help`.")
        usage(["config", "--valdate"], c,
              "chord: unknown flag '--valdate' for `chord config` (did you mean '--validate'?). "
                + "See `chord config --help`.")
        usage(["query", "--bogus"], c, "chord: unknown flag '--bogus' for `chord query`. See `chord query --help`.")
        usage(["query", "--recent-fires", "--limit"], c,
              "chord: '--limit' needs 1 value (N), got 0. See `chord query --help`.")
        usage(["daemon", "--reload", "--reload"], c,
              "chord: '--reload' is given twice. See `chord daemon --help`.")
        usage(["config"], c,
              "chord: `chord config` needs a verb: --validate --show --doctor --emit-schema --observe. "
                + "See `chord config --help`.")
        usage(["config", "--validate", "--doctor"], c,
              "chord: `chord config` takes one verb, got --validate --doctor. See `chord config --help`.")
        usage(["config", "--validate", "--include-dropped"], c,
              "chord: '--include-dropped' has no effect with --validate. See `chord config --help`.")

        let w = Fixture.wand
        usage(["tome", "--open", "--items", "m.toml"], w,
              "wand: `wand tome --open` needs --at X Y. See `wand tome --help`.")
        usage(["tome", "--open", "--items", "m", "--at", "800"], w,
              "wand: '--at' needs 2 values (X Y), got 1. See `wand tome --help`.")
    }

    /// Whatever the app, a usage error is one `<tool>: ` line and exit 2.
    func testEveryUsageErrorIsOneLineAndExit2() {
        let argvs = [["--x"], ["nope"], ["-h", "x"]]
        for g in Fixture.apps {
            for argv in argvs + g.domains.map({ [$0.name] }) + g.domains.map({ [$0.name, "--x"] }) {
                guard let out = dispatch(argv, g) else { XCTFail("\(g.tool) \(argv): nil"); continue }
                XCTAssertEqual(out.exitCode, CLIKit.ExitCode.usage, "\(g.tool) \(argv)")
                XCTAssertEqual(out.stdout, "", "\(g.tool) \(argv)")
                XCTAssertTrue(out.stderr.hasPrefix("\(g.tool): "), "\(g.tool) \(argv): \(out.stderr)")
                XCTAssertEqual(out.stderr.filter { $0 == "\n" }.count, 1, "\(g.tool) \(argv): \(out.stderr)")
                XCTAssertTrue(out.stderr.hasSuffix("--help`.\n"), "\(g.tool) \(argv): \(out.stderr)")
            }
        }
    }

    // MARK: Outcome

    func testOutcomeShapes() {
        XCTAssertEqual(CLIKit.Outcome.ok("hello"), CLIKit.Outcome(exitCode: 0, stdout: "hello\n"))
        XCTAssertEqual(CLIKit.Outcome.ok(), CLIKit.Outcome(exitCode: 0))
        XCTAssertEqual(CLIKit.Outcome.fail(7, "bad"), CLIKit.Outcome(exitCode: 7, stderr: "bad\n"))
        XCTAssertEqual(CLIKit.Outcome.code(42), CLIKit.Outcome(exitCode: 42, stdout: "", stderr: ""))
        XCTAssertEqual(CLIKit.ExitCode.ok, 0)
        XCTAssertEqual(CLIKit.ExitCode.usage, 2)
        XCTAssertEqual(CLIKit.ExitCode.daemonNotRunning, 3)
    }
}
