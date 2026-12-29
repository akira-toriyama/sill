// The lock file: the daemon's `claim` and the client's `probe`. The why is in
// the header of DaemonLink.swift.

import Foundation

public extension DaemonLink {

    /// What `probe` found.
    enum Liveness: Sendable, Equatable {
        /// A process holds the lock. `pid` is what that daemon wrote into the
        /// file — nil while it has not written it yet, and when the file is
        /// another account's. Shown in messages, and the daemon that `resign`
        /// stops; never used to decide liveness.
        case running(pid: Int32?)
        /// Nobody holds the lock, or there is no lock file.
        case notRunning
    }

    /// A system call on the lock file failed for a reason other than the lock
    /// being held: the answer is unknown, and it is never read as "running".
    struct LockFileError: Error, Sendable, Equatable, CustomStringConvertible {
        public let path: String
        /// What failed, in words: `open: Permission denied`, `not a regular file`.
        public let reason: String

        public init(path: String, reason: String) {
            self.path = path
            self.reason = reason
        }

        public var description: String { "\(path): \(reason)" }
    }

    /// Why `claim` refused to make this process the daemon.
    enum ClaimError: Error, Sendable, Equatable, CustomStringConvertible {
        /// Another process holds the lock: a daemon is already running. `pid`
        /// is what it wrote into the file, nil when unreadable.
        case alreadyRunning(pid: Int32?, path: String)
        /// The lock file could not be opened or locked.
        case lockFile(LockFileError)

        /// One line, without the app's prefix: log it as `"<app>: \(error)"`.
        public var description: String {
            switch self {
            case let .alreadyRunning(pid, path):
                return "another daemon is already running (\(pid.map { "pid \($0), " } ?? "")lock \(path))"
            case let .lockFile(error):
                return "cannot claim the daemon lock — \(error)"
            }
        }
    }

    /// Is a daemon running? Opens the lock file read-only and asks for a shared
    /// lock without waiting: refused means a daemon holds the file, granted
    /// means none does (the lock is dropped before this returns). A missing
    /// file is `notRunning` — no daemon has started since /tmp was last
    /// cleared. Any other failure throws: a client that cannot tell must say
    /// so, not post into the void.
    ///
    /// Inside the daemon's own process this answers `.running` too — the
    /// daemon's lock is held on another open file description.
    func probe() throws(LockFileError) -> Liveness {
        let fd = open(lockPath, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
        if fd < 0 {
            let code = errno
            if code == ENOENT { return .notRunning }
            throw LockFile.error(lockPath, "open", code)
        }
        defer { close(fd) }
        if let reason = LockFile.notRegular(fd) { throw LockFileError(path: lockPath, reason: reason) }
        switch LockFile.lock(fd, LOCK_SH | LOCK_NB) {
        case 0:
            return .notRunning
        case EWOULDBLOCK:
            return .running(pid: LockFile.readPid(fd))
        case let code:
            throw LockFile.error(lockPath, "flock", code)
        }
    }

    /// Make this process THE daemon, for the rest of its life. Call it first
    /// in the daemon path, before the daemon installs anything a second copy
    /// would fight over (event taps, hotkeys, the status file):
    ///
    ///     do { try link.claim(trace: { log.line("daemon-link: \($0)") }) }
    ///     catch { log.line("perch: \(error)"); fputs("perch: \(error)\n", stderr); exit(1) }
    ///
    /// The lock is never released by the process: the kernel drops it when the
    /// process exits. While held, the file is watched; if it is removed or
    /// renamed, a new one is created and locked at once. `trace` gets one line
    /// for the claim and for each such repair, on a private queue.
    ///
    /// Calling it again in the same process, for the same path, keeps the
    /// first lock and returns.
    func claim(trace: (@Sendable (String) -> Void)? = nil) throws(ClaimError) {
        try ClaimHolder.claimForProcess(path: lockPath, trace: trace)
    }
}

// MARK: - System calls

/// The few system calls both halves make, each with errno captured at once.
enum LockFile {

    /// How long `acquire` keeps retrying a lock someone else holds: a probe
    /// holds its shared lock for microseconds, a daemon holds it for good.
    static let attempts = 10
    static let retryInterval: useconds_t = 10_000   // 10 ms → ~100 ms in all

    /// Open (creating it if missing) and exclusively lock the file at `path`,
    /// then write this process's pid into it. Returns the descriptor, which
    /// the caller keeps open for as long as it holds the lock.
    static func acquire(_ path: String,
                        attempts: Int = attempts,
                        retryInterval: useconds_t = retryInterval) -> Result<Int32, DaemonLink.ClaimError> {
        // Whether the last attempt found the lock held, and the holder's pid.
        var held = false
        var holderPid: Int32?
        for attempt in 1...max(attempts, 1) {
            if attempt > 1 { usleep(retryInterval) }
            let fd = open(path, O_RDWR | O_CREAT | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK, 0o644)
            guard fd >= 0 else { return .failure(.lockFile(error(path, "open", errno))) }
            if let reason = notRegular(fd) {
                close(fd)
                return .failure(.lockFile(DaemonLink.LockFileError(path: path, reason: reason)))
            }
            switch lock(fd, LOCK_EX | LOCK_NB) {
            case 0:
                // The file may have been unlinked or replaced between `open`
                // and `flock`: a lock on an inode the path no longer names
                // guards nothing. Try again on whatever the path names now.
                if names(path, fd) {
                    writePid(fd, getpid())
                    return .success(fd)
                }
                held = false
            case EWOULDBLOCK:
                held = true
                holderPid = readPid(fd)
            case let code:
                close(fd)
                return .failure(.lockFile(error(path, "flock", code)))
            }
            close(fd)
        }
        if held { return .failure(.alreadyRunning(pid: holderPid, path: path)) }
        return .failure(.lockFile(DaemonLink.LockFileError(
            path: path, reason: "replaced by another file on every attempt to lock it")))
    }

    /// `flock`, retried on EINTR. Returns 0 or the errno.
    static func lock(_ fd: Int32, _ operation: Int32) -> Int32 {
        while true {
            if flock(fd, operation) == 0 { return 0 }
            let code = errno
            if code != EINTR { return code }
        }
    }

    /// nil for a regular file; otherwise why the descriptor is refused.
    static func notRegular(_ fd: Int32) -> String? {
        var st = stat()
        guard fstat(fd, &st) == 0 else { return "fstat: \(message(errno))" }
        return (st.st_mode & mode_t(S_IFMT)) == mode_t(S_IFREG) ? nil : "not a regular file"
    }

    /// Whether `path` still names the file open on `fd`.
    static func names(_ path: String, _ fd: Int32) -> Bool {
        var atPath = stat(), held = stat()
        guard lstat(path, &atPath) == 0, fstat(fd, &held) == 0 else { return false }
        return atPath.st_dev == held.st_dev && atPath.st_ino == held.st_ino
    }

    /// The pid written in the file: a positive decimal and a newline. nil when
    /// `owner` does not own the file: any account can put one in /tmp and lock it,
    /// and `resign` sends a signal to this pid.
    static func readPid(_ fd: Int32, owner: uid_t = getuid()) -> Int32? {
        var st = stat()
        guard fstat(fd, &st) == 0, st.st_uid == owner else { return nil }
        var buffer = [UInt8](repeating: 0, count: 32)
        let n = buffer.withUnsafeMutableBytes { pread(fd, $0.baseAddress, $0.count, 0) }
        guard n > 0 else { return nil }
        let text = String(decoding: buffer[0..<n], as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let pid = Int32(text), pid > 0 else { return nil }
        return pid
    }

    /// Replace the file's contents with `pid`. Best effort: a failed write
    /// leaves the lock — the real signal — untouched.
    static func writePid(_ fd: Int32, _ pid: Int32) {
        let bytes = Array("\(pid)\n".utf8)
        _ = ftruncate(fd, 0)
        _ = bytes.withUnsafeBytes { pwrite(fd, $0.baseAddress, $0.count, 0) }
    }

    static func error(_ path: String, _ call: String, _ code: Int32) -> DaemonLink.LockFileError {
        DaemonLink.LockFileError(path: path, reason: "\(call): \(message(code))")
    }

    static func message(_ code: Int32) -> String {
        String(cString: strerror(code))
    }
}
