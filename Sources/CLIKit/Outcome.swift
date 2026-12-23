// What a command produced, the one dispatch path, and the one exit site.

import Foundation

public extension CLIKit {

    /// The result of a command: what to write and how to exit. Handlers
    /// return one instead of exiting, so the whole command line is testable;
    /// `finish` is the only place that turns it into output and an exit.
    struct Outcome: Sendable, Equatable {
        public var exitCode: Int32
        /// Written verbatim — no newline is added here.
        public var stdout: String
        /// Written verbatim — no newline is added here.
        public var stderr: String

        public init(exitCode: Int32, stdout: String = "", stderr: String = "") {
            self.exitCode = exitCode
            self.stdout = stdout
            self.stderr = stderr
        }

        /// Exit 0, with `text` and a newline on stdout (nothing for nil).
        public static func ok(_ text: String? = nil) -> Outcome {
            Outcome(exitCode: ExitCode.ok, stdout: text.map { $0 + "\n" } ?? "")
        }

        /// Exit `code`, with `message` and a newline on stderr. The message is
        /// written as given: start it with `<tool>: ` like every family error.
        public static func fail(_ code: Int32, _ message: String) -> Outcome {
            Outcome(exitCode: code, stderr: message + "\n")
        }

        /// Exit `code` and write nothing: the handler already printed (a
        /// streaming watch, a report printed line by line).
        public static func code(_ code: Int32) -> Outcome {
            Outcome(exitCode: code)
        }
    }

    /// Resolve `argv` and act on it: nil for a bare argv (the app runs its
    /// daemon), help or the version as an `ok`, a usage error as exit 2 with
    /// `<tool>: <reason>` on stderr, otherwise whatever the handler returns.
    /// Never nil in a grammar without domains, which runs its handler instead.
    /// Never exits, so a test can call it with any argv. In a debug build it
    /// stops on an exit 3 that help does not list (`needsDaemon` missing).
    @MainActor
    static func dispatch(_ argv: [String], _ grammar: Grammar) -> Outcome? {
        switch resolve(argv, grammar) {
        case .success(.bare):
            return nil
        case let .success(.help(domain)):
            return .ok(help(grammar, domain: domain))
        case .success(.version):
            return .ok("\(grammar.tool) \(grammar.version)")
        case let .success(.run(invocation)):
            let outcome = grammar.handler(for: invocation)(invocation)
            let undeclared = grammar.undeclaredDaemonExit(outcome, of: invocation)
            assert(undeclared == nil, undeclared ?? "")
            return outcome
        case let .failure(error):
            return .fail(ExitCode.usage, "\(grammar.tool): " + error.message(in: grammar))
        }
    }

    /// Write `outcome` (stdout, then stderr) and exit with its code. Call it
    /// once, from the app's `main`:
    ///
    ///     if let outcome = CLIKit.dispatch(argv, grammar) { CLIKit.finish(outcome) }
    ///     runDaemon()
    static func finish(_ outcome: Outcome) -> Never {
        // Whatever a handler `print`ed sits in the C stdio buffer; flush it
        // first so it lands before the outcome's own text, not after.
        fflush(nil)
        if !outcome.stdout.isEmpty { FileHandle.standardOutput.write(Data(outcome.stdout.utf8)) }
        if !outcome.stderr.isEmpty { FileHandle.standardError.write(Data(outcome.stderr.utf8)) }
        exit(outcome.exitCode)
    }
}

extension CLIKit.Grammar {
    /// Why help is wrong about `outcome`: it is an exit 3 from a command that
    /// does not declare `needsDaemon`, and `exitCodes` gives 3 no meaning of
    /// the app's own (wand: `cast --record` refuses while a daemon runs). nil
    /// when the table and the handler agree, and in a grammar without domains,
    /// which cannot declare `needsDaemon`.
    func undeclaredDaemonExit(_ outcome: CLIKit.Outcome, of invocation: CLIKit.Invocation) -> String? {
        let code = CLIKit.ExitCode.daemonNotRunning
        guard outcome.exitCode == code, exitCodes[code] == nil, let d = domain(named: invocation.domain),
              !(d.verb(invocation.verb)?.needsDaemon ?? d.modifier(invocation.verb)?.needsDaemon ?? false)
        else { return nil }
        return "`\(tool) \(d.name) \(invocation.verb)` exited \(code) but does not declare `needsDaemon: true`, "
            + "which is what lists exit \(code) in help"
    }

    /// The handler a resolved invocation names. `resolve` only ever returns
    /// invocations of this grammar, so a miss is a programming error.
    func handler(for invocation: CLIKit.Invocation) -> CLIKit.Handler {
        if let run { return run }
        guard let d = domain(named: invocation.domain) else {
            preconditionFailure("CLIKit: '\(invocation.domain)' is not a domain of \(tool)")
        }
        if let verb = d.verb(invocation.verb) { return verb.run }
        if let run = d.modifier(invocation.verb)?.standalone { return run }
        preconditionFailure("CLIKit: '\(invocation.verb)' is neither a verb nor a standalone modifier of \(tool) \(d.name)")
    }
}
