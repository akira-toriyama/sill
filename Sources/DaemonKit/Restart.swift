// The end of `daemon --resign`: the running daemon still has the old signature,
// so a new one takes its place.
//
// THE OLD DAEMON IS STOPPED HERE, whoever started it. `brew services restart`
// and `launchctl kickstart -k` stop only a daemon that launchd started. One
// started by hand (`wand`, `open Wand.app`) outlives them, and the new daemon
// finds the lock held and exits 1 (docs/daemon-link.md, "Measured").
//
// AN AGENT IS RESTARTED ONLY WHEN IT IS LOADED: `brew services restart` on one
// that is not loaded registers it to start at login, which nobody asked for.
//
// "RESTARTED" IS READ FROM THE LOCK, never from the exit status of the command
// that starts the daemon: that one is 0 for a daemon that exits at once, too.

import CLIKit
import Foundation

extension Resign {

    /// How often the lock is read, `pause` (50 ms) apart.
    private enum Reads {
        /// facet puts its parked windows back before it exits, in up to 2 s.
        static let untilStopped = 100
        static let untilStarted = 200
        /// chord takes the lock, finds that it has no Accessibility grant, and
        /// exits. A daemon counts as started once it has held the lock this long.
        static let steady = 20
    }

    /// Replace the running daemon with the app at `installed`. Exit 0 in every
    /// case, because the app is signed: stderr says what is left to do.
    func restart(_ installed: String) -> CLIKit.Outcome {
        let old: DaemonLink.Liveness
        do {
            old = try link.probe()
        } catch {
            return signedBut("cannot tell whether a daemon is running — \(error)")
        }
        let agent = startOfLoadedAgent()
        if old == .notRunning, agent == nil {
            return .ok("\(app): no daemon was running, so none was started — start it with `\(app)`")
        }
        // `-n`, because LaunchServices may still list the daemon that just exited.
        let start = agent ?? Command("/usr/bin/open", ["-g", "-n", installed], .discarded)

        say("\(app): restarting the daemon")
        if case .running = old, !stop(old) {
            let byHand = pid(of: old).map { "stop it with `kill -9 \($0)`" } ?? "stop it"
            return signedBut("the old daemon is still running — \(byHand), then run `\(start.typed)`")
        }
        let started = execute(start)
        guard started.status == 0 else {
            return signedBut("`\(start.typed)` failed (exit \(started.status)) — run it yourself to see why")
        }
        guard newDaemonStays() else {
            return signedBut("no daemon stayed up after `\(start.typed)` — /tmp/\(app).log may say why; "
                + "run it again once that is fixed")
        }
        return .ok("\(app): restarted it with `\(start.typed)`")
    }

    private func signedBut(_ problem: String) -> CLIKit.Outcome {
        CLIKit.Outcome(exitCode: CLIKit.ExitCode.ok, stderr: "\(app): signed, but \(problem)\n")
    }

    // MARK: - The agent

    /// The command that starts the daemon through its LaunchAgent, or nil when
    /// none is loaded. `kickstart` goes without `-k`: the old daemon has stopped by
    /// then, and `-k` would kill the one that launchd has just put in its place,
    /// which makes launchd wait for 10 seconds before the next.
    private func startOfLoadedAgent() -> Command? {
        if homebrewServiceIsLoaded() {
            return Command("\(homebrew)/bin/brew", ["services", "restart", app], .discarded)
        }
        return otherAgents.map { "gui/\(getuid())/\($0)" }
            .first { execute(Command("/bin/launchctl", ["print", $0], .discarded)).status == 0 }
            .map { Command("/bin/launchctl", ["kickstart", $0], .discarded) }
    }

    /// Homebrew is asked, not launchd, because the label is Homebrew's to
    /// change: `homebrew.mxcl.<app>` became `sh.brew.<app>`.
    private func homebrewServiceIsLoaded() -> Bool {
        struct Service: Decodable { let loaded: Bool }
        let info = execute(Command("\(homebrew)/bin/brew", ["services", "info", app, "--json"], .captured))
        let services = try? JSONDecoder().decode([Service].self, from: Data(info.output.utf8))
        return services?.first?.loaded ?? false
    }

    // MARK: - The lock

    /// Stop the daemon that holds the lock. `quit` comes first, because facet
    /// puts its parked windows back only then. SIGTERM follows, because a daemon
    /// that is still waiting for the Accessibility grant does not hear `quit`.
    private func stop(_ old: DaemonLink.Liveness) -> Bool {
        quit()
        if hasStopped(old) { return true }
        if let pid = pid(of: old) { terminate(pid) }
        return hasStopped(old)
    }

    /// The pid of `old`, read from the lock again just before it is used. Once
    /// `old` has lost the lock, its pid may be another process's: then this is nil.
    private func pid(of old: DaemonLink.Liveness) -> Int32? {
        guard let now = try? link.probe(), now == old, case let .running(pid) = now else { return nil }
        return pid
    }

    /// Wait until `old` no longer holds the lock. launchd may have started the
    /// next daemon by then, so the lock need not be free.
    private func hasStopped(_ old: DaemonLink.Liveness) -> Bool {
        for _ in 0..<Reads.untilStopped {
            if let now = try? link.probe(), now != old { return true }
            pause()
        }
        return false
    }

    /// Whether a daemon takes the lock and keeps it. It is a new one: the old one
    /// has lost the lock by now.
    private func newDaemonStays() -> Bool {
        var last: DaemonLink.Liveness?
        var steady = 0
        for _ in 0..<Reads.untilStarted {
            let now = try? link.probe()
            if case .running = now {
                steady = now == last ? steady + 1 : 1
                if steady == Reads.steady { return true }
            } else {
                steady = 0
            }
            last = now
            pause()
        }
        return false
    }
}
