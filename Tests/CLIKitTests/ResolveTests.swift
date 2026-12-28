// The rules of CLIKit's header, one test (or more) each, on the app
// grammars of AppGrammars.swift. `resolve` is pure, so every expectation is a
// value: the Resolution, or the UsageError.

import XCTest
@testable import CLIKit

final class ResolveTests: XCTestCase {

    typealias R = CLIKit.Resolution
    typealias E = CLIKit.UsageError

    private func run(_ domain: String, _ verb: String, _ flags: [String: [String]]) -> Result<R, E> {
        .success(.run(CLIKit.Invocation(domain: domain, verb: verb, flags: flags)))
    }

    private func check(_ g: CLIKit.Grammar, _ argv: [String], _ want: Result<R, E>,
                       file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(CLIKit.resolve(argv, g), want, "argv \(argv)", file: file, line: line)
    }

    // MARK: Top level (rules 5 and 6)

    func testBareIsTheDaemon() {
        for g in Fixture.apps { check(g, [], .success(.bare)) }
    }

    func testTopLevelHelpAndVersionStandAlone() {
        let g = Fixture.chord
        check(g, ["--help"], .success(.help(domain: nil)))
        check(g, ["-h"], .success(.help(domain: nil)))
        check(g, ["--version"], .success(.version))
        check(g, ["-V"], .success(.version))
        check(g, ["--help", "config"], .failure(.unexpectedArgument("config", domain: nil)))
        check(g, ["-V", "--json"], .failure(.unexpectedArgument("--json", domain: nil)))
    }

    /// t-eyts discrepancy 9: wand gave no hint for a flag typed without a
    /// domain. Every app now does, through the one rule: a flag some domain
    /// knows only lacks its domain.
    func testFlagBeforeDomain() {
        check(Fixture.chord, ["--validate"], .failure(.flagBeforeDomain("--validate")))
        check(Fixture.wand, ["--reload"], .failure(.flagBeforeDomain("--reload")))
        check(Fixture.perch, ["--theme", "dracula"], .failure(.flagBeforeDomain("--theme")))
        check(Fixture.facet, ["--open", "tree"], .failure(.flagBeforeDomain("--open")))
    }

    /// A flag no domain knows is unknown, not misplaced. The hint is the
    /// nearest flag of the whole tool, the top level's own two included.
    func testAFlagNoDomainKnowsIsUnknown() {
        func unknown(_ g: CLIKit.Grammar, _ argv: [String], _ suggestion: String?, line: UInt = #line) {
            check(g, argv, .failure(.unknownFlag(argv[0], domain: nil, suggestion: suggestion)), line: line)
        }
        unknown(Fixture.halo, ["--foo"], nil)
        unknown(Fixture.halo, ["--emit-schem"], "--emit-schema")
        unknown(Fixture.chord, ["--valdate", "--strict"], "--validate")
        unknown(Fixture.perch, ["--them", "dracula"], "--theme")
        unknown(Fixture.chord, ["--hlep"], "--help")
        unknown(Fixture.chord, ["--versoin"], "--version")
        // A short token never hints a long flag.
        unknown(Fixture.chord, ["-x"], nil)
        unknown(Fixture.chord, ["-v"], nil)
    }

    func testUnknownDomainHintsTheNearest() {
        check(Fixture.chord, ["confg"], .failure(.unknownDomain("confg", suggestion: "config")))
        check(Fixture.chord, ["qurey"], .failure(.unknownDomain("qurey", suggestion: "query")))
        check(Fixture.chord, ["deamon"], .failure(.unknownDomain("deamon", suggestion: "daemon")))
        check(Fixture.perch, ["ay"], .failure(.unknownDomain("ay", suggestion: "ax")))
        // One edit for a two-letter word: `go` is two from `ax`.
        check(Fixture.perch, ["go"], .failure(.unknownDomain("go", suggestion: nil)))
        check(Fixture.chord, ["frobnicate"], .failure(.unknownDomain("frobnicate", suggestion: nil)))
        // The lone `-` (stdin) is not flag-shaped, so it is a word.
        check(Fixture.chord, ["-"], .failure(.unknownDomain("-", suggestion: nil)))
    }

    // MARK: Domain help (rule 5) — t-eyts discrepancy 1

    func testHelpAfterADomainIsThatDomainsHelp() {
        for g in Fixture.apps {
            for d in g.domains {
                check(g, [d.name, "--help"], .success(.help(domain: d.name)))
                check(g, [d.name, "-h"], .success(.help(domain: d.name)))
            }
        }
        // Reached left to right: after a verb is fine, after an error is not.
        check(Fixture.chord, ["config", "--validate", "--help"], .success(.help(domain: "config")))
        check(Fixture.chord, ["config", "--bogus", "--help"],
              .failure(.unknownFlag("--bogus", domain: "config", suggestion: nil)))
        // A value position takes `--help` verbatim (rule 7).
        check(Fixture.wand, ["cast", "--test", "--help"], run("cast", "--test", ["--test": ["--help"]]))
        // `-V` is top-level only.
        check(Fixture.chord, ["config", "-V"], .failure(.unknownFlag("-V", domain: "config", suggestion: nil)))
    }

    // MARK: One verb (rule 1)

    func testADomainTakesExactlyOneVerb() {
        check(Fixture.chord, ["config"], .failure(.missingVerb(domain: "config")))
        check(Fixture.chord, ["config", "--validate", "--doctor"],
              .failure(.incompatibleVerbs(["--validate", "--doctor"], domain: "config")))
        check(Fixture.chord, ["query", "--status", "--vars"],
              .failure(.incompatibleVerbs(["--status", "--vars"], domain: "query")))
        // A modifier without its verb is still a missing verb.
        check(Fixture.chord, ["config", "--strict"], .failure(.missingVerb(domain: "config")))
    }

    // MARK: Applicability (rule 2) — t-eyts discrepancy 3

    func testAModifierAppliesOnlyToTheVerbsThatListIt() {
        check(Fixture.chord, ["config", "--validate", "--include-dropped"],
              .failure(.notApplicable(modifier: "--include-dropped", verb: "--validate", domain: "config")))
        check(Fixture.chord, ["query", "--status", "--limit", "5"],
              .failure(.notApplicable(modifier: "--limit", verb: "--status", domain: "query")))
        // wand dropped --at / --selection / --title on `tome --validate`.
        check(Fixture.wand, ["tome", "--validate", "--items", "f.toml", "--at", "1", "2"],
              .failure(.notApplicable(modifier: "--at", verb: "--validate", domain: "tome")))
        // A modifier before its verb is still judged against that verb.
        check(Fixture.chord, ["config", "--include-dropped", "--validate"],
              .failure(.notApplicable(modifier: "--include-dropped", verb: "--validate", domain: "config")))
        // A flag of another domain is not a flag here at all.
        check(Fixture.chord, ["config", "--reload"],
              .failure(.unknownFlag("--reload", domain: "config", suggestion: nil)))
    }

    func testARequiredModifierMustBeGiven() {
        check(Fixture.wand, ["tome", "--validate"],
              .failure(.missingModifier("--items", verb: "--validate", domain: "tome")))
        check(Fixture.wand, ["tome", "--open", "--items", "m.toml"],
              .failure(.missingModifier("--at", verb: "--open", domain: "tome")))
        // Reported in the order the verb lists them.
        check(Fixture.wand, ["tome", "--open"],
              .failure(.missingModifier("--items", verb: "--open", domain: "tome")))
        check(Fixture.wand, ["tome", "--validate", "--items", "f.toml"],
              run("tome", "--validate", ["--validate": [], "--items": ["f.toml"]]))
    }

    // MARK: Standalone (rule 3) — perch overlay --theme

    func testAStandaloneModifierRunsAloneOrModifiesAVerb() {
        let g = Fixture.perch
        check(g, ["overlay", "--theme", "dracula"], run("overlay", "--theme", ["--theme": ["dracula"]]))
        check(g, ["overlay", "--theme", ""], run("overlay", "--theme", ["--theme": [""]]))
        check(g, ["overlay", "--activate", "--theme", "dracula"],
              run("overlay", "--activate", ["--activate": [], "--theme": ["dracula"]]))
        check(g, ["overlay", "--theme", "dracula", "--grid"],
              run("overlay", "--grid", ["--grid": [], "--theme": ["dracula"]]))
        check(g, ["overlay"], .failure(.missingVerb(domain: "overlay")))
        check(g, ["overlay", "--activate", "--grid", "--theme", "x"],
              .failure(.incompatibleVerbs(["--activate", "--grid"], domain: "overlay")))
    }

    /// Given alone, a standalone modifier stands in for the verb, so two of
    /// them are two verbs; and a modifier that needs a verb still needs one.
    func testStandaloneModifiersCountAsVerbsWhenAlone() {
        let g = CLIKit.Grammar(tool: "t", version: "0", summary: "s", bare: "b", domains: [
            CLIKit.Domain("d", "d", verbs: [
                Fixture.verb("--go", "go", modifiers: ["--a", "--b", "--plain"]),
            ], modifiers: [
                Fixture.modifier("--a", .takes("A"), "a", standalone: true),
                Fixture.modifier("--b", .takes("B"), "b", standalone: true),
                Fixture.modifier("--plain", "plain"),
            ]),
        ])
        check(g, ["d", "--a", "1", "--b", "2"], .failure(.incompatibleVerbs(["--a", "--b"], domain: "d")))
        check(g, ["d", "--a", "1", "--plain"], .failure(.missingVerb(domain: "d")))
        check(g, ["d", "--go", "--a", "1", "--b", "2", "--plain"],
              run("d", "--go", ["--go": [], "--a": ["1"], "--b": ["2"], "--plain": []]))
    }

    // MARK: Duplicates (rule 4) — t-eyts discrepancy 2

    func testAFlagGivenTwiceIsAnError() {
        check(Fixture.chord, ["daemon", "--reload", "--reload"],
              .failure(.duplicateFlag("--reload", domain: "daemon")))
        check(Fixture.perch, ["overlay", "--theme", "a", "--theme", "b"],
              .failure(.duplicateFlag("--theme", domain: "overlay")))
        check(Fixture.facet, ["view", "--open", "tree", "--width", "1", "--width", "2"],
              .failure(.duplicateFlag("--width", domain: "view")))
    }

    // MARK: Values (rule 7 — D0)

    func testRequiredValuesAreTakenVerbatim() {
        check(Fixture.wand, ["tome", "--open", "--items", "m.toml", "--at", "-1280", "-300"],
              run("tome", "--open", ["--open": [], "--items": ["m.toml"], "--at": ["-1280", "-300"]]))
        check(Fixture.wand, ["tome", "--open", "--items", "-config.toml", "--at", "0", "0", "--selection", "-rf"],
              run("tome", "--open", ["--open": [], "--items": ["-config.toml"], "--at": ["0", "0"],
                                     "--selection": ["-rf"]]))
        check(Fixture.facet, ["view", "--open", "tree", "--pos-x", "-100", "--pos-y", "-50",
                              "--width", "400", "--height", "600"],
              run("view", "--open", ["--open": ["tree"], "--pos-x": ["-100"], "--pos-y": ["-50"],
                                     "--width": ["400"], "--height": ["600"]]))
        check(Fixture.facet, ["workspace", "--focus", "-work"],
              run("workspace", "--focus", ["--focus": ["-work"]]))
        check(Fixture.facet, ["workspace", "--rename", ""],
              run("workspace", "--rename", ["--rename": [""]]))
        // No `--` terminator any more: in value position it is a value.
        check(Fixture.facet, ["workspace", "--rename", "--"],
              run("workspace", "--rename", ["--rename": ["--"]]))
        check(Fixture.facet, ["section", "--match", "2", "app=Safari or tag~=web"],
              run("section", "--match", ["--match": ["2", "app=Safari or tag~=web"]]))
    }

    func testTheOptionalTrailingValueStopsAtAFlag() {
        let g = Fixture.wand
        check(g, ["cast", "--test", "DLU"], run("cast", "--test", ["--test": ["DLU"]]))
        check(g, ["cast", "--test", "DLU", "com.apple.Safari"],
              run("cast", "--test", ["--test": ["DLU", "com.apple.Safari"]]))
        check(g, ["cast", "--test", "-L", "-"], run("cast", "--test", ["--test": ["-L", "-"]]))
        check(g, ["cast", "--test", "DLU", "--record"],
              .failure(.incompatibleVerbs(["--test", "--record"], domain: "cast")))
        check(g, ["cast", "--test", "DLU", "Safari", "extra"],
              .failure(.unexpectedArgument("extra", domain: "cast")))
    }

    func testMissingValues() {
        check(Fixture.wand, ["tome", "--open", "--items"],
              .failure(.missingValue(flag: "--items", domain: "tome", expected: 1, got: 0)))
        check(Fixture.wand, ["tome", "--open", "--items", "m", "--at", "800"],
              .failure(.missingValue(flag: "--at", domain: "tome", expected: 2, got: 1)))
        check(Fixture.wand, ["cast", "--test"],
              .failure(.missingValue(flag: "--test", domain: "cast", expected: 1, got: 0)))
    }

    // MARK: Unknown flags and stray words (rule 6)

    func testUnknownFlagHintsTheNearestFlagOfTheDomain() {
        check(Fixture.facet, ["view", "--open", "rail", "--edg", "left"],
              .failure(.unknownFlag("--edg", domain: "view", suggestion: "--edge")))
        check(Fixture.chord, ["config", "--valdate"],
              .failure(.unknownFlag("--valdate", domain: "config", suggestion: "--validate")))
        check(Fixture.chord, ["config", "--hlep"],
              .failure(.unknownFlag("--hlep", domain: "config", suggestion: "--help")))
        check(Fixture.chord, ["query", "--bogus"],
              .failure(.unknownFlag("--bogus", domain: "query", suggestion: nil)))
        // In flag position `--` is just an unknown flag.
        check(Fixture.chord, ["config", "--validate", "--"],
              .failure(.unknownFlag("--", domain: "config", suggestion: nil)))
        // A short token never hints a long flag.
        check(Fixture.chord, ["query", "--recent-fires", "-1"],
              .failure(.unknownFlag("-1", domain: "query", suggestion: nil)))
    }

    func testAWordWhereAFlagBelongs() {
        check(Fixture.chord, ["config", "foo"], .failure(.unexpectedArgument("foo", domain: "config")))
        check(Fixture.chord, ["config", "--validate", "foo"],
              .failure(.unexpectedArgument("foo", domain: "config")))
        check(Fixture.chord, ["config", "-"], .failure(.unexpectedArgument("-", domain: "config")))
        check(Fixture.chord, ["config", ""], .failure(.unexpectedArgument("", domain: "config")))
    }

    // MARK: Without domains (rule 9) — glance

    private func glance(_ argv: [String], _ flags: [String: [String]], line: UInt = #line) {
        check(Fixture.glance, argv, run("", "", flags), line: line)
    }

    func testWithoutDomainsEveryFlagModifiesTheOneAction() {
        glance([], [:])
        glance(["--markdown"], ["--markdown": []])
        glance(["--title", "T", "--at", "10", "20", "--markdown"],
               ["--title": ["T"], "--at": ["10", "20"], "--markdown": []])
        var argv: [String] = [], flags: [String: [String]] = [:]
        for m in Fixture.glance.modifiers {
            glance([m.flag] + sample(m.arity), [m.flag: sample(m.arity)])
            argv += [m.flag] + sample(m.arity)
            flags[m.flag] = sample(m.arity)
        }
        glance(argv, flags)
    }

    /// Rule 7 holds: a value is taken verbatim, whatever it looks like.
    func testWithoutDomainsValuesAreVerbatim() {
        glance(["--at", "-1440", "-90"], ["--at": ["-1440", "-90"]])
        glance(["--title", "--help"], ["--title": ["--help"]])
        glance(["--title", ""], ["--title": [""]])
    }

    /// `--help` and `--version` answer in any flag position, the first of them
    /// winning over what follows, as `<domain> --help` does.
    func testWithoutDomainsHelpAndVersionAnswerInAnyFlagPosition() {
        let g = Fixture.glance
        for (flag, want) in [("--help", R.help(domain: nil)), ("-h", .help(domain: nil)),
                             ("--version", .version), ("-V", .version)] {
            check(g, [flag], .success(want))
            check(g, ["--markdown", flag], .success(want))
            check(g, [flag, "--bogus"], .success(want))
            check(g, ["--bogus", flag], .failure(.unknownFlag("--bogus", domain: "", suggestion: nil)))
        }
    }

    func testWithoutDomainsUsageErrors() {
        let g = Fixture.glance
        check(g, ["--copy", "--copy"], .failure(.duplicateFlag("--copy", domain: "")))
        check(g, ["--at", "100"], .failure(.missingValue(flag: "--at", domain: "", expected: 2, got: 1)))
        check(g, ["--title"], .failure(.missingValue(flag: "--title", domain: "", expected: 1, got: 0)))
        check(g, ["notes.md"], .failure(.unexpectedArgument("notes.md", domain: "")))
        check(g, ["--copy", "notes.md"], .failure(.unexpectedArgument("notes.md", domain: "")))
        check(g, ["--markdwon"], .failure(.unknownFlag("--markdwon", domain: "", suggestion: "--markdown")))
        check(g, ["--copy", "--versoin"], .failure(.unknownFlag("--versoin", domain: "", suggestion: "--version")))
        check(g, ["-v"], .failure(.unknownFlag("-v", domain: "", suggestion: nil)))
    }

    func testWithoutDomainsTheActionMayTakeNoFlag() {
        let g = Fixture.flagless
        check(g, [], run("", "", [:]))
        check(g, ["--help"], .success(.help(domain: nil)))
        check(g, ["--version"], .success(.version))
        check(g, ["--foo"], .failure(.unknownFlag("--foo", domain: "", suggestion: nil)))
        check(g, ["foo"], .failure(.unexpectedArgument("foo", domain: "")))
    }

    // MARK: No command (rule 10)

    func testNoCommandLeavesTheTopLevel() {
        let g = Fixture.noCommand
        check(g, [], .success(.bare))
        for flag in ["--help", "-h"] { check(g, [flag], .success(.help(domain: nil))) }
        for flag in ["--version", "-V"] { check(g, [flag], .success(.version)) }
        check(g, ["--help", "x"], .failure(.unexpectedArgument("x", domain: nil)))
        check(g, ["--foo"], .failure(.unknownFlag("--foo", domain: nil, suggestion: nil)))
        check(g, ["--versoin"], .failure(.unknownFlag("--versoin", domain: nil, suggestion: "--version")))
        for word in ["config", "-", ""] { check(g, [word], .failure(.unexpectedArgument(word, domain: nil))) }
    }

    // MARK: The app tables, exhaustively

    /// Every verb of every app resolves, with values for its arity and its
    /// required modifiers; then again with each optional modifier added.
    func testEveryVerbOfEveryAppResolves() {
        for g in Fixture.apps {
            for d in g.domains {
                for v in d.verbs {
                    var argv = [d.name, v.flag] + sample(v.arity)
                    var flags: [String: [String]] = [v.flag: sample(v.arity)]
                    for r in v.requires {
                        let m = d.modifiers.first { $0.flag == r }!
                        argv += [r] + sample(m.arity)
                        flags[r] = sample(m.arity)
                    }
                    check(g, argv, run(d.name, v.flag, flags))
                    for name in v.modifiers {
                        let m = d.modifiers.first { $0.flag == name }!
                        var more = flags
                        more[name] = sample(m.arity)
                        check(g, argv + [name] + sample(m.arity), run(d.name, v.flag, more))
                    }
                }
                for m in d.modifiers where m.standalone != nil {
                    check(g, [d.name, m.flag] + sample(m.arity), run(d.name, m.flag, [m.flag: sample(m.arity)]))
                }
            }
        }
    }

    /// A `-`-leading value for every required slot — the D0 hazard on every flag.
    private func sample(_ arity: CLIKit.Arity) -> [String] {
        arity.required.map { "-\($0.lowercased())" }
    }
}
