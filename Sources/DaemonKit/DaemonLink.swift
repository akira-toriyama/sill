// DaemonKit — the family's link between a daemon and its own CLI: is the
// daemon running, post it a command, read the status it leaves behind.
//
// facet, perch and wand each carried the same three pieces (sill t-eyts,
// 2026-12-15): a liveness check that ran `pgrep -f` with two patterns, a
// DistributedNotificationCenter post on a frozen name, and an exit 3 when no
// daemon was there; perch and wand also read a status file for `daemon
// --show`. The liveness check was wrong in two ways:
//   • It matched the COMMAND LINE. A daemon started through Homebrew's
//     symlink (`/opt/homebrew/bin/facet`) matches neither
//     `/Contents/MacOS/<app>` nor `\.build/.*/<app>`, so every client
//     command said "not running" and was dropped (t-han2, measured in a VM).
//     Any unrelated process whose command line held the pattern counted as
//     the daemon.
//   • When `pgrep` could not be spawned it answered "running" (fail open).
// chord took a fourth route — it waited for its status file's mtime to move
// after a post — which mixed "a daemon is there" with "it acted", and its
// status file outlives the daemon.
//
// THE MECHANISM: a lock file, `/tmp/<app>.lock` by default.
//   • The daemon `claim`s it at start: `flock(LOCK_EX | LOCK_NB)` on a file
//     descriptor it keeps open until it exits. The kernel drops the lock
//     when the process ends, however it ends (quit, crash, SIGKILL), so the
//     lock cannot go stale. The daemon's pid is written into the file, for
//     messages and for `resign`, which stops that daemon — liveness never
//     trusts the file's contents.
//   • A client `probe`s: it opens the file read-only and asks for a SHARED
//     lock without waiting. Refused means a daemon holds it; granted means
//     none does, and the lock is dropped at once. No child process, nothing
//     depends on how the daemon was exec'd, and a failed system call throws —
//     it is never read as "running".
//   • A second daemon's `claim` is refused while the first holds the lock, so
//     two daemons can no longer fight over the same hotkeys and taps.
//
// Details each guarded by a test in Tests/DaemonKitTests:
//   • A probe holds its shared lock for microseconds, but a daemon starting
//     in that instant would be refused. `claim` retries for ~100 ms before it
//     reports `alreadyRunning`, which outlasts any probe and never outlasts a
//     real daemon.
//   • The descriptor is opened O_CLOEXEC, so a shell command the daemon runs
//     (wand's and chord's actions) does not inherit the lock and keep the
//     daemon "running" after it dies.
//   • The path is opened O_NOFOLLOW and must be a regular file: a symlink or
//     a FIFO planted at the path is an error, never truncated or blocked on.
//   • When the file is removed under a running daemon — `rm`, or a /tmp
//     cleaner (a lock file is never written to after the claim, so an
//     age-based one would pick it) — a probe would see no file and say "not
//     running", and a second daemon could start. The claim therefore watches
//     its file and, the moment it is unlinked or renamed, creates and locks a
//     new one at the path (ClaimHolder.swift).
//   • `claim` is idempotent within one process: a second call for the same
//     path keeps the first lock instead of refusing its own daemon.
//
// What it does NOT do: confirm that the daemon acted on a command. A post is
// fire-and-forget over DNC, as in every copy. Liveness is now exact, which was
// the job chord's ack was really doing; an acknowledgement needs a reply
// channel (chord's query socket is one) and no second app has asked for it.
// docs/daemon-link.md records this decision.
//
// WHAT STAYS IN THE APP: the DNC name and the status path (frozen strings,
// passed in as they are today — an old CLI must keep driving a new daemon and
// back), the command vocabulary and how the daemon handles it, what the status
// text says, and what the daemon does when `claim` refuses it.
//
// Foundation only, zero AppKit — DistributedNotificationCenter and flock make
// it macOS-specific. It depends on CLIKit for the client verbs' `Outcome`
// (Outcomes.swift), so the "no daemon" message and exit 3 are written once.
//
// How an app declares and calls it: docs/daemon-link.md.

import Foundation

/// One app's link to its daemon: the lock that says a daemon is running, the
/// DistributedNotificationCenter name its commands travel on, and the status
/// file it rewrites. Declare it once, as a constant both halves of the app use:
///
///     static let link = DaemonLink(app: "perch", controlName: "com.perch.app.control")
///
/// The daemon calls `claim` first thing; a client verb calls `requireRunning`
/// (or `send`, `showStatus`) — docs/daemon-link.md.
public struct DaemonLink: Sendable, Hashable {
    /// The app's name: `perch`. It names the default files and starts every
    /// message (`perch: no daemon running …`).
    public let app: String
    /// The DistributedNotificationCenter name a command is posted on. FROZEN
    /// per app (`com.perch.app.control`): a new CLI drives an old daemon and
    /// back, so pass today's string unchanged.
    public let controlName: String
    /// The file the daemon holds locked while it runs.
    public let lockPath: String
    /// The file the daemon rewrites with its status, for `daemon --show`.
    public let statusPath: String

    /// `lockPath` defaults to `/tmp/<app>.lock` and `statusPath` to
    /// `/tmp/<app>.status`, next to LogKit's `/tmp/<app>.log`. An app whose
    /// status file already has another name (facet: `/tmp/facet-status.json`)
    /// passes it. Tests pass both, inside a temporary directory.
    public init(app: String, controlName: String,
                statusPath: String? = nil, lockPath: String? = nil) {
        self.app = app
        self.controlName = controlName
        self.statusPath = statusPath ?? "/tmp/\(app).status"
        self.lockPath = lockPath ?? "/tmp/\(app).lock"
    }
}
