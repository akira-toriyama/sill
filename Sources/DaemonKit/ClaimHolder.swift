// The daemon's claim, held for the rest of the process's life, and its repair
// when the lock file is removed underneath it.

import Foundation
import Synchronization

/// One claimed lock file. The process-wide registry keeps every holder alive
/// until the process exits — when the kernel drops the lock — so no caller can
/// release the claim by letting a value go out of scope.
final class ClaimHolder: @unchecked Sendable {

    /// The claimed lock files of this process, by path.
    private static let claimed = Mutex<[String: ClaimHolder]>([:])

    static func claimForProcess(path: String,
                                trace: (@Sendable (String) -> Void)?) throws(DaemonLink.ClaimError) {
        try claimed.withLock { (held: inout [String: ClaimHolder]) throws(DaemonLink.ClaimError) in
            guard held[path] == nil else { return }
            held[path] = try ClaimHolder(path: path, trace: trace)
        }
    }

    let path: String
    private let trace: (@Sendable (String) -> Void)?
    /// Serial: every use of `fd` and `watch` after `init` runs here.
    private let queue: DispatchQueue
    private var fd: Int32
    private var watch: RemovalWatch?

    /// Acquire the lock (DaemonLink.claim's retries included) and start
    /// watching the file. Not registered: `claimForProcess` registers, tests
    /// hold a holder of their own and `release` it.
    init(path: String, trace: (@Sendable (String) -> Void)?) throws(DaemonLink.ClaimError) {
        self.path = path
        self.trace = trace
        self.queue = DispatchQueue(label: "sill.DaemonKit.claim")
        self.fd = try LockFile.acquire(path).get()
        trace?("claimed \(path) (pid \(getpid()))")
        queue.sync { arm() }
    }

    /// The descriptor holding the lock now. Tests only.
    var heldDescriptor: Int32 { queue.sync { fd } }

    /// Stop watching and drop the lock; returns once the descriptor is
    /// closed. Tests only — a daemon never releases.
    func release() {
        // The watch's cancel handler runs later, on `queue`: wait for it
        // outside `queue`, or a probe right after this call still finds the
        // lock held.
        let closed = DispatchSemaphore(value: 0)
        queue.sync {
            let old = fd
            fd = -1
            if let watch {
                watch.cancel {
                    close(old)
                    closed.signal()
                }
            } else {
                if old >= 0 { close(old) }
                closed.signal()
            }
            watch = nil
        }
        closed.wait()
    }

    // MARK: - On `queue`

    private func arm() {
        watch = RemovalWatch(fd: fd, queue: queue) { [weak self] in self?.fileMoved() }
    }

    /// The held file was unlinked, renamed or revoked. If the path no longer
    /// names it, a probe would answer "not running": lock a new file there.
    private func fileMoved() {
        guard fd >= 0, !LockFile.names(path, fd) else { return }
        let old = fd
        switch LockFile.acquire(path) {
        case let .success(new):
            watch?.cancel { close(old) }
            fd = new
            arm()
            trace?("\(path) was removed or replaced; locked a new one (pid \(getpid()))")
        case let .failure(error):
            // Keep the old descriptor: closing it gains nothing, and the path
            // now belongs to someone else.
            watch?.cancel {}
            watch = nil
            trace?("\(path) was removed or replaced, and locking a new one failed — \(error)")
        }
    }
}
