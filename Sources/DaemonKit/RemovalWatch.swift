// A kqueue watch on an open file for the events that take it away from its
// path. Its own file because it is the one part of the lock with no Linux
// counterpart in libdispatch (the lock logic is exercised on Linux too).

import Foundation

/// Calls `handler` on `queue` when the file open on `fd` is unlinked, renamed
/// or revoked. Holds no reference to the descriptor's lifetime: the owner
/// closes it, and only after `cancel`'s completion has run.
final class RemovalWatch {
    private let source: any DispatchSourceFileSystemObject

    init(fd: Int32, queue: DispatchQueue, handler: @escaping @Sendable () -> Void) {
        source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd, eventMask: [.delete, .rename, .revoke], queue: queue)
        source.setEventHandler(handler: handler)
        source.resume()
    }

    /// Stop watching. `completion` runs on the watch's queue once the kernel
    /// no longer uses the descriptor — the only safe place to close it.
    func cancel(_ completion: @escaping @Sendable () -> Void) {
        source.setCancelHandler(handler: completion)
        source.cancel()
    }
}
