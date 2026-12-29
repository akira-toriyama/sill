// `<app> daemon --resign`: sign the installed app with the user's own identity
// and restart its daemon (Restart.swift). Why an app needs the verb, and what to
// pass: docs/daemon-link.md, "Signing the installed app".
//
// THE IDENTITY IS MATCHED BY ITS FULL NAME, before codesign sees it.
// `codesign --sign <name>` takes an identity whose name only contains <name>
// when there is no exact match, and `security find-certificate -c <name>` finds
// that one too, so neither notices that the app gets someone else's signature
// (docs/daemon-link.md, "Measured"). Once the exact name is known to be there,
// codesign prefers it (codesign(1), SIGNING IDENTITIES).

import CLIKit
import Foundation

public extension DaemonLink {

    /// `daemon --resign`: sign the installed `bundle` with `identity`, then
    /// restart the daemon.
    ///
    ///     static func resign(_: CLIKit.Invocation) -> CLIKit.Outcome {
    ///         link.resign(bundle: "Facet.app", identity: "facet Local Signing")
    ///     }
    ///
    /// - Parameters:
    ///   - bundle: The app's bundle, `Facet.app`. Looked for in Homebrew's
    ///     Cellar (the newest version), `/Applications` and `~/Applications`,
    ///     in that order; the first one found is signed.
    ///   - identity: The full name of the signing identity in the login
    ///     keychain: `SIGNING_CN` in the app's `app.vars`.
    ///   - otherAgents: The labels of LaunchAgents that may run the daemon
    ///     besides the one of `brew services`.
    ///
    /// The restart stops the running daemon, also one that was started by hand,
    /// and starts it again the way it is set up: through the LaunchAgent that is
    /// loaded, or else by opening the app. With no daemon running and no agent
    /// loaded, nothing is started, and nothing is ever registered to start at
    /// login. "restarted it" means that a new daemon holds the lock.
    ///
    /// Prints a line before each step. Exits 0 once the app is signed, also when
    /// the daemon could not be restarted (stderr says so, and what to do), and 1
    /// when the app was not signed: no app, no identity, or codesign failed.
    /// Never 3, which means that no daemon runs: this verb needs none, so do not
    /// declare `needsDaemon` for it.
    func resign(bundle: String, identity: String, otherAgents: [String] = []) -> CLIKit.Outcome {
        Resign(link: self, bundle: bundle, identity: identity, otherAgents: otherAgents).run()
    }
}

/// One run of `daemon --resign`. A type of its own so that a test can stand in
/// for the disk, for the commands and for the daemon.
struct Resign {
    let link: DaemonLink
    let bundle: String
    let identity: String
    let otherAgents: [String]

    var homebrew = "/opt/homebrew"
    var applications = "/Applications"
    var home = NSHomeDirectory()
    /// Flushed, so that in a pipe or a log codesign's own lines come after it.
    var say: (String) -> Void = { print($0); fflush(nil) }
    var execute: (Command) -> Command.Result = { $0.run() }
    /// What every app's `daemon --quit` posts.
    var quit: () -> Void
    var terminate: (Int32) -> Void = { kill($0, SIGTERM) }
    /// Between two reads of the lock.
    var pause: () -> Void = { usleep(50_000) }

    var app: String { link.app }

    init(link: DaemonLink, bundle: String, identity: String, otherAgents: [String]) {
        self.link = link
        self.bundle = bundle
        self.identity = identity
        self.otherAgents = otherAgents
        quit = { link.post("quit") }
    }

    func run() -> CLIKit.Outcome {
        guard let installed = installedApp() else {
            return .fail(Self.notSigned, """
                \(app): no \(bundle) in \(homebrew)/Cellar/\(app)/*/, \(applications) or ~/Applications.
                Install it with `brew install akira-toriyama/tap/\(app)`, or copy your own build to \(applications).
                """)
        }
        say("\(app): found \(installed)")

        guard hasIdentity() else {
            return .fail(Self.notSigned, """
                \(app): no signing identity named "\(identity)" in your login keychain.
                Create it once, in a terminal, then sign again:
                  \(setupScript())
                  \(app) daemon --resign
                """)
        }

        say("\(app): signing it as \"\(identity)\"")
        let codesign = execute(Command("/usr/bin/codesign", ["--force", "--sign", identity, installed], .inherited))
        guard codesign.status == 0 else {
            return .fail(Self.notSigned, "\(app): codesign failed (exit \(codesign.status))")
        }

        return restart(installed)
    }

    /// The exit code of every failure of this verb. stderr says which it was.
    static let notSigned: Int32 = 1

    /// Homebrew's copy comes first, because it is the one `brew services` runs.
    func installedApp() -> String? {
        let cellar = "\(homebrew)/Cellar/\(app)"
        let versions = (try? FileManager.default.contentsOfDirectory(atPath: cellar)) ?? []
        // `.numeric` puts 1.10.0 above 1.2.0; a plain comparison does not.
        let newestFirst = versions.sorted { $0.compare($1, options: .numeric) == .orderedDescending }
        return (newestFirst.map { "\(cellar)/\($0)/\(bundle)" }
            + ["\(applications)/\(bundle)", "\(home)/Applications/\(bundle)"])
            .first { FileManager.default.fileExists(atPath: $0) }
    }

    /// Whether the login keychain holds an identity of exactly this name.
    /// `find-identity` without `-v`: a self-signed identity is not trusted, and
    /// `-v` lists only trusted ones.
    func hasIdentity() -> Bool {
        let listed = execute(Command("/usr/bin/security", [
            "find-identity", "-p", "codesigning", "\(home)/Library/Keychains/login.keychain-db",
        ], .captured))
        return Self.identities(in: listed.output).contains(identity)
    }

    /// The names in `security find-identity`'s list, whose lines read
    /// `  1) <40 hex digits> "<name>"`, some with a remark after the name.
    static func identities(in list: String) -> [String] {
        list.split(separator: "\n").compactMap { line in
            guard let open = line.firstIndex(of: "\""), let close = line.lastIndex(of: "\""), open < close
            else { return nil }
            return String(line[line.index(after: open)..<close])
        }
    }

    /// Homebrew links the script under `share/<app>/`; a checkout has it at its root.
    func setupScript() -> String {
        let shared = "\(homebrew)/share/\(app)/setup-signing-cert.sh"
        return FileManager.default.fileExists(atPath: shared) ? shared : "./setup-signing-cert.sh"
    }
}

/// A command run to its end.
struct Command: Equatable {
    /// Where the command's own output goes. `captured` keeps stdout and drops stderr.
    enum Output { case inherited, discarded, captured }

    struct Result {
        /// The exit status, or -1 when the command could not be started.
        var status: Int32
        var output = ""
    }

    let path: String
    let arguments: [String]
    let output: Output

    /// The command as a user types it.
    var typed: String { ([(path as NSString).lastPathComponent] + arguments).joined(separator: " ") }

    init(_ path: String, _ arguments: [String], _ output: Output) {
        self.path = path
        self.arguments = arguments
        self.output = output
    }

    func run() -> Result {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        let pipe = Pipe()
        if output != .inherited {
            process.standardOutput = output == .captured ? pipe : FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
        }
        do { try process.run() } catch { return Result(status: -1) }
        let data = output == .captured ? pipe.fileHandleForReading.readDataToEndOfFile() : Data()
        process.waitUntilExit()
        return Result(status: process.terminationStatus, output: String(decoding: data, as: UTF8.self))
    }
}
