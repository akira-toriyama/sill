// The client verbs' side of CLIKit: what a verb that needs the daemon
// returns, written once for the family instead of once per app.

import CLIKit
import Foundation

public extension DaemonLink {

    /// nil when a daemon is running. Otherwise the outcome the verb returns,
    /// exit 3 (`CLIKit.ExitCode.daemonNotRunning`) with one of:
    ///
    ///     perch: no daemon running — start it with `perch` (or `PERCH_DEBUG=1 perch`) first
    ///     perch: cannot tell whether a daemon is running — /tmp/perch.lock: open: Permission denied
    ///
    ///     if let refused = link.requireRunning() { return refused }
    ///
    /// The verb declares `needsDaemon: true` in the app's grammar, so that
    /// help lists exit 3.
    func requireRunning() -> CLIKit.Outcome? {
        do {
            switch try probe() {
            case .running: return nil
            case .notRunning: return .fail(CLIKit.ExitCode.daemonNotRunning, notRunningMessage)
            }
        } catch {
            return .fail(CLIKit.ExitCode.daemonNotRunning, "\(app): cannot tell whether a daemon is running — \(error)")
        }
    }

    /// A verb that sends one command: `requireRunning`, then `post`, then exit
    /// 0 with no output. A verb sends ONE command, with everything that goes
    /// with it in `userInfo`: the client exits right after the post, and a
    /// second post often does not arrive (docs/daemon-link.md).
    func send(_ command: String, userInfo: [String: Any]? = nil) -> CLIKit.Outcome {
        if let refused = requireRunning() { return refused }
        post(command, userInfo: userInfo)
        return .ok()
    }

    /// `daemon --show`: a running daemon's status file, verbatim (a final
    /// newline added only when the file lacks one). With no daemon, the
    /// `requireRunning` outcome — the file outlives the daemon and would
    /// describe a dead one.
    func showStatus() -> CLIKit.Outcome {
        if let refused = requireRunning() { return refused }
        guard let text = readStatus(), !text.isEmpty else {
            return .ok("\(app): running (no status written yet)")
        }
        return CLIKit.Outcome(exitCode: CLIKit.ExitCode.ok, stdout: text.hasSuffix("\n") ? text : text + "\n")
    }

    /// The daemon's line for `config --doctor`. Running or not is a fact, not
    /// a health failure (`info`); a lock file that cannot be read fails it.
    func doctorCheck(label: String = "Daemon") -> CLIKit.DoctorReport.Check {
        do {
            switch try probe() {
            case let .running(pid):
                return .info(label, "running" + (pid.map { " (pid \($0))" } ?? ""))
            case .notRunning:
                return .info(label, "not running — start it with `\(app)`")
            }
        } catch {
            return .verdict(false, label, "cannot tell whether it is running — \(error)")
        }
    }

    /// The `requireRunning` text when no daemon runs. `<APP>_DEBUG` is
    /// LogKit's switch, spelled the same way.
    internal var notRunningMessage: String {
        "\(app): no daemon running — start it with `\(app)` (or `\(app.uppercased())_DEBUG=1 \(app)`) first"
    }
}
