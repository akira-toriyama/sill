// argv → Resolution | UsageError. Pure: no exit, no print, no handler run.

import Foundation

public extension CLIKit {

    /// A command that resolved: the domain, its one verb, and every flag given
    /// with the values each consumed. A handler reads its values from here.
    struct Invocation: Sendable, Equatable {
        /// Empty in a grammar without domains, as `verb` is.
        public let domain: String
        /// The verb's flag — or a standalone modifier's, when it ran alone.
        public let verb: String
        /// Every flag given, the verb included → its values, verbatim. A flag
        /// with `Arity.flag` maps to `[]`.
        public let flags: [String: [String]]

        public init(domain: String, verb: String, flags: [String: [String]]) {
            self.domain = domain
            self.verb = verb
            self.flags = flags
        }

        public func has(_ flag: String) -> Bool { flags[flag] != nil }
        /// The first value of `flag`; nil when the flag was not given or takes
        /// no value. `--theme ''` gives `""`, not nil.
        public func value(_ flag: String) -> String? { flags[flag]?.first }
        /// Every value of `flag` (the verb's own included), `[]` if not given.
        public func values(_ flag: String) -> [String] { flags[flag] ?? [] }
    }

    /// What argv asks for.
    enum Resolution: Sendable, Equatable {
        /// No argument at all: the app's bare mode (the daemon). A grammar
        /// without domains gives `run` instead.
        case bare
        /// `--help` / `-h`: the whole help (nil) or one domain's.
        case help(domain: String?)
        /// `--version` / `-V`.
        case version
        /// A verb (or a standalone modifier) to run, or the one action of a
        /// grammar without domains.
        case run(Invocation)
    }

    /// Why argv is not a command. Every case is exit 2. `domain` is empty, not
    /// nil, in every error of a grammar without domains.
    enum UsageError: Error, Sendable, Equatable {
        /// A token that is not flag-shaped where a flag belongs. `domain` is nil
        /// for anything after a top-level `--help` / `--version`, and for a word
        /// given to a grammar with no command.
        case unexpectedArgument(String, domain: String?)
        /// A flag typed before any domain that at least one domain knows
        /// (`chord --reload`).
        case flagBeforeDomain(String)
        case unknownDomain(String, suggestion: String?)
        /// A flag `domain` does not know, or, typed before any domain
        /// (`domain` is nil), one that no domain knows.
        case unknownFlag(String, domain: String?, suggestion: String?)
        /// `flag` needs `expected` values; argv ended after `got`.
        case missingValue(flag: String, domain: String, expected: Int, got: Int)
        case duplicateFlag(String, domain: String)
        /// No verb, or only modifiers that need one.
        case missingVerb(domain: String)
        /// More than one verb (or standalone modifier given alone), in argv order.
        case incompatibleVerbs([String], domain: String)
        case notApplicable(modifier: String, verb: String, domain: String)
        case missingModifier(String, verb: String, domain: String)
    }

    /// Resolve `argv` (without the binary name) against `grammar`. Pure, so a
    /// test can pin an app's whole command line without running a handler.
    static func resolve(_ argv: [String], _ grammar: Grammar) -> Result<Resolution, UsageError> {
        if let unnamed = grammar.unnamedDomain { return resolve(argv, in: unnamed) }
        guard let head = argv.first else { return .success(.bare) }
        let rest = argv.dropFirst()

        switch head {
        case "--help", "-h", "--version", "-V":
            if let extra = rest.first { return .failure(.unexpectedArgument(extra, domain: nil)) }
            return .success(head == "--help" || head == "-h" ? .help(domain: nil) : .version)
        default:
            break
        }
        if isFlagShaped(head) {
            if grammar.domains.contains(where: { $0.arity(of: head) != nil }) {
                return .failure(.flagBeforeDomain(head))
            }
            let known = topLevelFlags + grammar.domains.flatMap(\.flags)
            return .failure(.unknownFlag(head, domain: nil, suggestion: nearestFlag(head, in: known)))
        }
        if grammar.domains.isEmpty { return .failure(.unexpectedArgument(head, domain: nil)) }
        guard let domain = grammar.domain(named: head) else {
            return .failure(.unknownDomain(head, suggestion: nearestWord(head, in: grammar.domains.map(\.name))))
        }
        return resolve(Array(rest), in: domain)
    }

    /// The long flags the top level itself knows: the first candidates of its
    /// unknown-flag hint.
    private static let topLevelFlags = ["--help", "--version"]

    /// The domain half: tokens left to right, then the verb rules. For a grammar
    /// without domains it is the whole of it, and there are no verb rules.
    private static func resolve(_ argv: [String], in d: Domain) -> Result<Resolution, UsageError> {
        var flags: [String: [String]] = [:]
        var order: [String] = []
        var i = 0
        while i < argv.count {
            let token = argv[i]
            guard isFlagShaped(token) else { return .failure(.unexpectedArgument(token, domain: d.name)) }
            if token == "--help" || token == "-h" { return .success(.help(domain: d.isUnnamed ? nil : d.name)) }
            if d.isUnnamed, token == "--version" || token == "-V" { return .success(.version) }
            guard let arity = d.arity(of: token) else {
                return .failure(.unknownFlag(token, domain: d.name, suggestion: nearestFlag(token, in: d.flags)))
            }
            if flags[token] != nil { return .failure(.duplicateFlag(token, domain: d.name)) }

            var j = i + 1
            var values: [String] = []
            for _ in arity.required {
                guard j < argv.count else {
                    return .failure(.missingValue(flag: token, domain: d.name,
                                                  expected: arity.required.count, got: values.count))
                }
                values.append(argv[j]); j += 1
            }
            if arity.optional != nil, j < argv.count, !isFlagShaped(argv[j]) {
                values.append(argv[j]); j += 1
            }
            flags[token] = values
            order.append(token)
            i = j
        }

        if d.isUnnamed { return .success(.run(Invocation(domain: "", verb: "", flags: flags))) }

        let verbs = order.filter { d.verb($0) != nil }
        guard verbs.count <= 1 else { return .failure(.incompatibleVerbs(verbs, domain: d.name)) }

        guard let flag = verbs.first, let verb = d.verb(flag) else {
            // No verb: legal only as ONE standalone modifier given alone.
            let alone = order.filter { d.modifier($0)?.standalone != nil }
            guard !order.isEmpty, alone.count == order.count else { return .failure(.missingVerb(domain: d.name)) }
            guard alone.count == 1 else { return .failure(.incompatibleVerbs(alone, domain: d.name)) }
            return .success(.run(Invocation(domain: d.name, verb: alone[0], flags: flags)))
        }

        for name in order where name != flag && !verb.accepts(name) {
            return .failure(.notApplicable(modifier: name, verb: flag, domain: d.name))
        }
        for name in verb.requires where flags[name] == nil {
            return .failure(.missingModifier(name, verb: flag, domain: d.name))
        }
        return .success(.run(Invocation(domain: d.name, verb: flag, flags: flags)))
    }
}

// MARK: - Messages (the stderr line `dispatch` writes after `<tool>: `)

extension CLIKit.UsageError {

    func message(in g: CLIKit.Grammar) -> String {
        let tool = g.tool
        let seeTool = "See `\(tool) --help`."
        func see(_ domain: String) -> String { domain.isEmpty ? seeTool : "See `\(tool) \(domain) --help`." }
        func hint(_ s: String?) -> String { s.map { " (did you mean '\($0)'?)" } ?? "" }
        /// Empty, or ending in a space: a grammar with no command has none to list.
        let domainList = g.domains.isEmpty ? "" : "Domains: " + g.domains.map(\.name).joined(separator: " ") + ". "
        /// The commands `flag` could be typed as: with each domain that knows
        /// it, or with the tool alone when no domain does (`--version`).
        func commands(_ flag: String) -> String {
            let homes = g.domains.filter { $0.arity(of: flag) != nil }.map { "`\(tool) \($0.name) \(flag)`" }
            return homes.isEmpty ? "`\(tool) \(flag)`" : homes.joined(separator: " or ")
        }

        switch self {
        case let .unexpectedArgument(token, domain?):
            return "unexpected argument '\(token)': no flag before it takes a value. \(see(domain))"
        case let .unexpectedArgument(token, nil):
            return "unexpected argument '\(token)'. \(seeTool)"

        case let .flagBeforeDomain(flag):
            return "'\(flag)' needs a domain before it: \(commands(flag)). \(seeTool)"

        case let .unknownDomain(word, suggestion):
            return "unknown domain '\(word)'\(hint(suggestion)). \(domainList)\(seeTool)"

        case let .unknownFlag(flag, nil, suggestion):
            let hint = suggestion.map { " (did you mean \(commands($0))?)" } ?? ""
            return "unknown flag '\(flag)'\(hint). \(domainList)\(seeTool)"
        case let .unknownFlag(flag, domain?, suggestion):
            let place = domain.isEmpty ? "" : " for `\(tool) \(domain)`"
            return "unknown flag '\(flag)'\(place)\(hint(suggestion)). \(see(domain))"

        case let .missingValue(flag, domain, expected, got):
            let home = g.unnamedDomain ?? g.domain(named: domain)
            let labels = home?.arity(of: flag)?.required.joined(separator: " ") ?? ""
            return "'\(flag)' needs \(expected) value\(expected == 1 ? "" : "s") (\(labels)), got \(got). \(see(domain))"

        case let .duplicateFlag(flag, domain):
            return "'\(flag)' is given twice. \(see(domain))"

        case let .missingVerb(domain):
            let verbs = g.domain(named: domain)?.verbs.map(\.flag).joined(separator: " ") ?? ""
            return "`\(tool) \(domain)` needs a verb: \(verbs). \(see(domain))"

        case let .incompatibleVerbs(verbs, domain):
            return "`\(tool) \(domain)` takes one verb, got \(verbs.joined(separator: " ")). \(see(domain))"

        case let .notApplicable(modifier, verb, domain):
            return "'\(modifier)' has no effect with \(verb). \(see(domain))"

        case let .missingModifier(modifier, verb, domain):
            let labels = g.domain(named: domain)?.arity(of: modifier)?.usage ?? ""
            let usage = labels.isEmpty ? modifier : "\(modifier) \(labels)"
            return "`\(tool) \(domain) \(verb)` needs \(usage). \(see(domain))"
        }
    }
}

// MARK: - Nearest-name hints

extension CLIKit {

    /// The known LONG flag closest to `token` within a small edit budget, so
    /// `--follo` hints `--follow` but a wild typo hints nothing. Long flags
    /// only, on both sides: every `-a`…`-z` is one edit from every other, so a
    /// short token like `-1` must not read as a typo of a short flag.
    static func nearestFlag(_ token: String, in known: [String]) -> String? {
        guard token.hasPrefix("--") else { return nil }
        return nearest(token, in: known.filter { $0.hasPrefix("--") }, budget: max(2, token.count / 3))
    }

    /// The domain name closest to `word`, allowing one edit per three
    /// characters (rounded up): `confg` → `config`, `qurey` → `query`, but a
    /// two-letter word gets one edit, so `go` does not hint `ax`.
    static func nearestWord(_ word: String, in known: [String]) -> String? {
        nearest(word, in: known, budget: (word.count + 2) / 3)
    }

    /// First candidate (in the given order) at the smallest distance ≤ budget.
    private static func nearest(_ token: String, in known: [String], budget: Int) -> String? {
        var best: (name: String, distance: Int)?
        for candidate in known {
            let d = levenshtein(token, candidate)
            if d <= budget, best.map({ d < $0.distance }) ?? true { best = (candidate, d) }
        }
        return best?.name
    }

    static func levenshtein(_ a: String, _ b: String) -> Int {
        let x = Array(a), y = Array(b)
        if x.isEmpty { return y.count }
        if y.isEmpty { return x.count }
        var prev = Array(0...y.count)
        var cur = [Int](repeating: 0, count: y.count + 1)
        for i in 1...x.count {
            cur[0] = i
            for j in 1...y.count {
                let cost = x[i - 1] == y[j - 1] ? 0 : 1
                cur[j] = min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + cost)
            }
            swap(&prev, &cur)
        }
        return prev[y.count]
    }
}
