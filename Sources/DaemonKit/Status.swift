// The status file: the daemon's one-way answer to "what are you doing" —
// DistributedNotificationCenter has no reply channel.

import Foundation

public extension DaemonLink {

    /// Daemon side: replace the status file with `text`. Atomic (a temporary
    /// file renamed over the path), so a reader never sees half of it.
    func writeStatus(_ text: String) throws {
        try text.write(toFile: statusPath, atomically: true, encoding: .utf8)
    }

    /// The status file's text, or nil when there is none. The file OUTLIVES
    /// the daemon: read it only once `probe` says a daemon runs, or use
    /// `showStatus`, which does both.
    func readStatus() -> String? {
        try? String(contentsOfFile: statusPath, encoding: .utf8)
    }
}
