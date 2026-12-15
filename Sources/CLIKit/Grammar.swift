// The grammar table an app declares once: domains → verbs (with handlers) and
// modifiers. `resolve`, `dispatch` and `help` all read this one value.

import Foundation

public extension CLIKit {

    /// What a verb (or a standalone modifier) does once argv has resolved to
    /// it. It returns the outcome instead of exiting, so a test can run it.
    typealias Handler = @MainActor @Sendable (Invocation) -> Outcome

    /// The whole command line of one tool.
    struct Grammar: Sendable {
        /// The binary name: the `<tool>` of every usage line and the prefix of
        /// every error line.
        public let tool: String
        /// Printed by `--version` / `-V` as `<tool> <version>`.
        public let version: String
        /// The first line of help, after `<tool> — `.
        public let summary: String
        /// What bare `<tool>` does, for help's USAGE block (`run the daemon`).
        /// `dispatch` returns nil for a bare argv; the app runs that mode.
        public let bare: String
        /// In help order.
        public let domains: [Domain]
        /// The app's own exit codes, and notes on the floor's. A floor code
        /// (0, 2, 3) given here keeps the floor's wording and gains this text
        /// as a second line; any other code is listed with this text.
        public let exitCodes: [Int32: String]
        /// Prose help prints after EXIT CODES (CONFIG, DOCS, environment …).
        public let footer: String

        /// Crashes with every problem listed when the table is inconsistent
        /// (a modifier no verb lists, a name declared twice, a malformed flag
        /// …): a broken grammar is a programming error that any test calling
        /// `resolve` or `dispatch` catches.
        public init(tool: String, version: String, summary: String, bare: String,
                    domains: [Domain], exitCodes: [Int32: String] = [:], footer: String = "") {
            let problems = Grammar.problems(tool: tool, domains: domains, exitCodes: exitCodes)
            precondition(problems.isEmpty,
                         "CLIKit.Grammar(\(tool)) is inconsistent: " + problems.joined(separator: "; "))
            self.tool = tool
            self.version = version
            self.summary = summary
            self.bare = bare
            self.domains = domains
            self.exitCodes = exitCodes
            self.footer = footer
        }

        func domain(named name: String) -> Domain? {
            domains.first { $0.name == name }
        }
    }

    /// A noun that groups verbs: `config`, `daemon`, `overlay` …
    struct Domain: Sendable {
        public let name: String
        public let summary: String
        /// In help order.
        public let verbs: [Verb]
        /// Every modifier of the domain, in help order. Each one must be
        /// listed by at least one verb.
        public let modifiers: [Modifier]

        public init(_ name: String, _ summary: String, verbs: [Verb], modifiers: [Modifier] = []) {
            self.name = name
            self.summary = summary
            self.verbs = verbs
            self.modifiers = modifiers
        }

        func verb(_ flag: String) -> Verb? { verbs.first { $0.flag == flag } }
        func modifier(_ flag: String) -> Modifier? { modifiers.first { $0.flag == flag } }

        /// The arity of any flag this domain knows, verb or modifier.
        func arity(of flag: String) -> Arity? {
            verb(flag)?.arity ?? modifier(flag)?.arity
        }

        /// Every flag this domain knows plus `--help` — the candidates of an
        /// unknown-flag hint.
        var flags: [String] {
            verbs.map(\.flag) + modifiers.map(\.flag) + ["--help"]
        }
    }

    /// The action of a command. A domain takes exactly one.
    struct Verb: Sendable {
        public let flag: String
        public let arity: Arity
        public let summary: String
        /// Modifiers this verb accepts and does not need.
        public let modifiers: [String]
        /// Modifiers this verb needs. Help prints them on the verb's own line.
        public let requires: [String]
        public let run: Handler

        public init(_ flag: String, _ summary: String,
                    modifiers: [String] = [], requires: [String] = [],
                    run: @escaping Handler) {
            self.init(flag, .flag, summary, modifiers: modifiers, requires: requires, run: run)
        }

        public init(_ flag: String, _ arity: Arity, _ summary: String,
                    modifiers: [String] = [], requires: [String] = [],
                    run: @escaping Handler) {
            self.flag = flag
            self.arity = arity
            self.summary = summary
            self.modifiers = modifiers
            self.requires = requires
            self.run = run
        }

        func accepts(_ modifier: String) -> Bool {
            modifiers.contains(modifier) || requires.contains(modifier)
        }
    }

    /// A flag that changes how a verb runs. It applies only to the verbs that
    /// list it.
    struct Modifier: Sendable {
        public let flag: String
        public let arity: Arity
        public let summary: String
        /// Non-nil makes the modifier standalone: given alone, in place of a
        /// verb, it runs this handler (rule 3).
        public let standalone: Handler?

        public init(_ flag: String, _ summary: String, standalone: Handler? = nil) {
            self.init(flag, .flag, summary, standalone: standalone)
        }

        public init(_ flag: String, _ arity: Arity, _ summary: String, standalone: Handler? = nil) {
            self.flag = flag
            self.arity = arity
            self.summary = summary
            self.standalone = standalone
        }
    }
}

// MARK: - Consistency check (what `Grammar.init` refuses)

extension CLIKit.Grammar {

    /// Every way the table contradicts itself or the rules, as sentences.
    /// Empty means `init` accepts it.
    static func problems(tool: String, domains: [CLIKit.Domain], exitCodes: [Int32: String]) -> [String] {
        var out: [String] = []
        if !isWord(tool) { out.append("tool name '\(tool)' must be one word") }
        if domains.isEmpty { out.append("no domains") }

        var seenDomains = Set<String>()
        for d in domains {
            if !isWord(d.name) || CLIKit.isFlagShaped(d.name) {
                out.append("domain name '\(d.name)' must be one word that does not start with '-'")
            }
            if !seenDomains.insert(d.name).inserted { out.append("domain '\(d.name)' declared twice") }
            if d.verbs.isEmpty { out.append("domain '\(d.name)' has no verb") }

            var seenFlags = Set<String>()
            let declared = d.verbs.map { ($0.flag, $0.arity) } + d.modifiers.map { ($0.flag, $0.arity) }
            for (flag, arity) in declared {
                if !isLongFlag(flag) {
                    out.append("'\(flag)' in '\(d.name)' must be a long flag: '--' then a word")
                }
                if flag == "--help" { out.append("'--help' in '\(d.name)' is reserved for domain help") }
                if !seenFlags.insert(flag).inserted { out.append("'\(flag)' declared twice in '\(d.name)'") }
                for label in arity.required + (arity.optional.map { [$0] } ?? []) where !isWord(label) {
                    out.append("value label '\(label)' of '\(flag)' in '\(d.name)' must be one word")
                }
            }

            let modifierFlags = Set(d.modifiers.map(\.flag))
            var listed = Set<String>()
            for v in d.verbs {
                for m in v.modifiers + v.requires {
                    listed.insert(m)
                    if !modifierFlags.contains(m) {
                        out.append("verb '\(v.flag)' in '\(d.name)' lists '\(m)', which is not a modifier of '\(d.name)'")
                    }
                }
                for m in Set(v.modifiers).intersection(v.requires).sorted() {
                    out.append("verb '\(v.flag)' in '\(d.name)' lists '\(m)' as both optional and required")
                }
                if Set(v.modifiers).count != v.modifiers.count || Set(v.requires).count != v.requires.count {
                    out.append("verb '\(v.flag)' in '\(d.name)' lists a modifier twice")
                }
            }
            for m in d.modifiers where !listed.contains(m.flag) {
                out.append(m.standalone == nil
                    ? "modifier '\(m.flag)' in '\(d.name)' is listed by no verb"
                    : "standalone modifier '\(m.flag)' in '\(d.name)' is listed by no verb — declare it as a verb")
            }
        }

        for code in exitCodes.keys.sorted() where !(0...255).contains(code) {
            out.append("exit code \(code) is outside 0...255")
        }
        return out
    }

    /// Non-empty, no whitespace.
    private static func isWord(_ s: String) -> Bool {
        !s.isEmpty && !s.contains { $0.isWhitespace }
    }

    /// `--` followed by a word that does not itself start with `-` and holds no `=`.
    private static func isLongFlag(_ s: String) -> Bool {
        guard s.hasPrefix("--") else { return false }
        let rest = s.dropFirst(2)
        return !rest.isEmpty && !rest.hasPrefix("-") && !rest.contains("=") && isWord(String(rest))
    }
}
