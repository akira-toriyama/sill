// CLIKit — the family's one command-line grammar.
//
// The daemon CLIs (chord · perch · wand · facet · halo) share one shape:
//
//     <tool>                                    run the daemon (bare)
//     <tool> <domain> --<verb> [VALUE …] [--<modifier> [VALUE …] …]
//     <tool> [<domain>] --help | -h             help, for the tool or one domain
//     <tool> --version | -V                     the version
//
// A tool with one action (glance) has no domain. Bare `<tool>` is that action,
// and every flag modifies it:
//
//     <tool> [--<modifier> [VALUE …] …]         run the action
//
// An app that so far only runs has no command: bare `<tool>`, `--help` and
// `--version` are its whole command line.
//
// An app declares that shape once, as data — a `Grammar` of `Domain`s, each
// holding `Verb`s (with their handlers) and `Modifier`s, or, without domains,
// the `Modifier`s and one handler — and CLIKit derives everything else from the
// one table:
//
//   • `resolve` (pure) turns argv into a `Resolution` or a `UsageError`;
//   • `dispatch` runs the chosen verb's handler and returns its `Outcome`;
//   • `help` renders the usage text, including the EXIT CODES table;
//   • `finish` writes an `Outcome` and exits — the app's ONE exit site.
//
// Before this module held the grammar, each app wrote the same rules by hand
// (chord's verb table, perch's and wand's `requireOneVerb`, facet's
// `requireExactlyOneAction`), wrote every verb three times (the arity table,
// the help text, the error text), and the copies disagreed: `<tool> <domain>
// --help` was a usage error, a repeated flag read as "incompatible verbs", some
// modifiers were dropped without a word, and only two apps hinted at the domain
// of a flag typed without one (sill t-eyts, 2026-12-15).
//
// THE RULES (each pinned by a test in Tests/CLIKitTests/ResolveTests.swift):
//
//   1. A domain takes exactly ONE verb. Zero is `missingVerb`, two or more is
//      `incompatibleVerbs`.
//   2. A modifier applies only to the verbs that list it; anywhere else it is
//      `notApplicable` — never silently dropped. A verb may also `require` a
//      modifier (`missingModifier`).
//   3. A `standalone` modifier may also be given ALONE, in place of a verb, and
//      then runs its own handler (perch `overlay --theme NAME`).
//   4. A flag given twice is `duplicateFlag` — never "last one wins".
//   5. `--help` / `-h` after a domain is that domain's help. At the top level,
//      `--help` / `-h` and `--version` / `-V` must stand alone.
//   6. A flag before any domain is `flagBeforeDomain` when a domain knows it;
//      its message names those domains. An unknown domain is `unknownDomain`,
//      with the nearest domain name as a hint; an unknown flag is `unknownFlag`,
//      with the nearest flag of that domain as a hint — or, before any domain,
//      the nearest flag of the whole tool, spelled as the command it belongs to.
//   7. ARITY-DRIVEN VALUES (the D0 rule): a flag consumes the values its
//      `Arity` declares, VERBATIM — a negative number (`--at -100 50`), a
//      `-`-leading word, the empty string, even `--`. A `-`-leading token is
//      judged "flag or value" only in flag position. The one optional trailing
//      value (`.takes("PATTERN", optional: "APP")`) is taken only when the next
//      token is not flag-shaped.
//   8. Every usage error exits 2 with one `<tool>: …` line on stderr that ends
//      by pointing at the help that answers it.
//   9. In a grammar WITHOUT DOMAINS, rules 4, 7 and 8 hold unchanged, and an
//      unknown flag is `unknownFlag` with the nearest flag as a hint. `--help` /
//      `-h` and `--version` / `-V` answer wherever a flag belongs, as `--help`
//      does after a domain. No argument at all runs the handler, with no flags.
//      The action may take no flag at all (`modifiers: []`).
//  10. A grammar with NO COMMAND (`domains: []`) has only the top level: no
//      argument is the bare mode, rules 5 and 8 hold unchanged, any other flag is
//      `unknownFlag`, and a word is `unexpectedArgument`, not `unknownDomain`,
//      because there is no domain it could name.
//
// The resolution order, so a test can predict which error wins: the top-level
// token first (rules 5–6), then the domain's tokens left to right (unknown flag,
// duplicate, missing value, help — whichever comes first), then the verb count
// (1, 3), then applicability in argv order (2), then required modifiers in the
// order the verb lists them.
//
// WHAT STAYS IN THE APP (the mechanism / policy line): the vocabulary (every
// domain, verb and modifier name, and the summaries help prints), what a value
// MEANS (parse an integer, canonicalise a view name, clamp or refuse a range),
// any rule that depends on a value (facet: `--edge` only with `--view rail`),
// the wire strings a verb posts to the daemon, and every handler's own output.
// CLIKit never exits except in `finish`, and never prints except there.
//
// EXIT CODES: 0 success, 2 usage, 3 daemon precondition — the family floor.
// Help always lists 0 and 2, and lists 3 when a verb declares `needsDaemon`:
// a tool whose commands never need the daemon (halo) never exits 3. An app adds
// its own codes (1, 4, …) or a note to a floor code through `Grammar.exitCodes`.
//
// Foundation only, Sendable, zero AppKit, zero Palette — a pure atom shipped
// under the one sill tag. The handlers are `@MainActor` because the apps' are
// (they reach AppKit); `resolve` and `help` are not.
//
// Moving an app onto this API, and what each removed name became:
// docs/clikit.md.

import Foundation

public enum CLIKit {}

// MARK: - Arity — what a flag consumes, named the way help prints it

public extension CLIKit {

    /// The values a verb or modifier consumes after its flag. Each value has a
    /// LABEL, which help prints (`--at X Y`, `--test PATTERN [APP]`), so a
    /// flag's arity and its help text are one declaration and cannot disagree.
    struct Arity: Sendable, Hashable {
        /// One label per required value. Required values are taken verbatim
        /// (rule 7): signed, `-`-leading, empty, or `--`.
        public let required: [String]
        /// The label of one trailing optional value, taken only when the next
        /// token is not flag-shaped. Only after at least one required value.
        public let optional: String?

        private init(required: [String], optional: String?) {
            self.required = required
            self.optional = optional
        }

        /// No value — a boolean / action flag (`--reload`, `--json`).
        public static let flag = Arity(required: [], optional: nil)

        /// One or more required values, optionally followed by one optional
        /// value: `.takes("NAME")`, `.takes("X", "Y")`,
        /// `.takes("PATTERN", optional: "APP")`.
        public static func takes(_ first: String, _ rest: String..., optional: String? = nil) -> Arity {
            Arity(required: [first] + rest, optional: optional)
        }

        /// The value part of a usage line: `X Y`, `PATTERN [APP]`, or "".
        var usage: String {
            (required + (optional.map { ["[\($0)]"] } ?? [])).joined(separator: " ")
        }
    }

    /// The exit-code floor the family shares: every app gives these codes
    /// these meanings, and adds its own on top (`Grammar.exitCodes`).
    enum ExitCode {
        public static let ok: Int32 = 0
        /// A usage error — `resolve` failed. The reason is on stderr.
        public static let usage: Int32 = 2
        /// The command needs a running daemon and none is running. The verb
        /// declares it (`Verb.needsDaemon`), and help then lists it.
        public static let daemonNotRunning: Int32 = 3
    }
}

// MARK: - Token shape (shared by resolve and the grammar check)

extension CLIKit {
    /// A token is flag-shaped iff it begins with `-` and is not the lone `-`
    /// (a value sentinel, e.g. stdin). `--` is flag-shaped too.
    static func isFlagShaped(_ token: String) -> Bool {
        token.hasPrefix("-") && token != "-"
    }
}
