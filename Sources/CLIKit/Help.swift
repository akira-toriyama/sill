// Help, rendered from the grammar table: the app writes each verb once.

import Foundation

public extension CLIKit {

    /// The help text for the whole tool (`domain` nil) or one domain, without a
    /// trailing newline. The layout:
    ///
    ///     <tool> — <summary>
    ///
    ///     USAGE                          (whole tool only)
    ///       <tool>                       <bare>
    ///       …
    ///
    ///     <domain> — <summary>
    ///       <tool> <domain> --<verb> VALUE --<required> VALUE   <summary>
    ///         --<modifier> VALUE                                <summary>
    ///       <tool> <domain> --<standalone> VALUE                <summary>
    ///
    ///     EXIT CODES
    ///       0   success
    ///       …
    ///
    ///     <footer>                       (whole tool only)
    ///
    /// Required modifiers sit on their verb's line; optional ones are indented
    /// under it. A standalone modifier gets a line of its own, which names the
    /// verbs it also modifies; when that is every verb, it is not repeated
    /// under each one. A summary's own `\n`
    /// breaks continue in the summary column. `domain` must name a domain of
    /// `grammar`.
    ///
    /// Without domains, USAGE has one line for the action, and one FLAGS block
    /// takes the place of the domains:
    ///
    ///     USAGE
    ///       <tool> [--<flag> …]          <bare>
    ///       …
    ///
    ///     FLAGS
    ///       --<modifier> VALUE           <summary>
    ///
    /// What the table does not declare gets no line and no heading: with no
    /// command, or with an action that takes no flag, USAGE lists bare `<tool>`,
    /// `--help` and `--version`, and EXIT CODES follows.
    static func help(_ grammar: Grammar, domain: String? = nil) -> String {
        var blocks: [[Row]] = []
        if let name = domain {
            guard let d = grammar.domain(named: name) else {
                preconditionFailure("CLIKit.help: '\(name)' is not a domain of \(grammar.tool)")
            }
            blocks.append([.text("\(grammar.tool) \(d.name) — \(d.summary)")] + verbRows(d, tool: grammar.tool))
            blocks.append(exitCodeRows(grammar))
            blocks.append([.text("`\(grammar.tool) --help` lists every domain.")])
        } else {
            let t = grammar.tool
            blocks.append([.text("\(t) — \(grammar.summary)")])
            let flags = grammar.modifiers.isEmpty ? "" : " [--<flag> …]"
            let commands: [Row] = grammar.domains.isEmpty ? [] : [
                .pair("  \(t) <domain> --<verb> [--<modifier> …]", "a domain takes one verb"),
                .pair("  \(t) <domain> --help, -h", "help for one domain"),
            ]
            blocks.append([.text("USAGE"), .pair("  \(t)" + flags, grammar.bare)] + commands + [
                .pair("  \(t) --help, -h", "this help"),
                .pair("  \(t) --version, -V", "print the version"),
            ])
            if !grammar.modifiers.isEmpty {
                blocks.append([.text("FLAGS")] + grammar.modifiers.map {
                    .pair("  " + cell($0.flag, $0.arity), $0.summary)
                })
            }
            for d in grammar.domains {
                blocks.append([.text("\(d.name) — \(d.summary)")] + verbRows(d, tool: t))
            }
            blocks.append(exitCodeRows(grammar))
            let footer = grammar.footer.trimmingCharacters(in: .newlines)
            if !footer.isEmpty { blocks.append([.text(footer)]) }
        }
        return render(blocks)
    }
}

// MARK: - Layout

extension CLIKit {

    /// One help line: free text, or a left cell with a summary column.
    enum Row {
        case text(String)
        case pair(String, String)
        /// An exit-code row: its own fixed column, not the summary column.
        case code(Int32, String)
    }

    /// The summary column never moves right of this; a longer left cell puts
    /// its summary on the next line instead.
    static let summaryColumnCap = 44
    static let codeColumn = 6

    /// A flag with the labels of its values.
    private static func cell(_ flag: String, _ arity: Arity) -> String {
        arity.usage.isEmpty ? flag : "\(flag) \(arity.usage)"
    }

    static func verbRows(_ d: Domain, tool: String) -> [Row] {
        let standalone = d.modifiers.filter { $0.standalone != nil }
        // A standalone modifier every verb accepts is said once, on its own line.
        let everywhere = Set(standalone.map(\.flag).filter { m in d.verbs.allSatisfy { $0.accepts(m) } })

        var rows: [Row] = []
        for v in d.verbs {
            let required = v.requires.compactMap { d.modifier($0) }.map { cell($0.flag, $0.arity) }
            let left = (["  \(tool) \(d.name)", cell(v.flag, v.arity)] + required).joined(separator: " ")
            rows.append(.pair(left, v.summary))
            for m in v.modifiers where !everywhere.contains(m) {
                guard let mod = d.modifier(m) else { continue }
                rows.append(.pair("    " + cell(mod.flag, mod.arity), mod.summary))
            }
        }
        for m in standalone {
            let with = everywhere.contains(m.flag)
                ? "any verb above"
                : d.verbs.filter { $0.accepts(m.flag) }.map(\.flag).joined(separator: " ")
            rows.append(.pair("  \(tool) \(d.name) " + cell(m.flag, m.arity), m.summary + "\n(alone, or with \(with))"))
        }
        return rows
    }

    /// The floor's wording, in code order. A tool none of whose commands
    /// needs the daemon never exits 3, so its table leaves 3 out.
    static func floorExitCodes(_ g: Grammar) -> [(Int32, String)] {
        [(ExitCode.ok, "success"), (ExitCode.usage, "usage error (stderr says why)")]
            + (g.needsDaemon ? [(ExitCode.daemonNotRunning, "daemon precondition: no daemon running")] : [])
    }

    static func exitCodeRows(_ g: Grammar) -> [Row] {
        var meaning: [Int32: String] = [:]
        for (code, text) in floorExitCodes(g) {
            meaning[code] = g.exitCodes[code].map { text + "\n" + $0 } ?? text
        }
        for (code, text) in g.exitCodes where meaning[code] == nil { meaning[code] = text }
        return [.text("EXIT CODES")] + meaning.sorted { $0.key < $1.key }.map { .code($0.key, $0.value) }
    }

    /// Blocks separated by one blank line; pair rows share one summary column
    /// across the whole text.
    static func render(_ blocks: [[Row]]) -> String {
        let lefts = blocks.joined().compactMap { row -> Int? in
            if case let .pair(left, _) = row { return left.count }
            return nil
        }
        let column = (lefts.filter { $0 <= summaryColumnCap }.max() ?? 0) + 2

        func lines(_ left: String, _ right: String, at column: Int) -> [String] {
            let pad = String(repeating: " ", count: column)
            let parts = right.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
            var out: [String]
            if left.count + 2 <= column {
                out = [left + String(repeating: " ", count: column - left.count) + parts[0]]
            } else {
                out = [left, pad + parts[0]]
            }
            out += parts.dropFirst().map { pad + $0 }
            return out.map { $0.replacingOccurrences(of: "\\s+$", with: "", options: .regularExpression) }
        }

        return blocks.map { block in
            block.flatMap { row -> [String] in
                switch row {
                case let .text(s): return [s]
                case let .pair(left, right): return lines(left, right, at: column)
                case let .code(code, text): return lines("  \(code)", text, at: codeColumn)
                }
            }.joined(separator: "\n")
        }.joined(separator: "\n\n")
    }
}
