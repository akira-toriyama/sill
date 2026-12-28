// The grammar table an app declares once: domains → verbs (with handlers) and
// modifiers, or, without domains, one handler and its modifiers. `resolve`,
// `dispatch` and `help` all read this one value.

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
        /// In a grammar without domains it names what `run` does. In every other
        /// grammar, `dispatch` returns nil for a bare argv and the app runs that
        /// mode.
        public let bare: String
        /// In help order. Empty in a grammar without domains, and in one with no
        /// command.
        public let domains: [Domain]
        /// Every flag of a grammar without domains, in help order. Empty in every
        /// other grammar: there, modifiers belong to each `Domain`.
        public let modifiers: [Modifier]
        /// The one action of a grammar without domains. Nil in every other.
        public let run: Handler?
        /// The app's own exit codes, and notes on the floor's. A code help
        /// already lists (0, 2, and 3 when a verb needs the daemon) keeps the
        /// floor's wording and gains this text as a second line; any other
        /// code is listed with this text.
        public let exitCodes: [Int32: String]
        /// Prose help prints after EXIT CODES (CONFIG, DOCS, environment …).
        public let footer: String

        /// A grammar with domains: `<tool> <domain> --<verb> …`. `domains: []` is
        /// a grammar with no command, for an app that so far only runs: it answers
        /// `--help` and `--version`, and refuses every other argument.
        ///
        /// Crashes with every problem listed when the table is inconsistent
        /// (a modifier no verb lists, a name declared twice, a malformed flag
        /// …): a broken grammar is a programming error that any test calling
        /// `resolve` or `dispatch` catches.
        public init(tool: String, version: String, summary: String, bare: String,
                    domains: [Domain], exitCodes: [Int32: String] = [:], footer: String = "") {
            self.init(tool: tool, version: version, summary: summary, bare: bare,
                      domains: domains, modifiers: [], run: nil, exitCodes: exitCodes, footer: footer,
                      problems: Grammar.problems(tool: tool, domains: domains, exitCodes: exitCodes))
        }

        /// A grammar without domains, for a tool with one action:
        /// `<tool> [--<modifier> …]`. `run` gets every flag given, and an
        /// `Invocation` whose `domain` and `verb` are empty. It runs for a bare
        /// argv too, so `dispatch` never returns nil. `modifiers: []` is an action
        /// that takes no flag.
        ///
        /// Crashes on an inconsistent table, as the other `init` does.
        public init(tool: String, version: String, summary: String, bare: String,
                    modifiers: [Modifier], exitCodes: [Int32: String] = [:], footer: String = "",
                    run: @escaping Handler) {
            self.init(tool: tool, version: version, summary: summary, bare: bare,
                      domains: [], modifiers: modifiers, run: run, exitCodes: exitCodes, footer: footer,
                      problems: Grammar.problems(tool: tool, modifiers: modifiers, exitCodes: exitCodes))
        }

        private init(tool: String, version: String, summary: String, bare: String,
                     domains: [Domain], modifiers: [Modifier], run: Handler?,
                     exitCodes: [Int32: String], footer: String, problems: [String]) {
            precondition(problems.isEmpty,
                         "CLIKit.Grammar(\(tool)) is inconsistent: " + problems.joined(separator: "; "))
            self.tool = tool
            self.version = version
            self.summary = summary
            self.bare = bare
            self.domains = domains
            self.modifiers = modifiers
            self.run = run
            self.exitCodes = exitCodes
            self.footer = footer
        }

        func domain(named name: String) -> Domain? {
            domains.first { $0.name == name }
        }

        /// The flags of a grammar without domains, as a domain whose name is
        /// empty, so that the rules of flags are written once. Nil in every other
        /// grammar, where no name may be empty.
        var unnamedDomain: Domain? {
            run == nil ? nil : Domain("", summary, verbs: [], modifiers: modifiers)
        }

        /// Whether any command of the tool needs a running daemon, which is
        /// when help lists exit 3.
        var needsDaemon: Bool {
            domains.contains { d in
                d.verbs.contains(where: \.needsDaemon) || d.modifiers.contains(where: \.needsDaemon)
            }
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

        /// `Grammar.unnamedDomain`.
        var isUnnamed: Bool { name.isEmpty }

        /// Every flag that may be typed here — the candidates of an
        /// unknown-flag hint.
        var flags: [String] {
            verbs.map(\.flag) + modifiers.map(\.flag) + ["--help"] + (isUnnamed ? ["--version"] : [])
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
        /// The verb exits 3 when no daemon runs. Help lists exit 3 because of
        /// this declaration. The handler makes the check (DaemonKit's
        /// `requireRunning`, `send` or `showStatus`), because only it knows
        /// when: after it has judged its values, and not at all for a modifier
        /// that needs no daemon (chord `daemon --reload --dry-run`).
        public let needsDaemon: Bool
        public let run: Handler

        public init(_ flag: String, _ summary: String,
                    modifiers: [String] = [], requires: [String] = [],
                    needsDaemon: Bool = false, run: @escaping Handler) {
            self.init(flag, .flag, summary, modifiers: modifiers, requires: requires,
                      needsDaemon: needsDaemon, run: run)
        }

        public init(_ flag: String, _ arity: Arity, _ summary: String,
                    modifiers: [String] = [], requires: [String] = [],
                    needsDaemon: Bool = false, run: @escaping Handler) {
            self.flag = flag
            self.arity = arity
            self.summary = summary
            self.modifiers = modifiers
            self.requires = requires
            self.needsDaemon = needsDaemon
            self.run = run
        }

        func accepts(_ modifier: String) -> Bool {
            modifiers.contains(modifier) || requires.contains(modifier)
        }
    }

    /// A flag that changes how a verb runs. It applies only to the verbs that
    /// list it — or, in a grammar without domains, to the tool's one action.
    struct Modifier: Sendable {
        public let flag: String
        public let arity: Arity
        public let summary: String
        /// Non-nil makes the modifier standalone: given alone, in place of a
        /// verb, it runs this handler (rule 3).
        public let standalone: Handler?
        /// `Verb.needsDaemon` for a standalone modifier given alone. Beside a
        /// verb, the verb's own declaration counts.
        public let needsDaemon: Bool

        public init(_ flag: String, _ summary: String,
                    needsDaemon: Bool = false, standalone: Handler? = nil) {
            self.init(flag, .flag, summary, needsDaemon: needsDaemon, standalone: standalone)
        }

        public init(_ flag: String, _ arity: Arity, _ summary: String,
                    needsDaemon: Bool = false, standalone: Handler? = nil) {
            self.flag = flag
            self.arity = arity
            self.summary = summary
            self.needsDaemon = needsDaemon
            self.standalone = standalone
        }
    }
}

// MARK: - Consistency check (what `Grammar.init` refuses)

extension CLIKit.Grammar {

    /// Every way the table contradicts itself or the rules, as sentences.
    /// Empty means `init` accepts it.
    ///
    /// An empty list of domains, or of modifiers below, is not a problem: it
    /// contradicts nothing, and neither parameter of `init` has a default, so a
    /// table that forgot its commands does not compile and `[]` says there are
    /// none. A domain with no verb is one: rule 1 makes it impossible to use.
    static func problems(tool: String, domains: [CLIKit.Domain], exitCodes: [Int32: String]) -> [String] {
        var out: [String] = []
        if !isWord(tool) { out.append("tool name '\(tool)' must be one word") }

        var seenDomains = Set<String>()
        for d in domains {
            if !isWord(d.name) || CLIKit.isFlagShaped(d.name) {
                out.append("domain name '\(d.name)' must be one word that does not start with '-'")
            }
            if !seenDomains.insert(d.name).inserted { out.append("domain '\(d.name)' declared twice") }
            if d.verbs.isEmpty { out.append("domain '\(d.name)' has no verb") }

            out += flagProblems(d.verbs.map { ($0.flag, $0.arity) } + d.modifiers.map { ($0.flag, $0.arity) },
                                in: " in '\(d.name)'", reserved: ["--help": "domain help"])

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
            for m in d.modifiers where m.needsDaemon && m.standalone == nil {
                out.append("modifier '\(m.flag)' in '\(d.name)' needs the daemon but is not standalone "
                    + "— declare it on the verbs")
            }
        }

        return out + exitCodeProblems(exitCodes)
    }

    /// The same check for a grammar without domains.
    static func problems(tool: String, modifiers: [CLIKit.Modifier], exitCodes: [Int32: String]) -> [String] {
        var out: [String] = []
        if !isWord(tool) { out.append("tool name '\(tool)' must be one word") }
        out += flagProblems(modifiers.map { ($0.flag, $0.arity) }, in: "",
                            reserved: ["--help": "help", "--version": "the version"])
        for m in modifiers where m.standalone != nil || m.needsDaemon {
            out.append("modifier '\(m.flag)' is standalone or needs the daemon, which only a grammar with domains allows")
        }
        return out + exitCodeProblems(exitCodes)
    }

    /// `place` names the domain in each sentence; it is empty without domains.
    private static func flagProblems(_ declared: [(flag: String, arity: CLIKit.Arity)], in place: String,
                                     reserved: [String: String]) -> [String] {
        var out: [String] = []
        var seen = Set<String>()
        for (flag, arity) in declared {
            if !isLongFlag(flag) { out.append("'\(flag)'\(place) must be a long flag: '--' then a word") }
            if let use = reserved[flag] { out.append("'\(flag)'\(place) is reserved for \(use)") }
            if !seen.insert(flag).inserted { out.append("'\(flag)' declared twice\(place)") }
            for label in arity.required + (arity.optional.map { [$0] } ?? []) where !isWord(label) {
                out.append("value label '\(label)' of '\(flag)'\(place) must be one word")
            }
        }
        return out
    }

    private static func exitCodeProblems(_ exitCodes: [Int32: String]) -> [String] {
        exitCodes.keys.sorted().filter { !(0...255).contains($0) }.map { "exit code \($0) is outside 0...255" }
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
