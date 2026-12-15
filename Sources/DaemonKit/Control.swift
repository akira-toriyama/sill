// Commands over DistributedNotificationCenter: the client's post and the
// daemon's observer, on the one frozen name.

import Foundation

public extension DaemonLink {

    /// Client side: post `command` on `controlName` — the notification's
    /// object is the command string, as in every family app. Fire and forget,
    /// with no liveness check: a verb normally calls `send`, which checks
    /// first. `userInfo` values must be strings or numbers.
    func post(_ command: String, userInfo: [String: Any]? = nil) {
        DistributedNotificationCenter.default().postNotificationName(
            Notification.Name(controlName), object: command, userInfo: userInfo,
            deliverImmediately: true)
    }

    /// Daemon side: run `handler` on the main actor for every command posted
    /// on `controlName`. Delivery goes through the main run loop, so the
    /// daemon must be servicing it (AppKit's `run`, or `RunLoop.main`). The
    /// center keeps the observer for the life of the process; the returned
    /// token only matters to a caller that wants to remove it.
    @discardableResult
    func observe(_ handler: @escaping @MainActor @Sendable (Message) -> Void) -> any NSObjectProtocol {
        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name(controlName), object: nil, queue: .main
        ) { note in
            let message = Message(note)
            // `queue: .main` runs this on the main thread, which Swift 6 does
            // not infer as the main actor.
            MainActor.assumeIsolated { handler(message) }
        }
    }
}
