// What `Grammar.init` refuses. It crashes on a problem (a broken table is a
// programming error), so these tests read the problem list it checks.

import XCTest
@testable import CLIKit

final class GrammarTests: XCTestCase {

    private func problems(tool: String = "t", _ domains: [CLIKit.Domain],
                          exitCodes: [Int32: String] = [:]) -> [String] {
        CLIKit.Grammar.problems(tool: tool, domains: domains, exitCodes: exitCodes)
    }

    private func domain(_ name: String = "d", verbs: [CLIKit.Verb], modifiers: [CLIKit.Modifier] = []) -> CLIKit.Domain {
        CLIKit.Domain(name, "summary", verbs: verbs, modifiers: modifiers)
    }

    private func verb(_ flag: String = "--go", modifiers: [String] = [], requires: [String] = []) -> CLIKit.Verb {
        Fixture.verb(flag, "summary", modifiers: modifiers, requires: requires)
    }

    func testTheAppTablesAreConsistent() {
        for g in Fixture.apps + [HelpTests.demo] {
            XCTAssertEqual(CLIKit.Grammar.problems(tool: g.tool, domains: g.domains, exitCodes: g.exitCodes), [],
                           g.tool)
        }
    }

    func testNames() {
        XCTAssertEqual(problems(tool: "two words", [domain(verbs: [verb()])]),
                       ["tool name 'two words' must be one word"])
        XCTAssertEqual(problems([domain("--d", verbs: [verb()])]),
                       ["domain name '--d' must be one word that does not start with '-'"])
        XCTAssertEqual(problems([domain(verbs: [verb()]), domain(verbs: [verb()])]),
                       ["domain 'd' declared twice"])
        XCTAssertEqual(problems([domain(verbs: [])]), ["domain 'd' has no verb"])
    }

    func testFlags() {
        XCTAssertEqual(problems([domain(verbs: [verb("-g")])]),
                       ["'-g' in 'd' must be a long flag: '--' then a word"])
        XCTAssertEqual(problems([domain(verbs: [verb("--go=1")])]),
                       ["'--go=1' in 'd' must be a long flag: '--' then a word"])
        XCTAssertEqual(problems([domain(verbs: [verb("--help")])]),
                       ["'--help' in 'd' is reserved for domain help"])
        XCTAssertEqual(problems([domain(verbs: [verb(), verb()])]), ["'--go' declared twice in 'd'"])
        XCTAssertEqual(problems([domain(verbs: [verb(modifiers: ["--go"])],
                                        modifiers: [Fixture.modifier("--go", "m")])]),
                       ["'--go' declared twice in 'd'"])
        XCTAssertEqual(problems([domain(verbs: [Fixture.verb("--go", .takes("TWO WORDS"), "s")])]),
                       ["value label 'TWO WORDS' of '--go' in 'd' must be one word"])
    }

    func testModifierLists() {
        XCTAssertEqual(problems([domain(verbs: [verb(modifiers: ["--nope"])])]),
                       ["verb '--go' in 'd' lists '--nope', which is not a modifier of 'd'"])
        XCTAssertEqual(problems([domain(verbs: [verb(modifiers: ["--m"], requires: ["--m"])],
                                        modifiers: [Fixture.modifier("--m", "m")])]),
                       ["verb '--go' in 'd' lists '--m' as both optional and required"])
        XCTAssertEqual(problems([domain(verbs: [verb(modifiers: ["--m", "--m"])],
                                        modifiers: [Fixture.modifier("--m", "m")])]),
                       ["verb '--go' in 'd' lists a modifier twice"])
        XCTAssertEqual(problems([domain(verbs: [verb()], modifiers: [Fixture.modifier("--m", "m")])]),
                       ["modifier '--m' in 'd' is listed by no verb"])
        XCTAssertEqual(problems([domain(verbs: [verb()],
                                        modifiers: [Fixture.modifier("--m", .takes("V"), "m", standalone: true)])]),
                       ["standalone modifier '--m' in 'd' is listed by no verb — declare it as a verb"])
        XCTAssertEqual(problems([domain(verbs: [verb(modifiers: ["--m"])],
                                        modifiers: [CLIKit.Modifier("--m", "m", needsDaemon: true)])]),
                       ["modifier '--m' in 'd' needs the daemon but is not standalone — declare it on the verbs"])
    }

    func testExitCodes() {
        XCTAssertEqual(problems([domain(verbs: [verb()])], exitCodes: [256: "x", -1: "y"]),
                       ["exit code -1 is outside 0...255", "exit code 256 is outside 0...255"])
    }

    func testAGrammarWithoutDomains() {
        func problems(tool: String = "t", _ modifiers: [CLIKit.Modifier],
                      exitCodes: [Int32: String] = [:]) -> [String] {
            CLIKit.Grammar.problems(tool: tool, modifiers: modifiers, exitCodes: exitCodes)
        }
        let m = Fixture.modifier("--m", "m")
        XCTAssertEqual(problems(Fixture.glance.modifiers), [])
        XCTAssertEqual(problems(tool: "two words", [m]), ["tool name 'two words' must be one word"])
        XCTAssertEqual(problems([m, m]), ["'--m' declared twice"])
        XCTAssertEqual(problems([Fixture.modifier("-m", "m")]), ["'-m' must be a long flag: '--' then a word"])
        XCTAssertEqual(problems([Fixture.modifier("--help", "h"), Fixture.modifier("--version", "v")]),
                       ["'--help' is reserved for help", "'--version' is reserved for the version"])
        XCTAssertEqual(problems([Fixture.modifier("--m", .takes("TWO WORDS"), "m")]),
                       ["value label 'TWO WORDS' of '--m' must be one word"])
        let refused = "modifier '--m' is standalone or needs the daemon, which only a grammar with domains allows"
        XCTAssertEqual(problems([Fixture.modifier("--m", .flag, "m", standalone: true)]), [refused])
        XCTAssertEqual(problems([CLIKit.Modifier("--m", "m", needsDaemon: true)]), [refused])
        XCTAssertEqual(problems([m], exitCodes: [256: "x"]), ["exit code 256 is outside 0...255"])
    }

    /// `[]` declares that there is no command, or no flag. The rest of the
    /// table is still checked.
    func testAGrammarMayDeclareNoCommandAndNoFlag() {
        XCTAssertEqual(CLIKit.Grammar.problems(tool: "t", domains: [], exitCodes: [:]), [])
        XCTAssertEqual(CLIKit.Grammar.problems(tool: "t", modifiers: [], exitCodes: [:]), [])
        let broken = ["tool name '' must be one word", "exit code 256 is outside 0...255"]
        XCTAssertEqual(CLIKit.Grammar.problems(tool: "", domains: [], exitCodes: [256: "x"]), broken)
        XCTAssertEqual(CLIKit.Grammar.problems(tool: "", modifiers: [], exitCodes: [256: "x"]), broken)
    }

    func testAritiesNameTheirValues() {
        XCTAssertEqual(CLIKit.Arity.flag.usage, "")
        XCTAssertEqual(CLIKit.Arity.takes("NAME").usage, "NAME")
        XCTAssertEqual(CLIKit.Arity.takes("X", "Y").usage, "X Y")
        XCTAssertEqual(CLIKit.Arity.takes("PATTERN", optional: "APP").usage, "PATTERN [APP]")
        XCTAssertEqual(CLIKit.Arity.takes("PATTERN", optional: "APP").required, ["PATTERN"])
    }
}
