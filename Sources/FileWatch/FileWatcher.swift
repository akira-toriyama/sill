// FileWatch — the family's config-file watcher, lifted from four copies that
// had drifted apart (t-yv76):
//   • perch  ConfigWatcher.swift — 150 ms trailing debounce, mask had .attrib,
//            gave up when the file was missing at start
//   • facet  ConfigWatcher.swift — 200 ms latch from the FIRST event, no .attrib
//   • wand   ConfigWatcher.swift — 200 ms trailing, polled a missing file every
//            2 s and gave up after 30 tries
//   • chord  Controller.swift (inline) — watched the parent directory while the
//            file was missing, no debounce
// All four re-opened the file after an editor's atomic rename. When the file was
// missing for longer than the re-open delay, perch and facet stopped watching for
// good, wand polled for a minute and then stopped, and only chord recovered.
//
// Mechanism only. The app names the path and decides what a change means
// (reload, re-validate, log). FileWatch owns no config vocabulary and no
// logger; the optional `trace` callback hands the app one line per state
// transition so it can route it to its own `Log`.
//
// What one `FileWatcher` guarantees:
//   * It follows the PATH, not the inode. An in-place write, an atomic
//     replace (write a temp file, rename it over), a backup-and-rewrite save
//     (rename the original away, write a new file), a delete, a re-create, a
//     `touch`, a chmod — each ends in one `onChange` after the burst settles.
//   * A missing file is never fatal. The watcher keeps a kqueue source on the
//     deepest EXISTING directory above the path (chord's answer, generalised:
//     a missing `~/.config/<app>/` is waited for too, and nothing is created
//     on disk). The file is picked up the moment it appears.
//   * When the path is a symlink (a dotfiles checkout), the directory of each
//     hop in the link chain is watched as well, so retargeting the link and a
//     target that is deleted and comes back later are both seen.
//   * Directory events are only a hint. Whether the FILE changed is decided
//     by `stat` — the device + inode at the path — so a sibling written into
//     the same directory (facet's config export, an editor's swap file) is
//     not a change and does not reload the app.
//   * Trailing debounce: `onChange` runs once the events have been quiet for
//     `debounce` (perch's semantics, now everyone's). facet's latch fired a
//     fixed time after the FIRST event, which can land in the middle of a
//     save; a leading edge would hand the app a truncated file on an in-place
//     save. Neither is offered.
//   * An empty file is held back. `cat src > config.toml` truncates the file
//     and writes it later, once `cat` runs; 1.4 s passed between the two on a
//     fresh capsule VM, longer than the debounce. So when the events have settled
//     and the file is empty, and the app has not been told that yet,
//     `onChange` waits up to `emptyGrace` for the content. A file emptied on
//     purpose is delivered when the grace ends. The app's config loader cannot
//     do this in FileWatch's place: an empty file is a valid config (every key
//     at its default), and the loader sees the same empty file in both cases.
//   * A change made between `open` and the kernel registering the source
//     raises no event, so it is looked for: when the registration lands, the
//     file's `stat` is compared with the one taken at `open`.
//
// Mask choice: the file source listens for .write .extend .attrib .delete
// .rename .revoke. `.attrib` is perch's: `touch config.toml` reloads, and so
// do chmod and xattr changes. A read does not raise it — FileWatcherTests
// reads the file inside every `onChange` and requires the delivery count to
// stay exact, so a reload that re-triggered itself would fail there.
//
// Threading: `@MainActor`. Sources and the debounce timer run on the main
// queue, so the host must service it (an AppKit run loop, `RunLoop.main`, or
// `dispatchMain`). All four family consumers reload on the main actor.
//
// Known limits, none of which the four copies handled either:
//   * A save that leaves the file empty for longer than `emptyGrace` is
//     delivered twice, the first time with the empty file.
//   * A symlink in a PARENT component (`~/.config/<app>` -> a dotfiles
//     directory) is followed when the watch is armed, but retargeting that
//     directory link is not noticed until the next event on the file.
//   * Renaming a directory ABOVE the watched one (`~/.config` itself) raises
//     no event on anything watched.

import Foundation

@MainActor
public final class FileWatcher {
    /// The watched path. A relative path given to `init` is resolved against
    /// the current directory once, at init.
    public nonisolated let path: String
    /// How long the events must stay quiet before `onChange` runs. A file that
    /// has just become empty is held back longer, for up to 3 seconds, in case
    /// a save has truncated it and not written it yet.
    public nonisolated let debounce: Duration
    /// `true` between `start()` and `stop()`.
    public private(set) var isRunning = false

    private let onChange: @MainActor () -> Void
    private let trace: (@MainActor (String) -> Void)?
    private let delay: DispatchTimeInterval

    // `nonisolated(unsafe)`: read in the nonisolated `deinit` to cancel the
    // sources; the owner is gone by then, so there is no concurrent access.
    nonisolated(unsafe) private var file: Watch?
    nonisolated(unsafe) private var anchors: [String: Watch] = [:]
    /// What the path resolved to when last looked at — the file itself, or
    /// nil while it is missing. Kept even when the file could not be opened,
    /// so an unopenable file is not reported as changed on every event.
    private var fileNode: Node?
    private var nextSerial = 0
    /// A change was seen and `onChange` has not run for it yet.
    private var pending = false
    /// The file's size when the app last had reason to read it: at `start()`
    /// and at each `onChange`. nil while the file is missing.
    private var knownSize: Int64?
    /// When the wait for an empty file's content ends; nil when not waiting.
    private var graceEnd: DispatchTime?
    /// Bumped on every (re)scheduled delivery and on `stop()`; a timer that
    /// fires with an older value is stale and does nothing.
    private var deliveryToken = 0

    /// How long an empty file is held back. Twice the 1.4 s measured between
    /// the truncate and the write of one save, rounded up. Every event during
    /// the wait keeps the same end, so a file that stays empty is delivered.
    static let emptyGrace: DispatchTimeInterval = .seconds(3)

    /// - Parameters:
    ///   - path: the file to watch. It may be missing, and so may its parent
    ///     directories.
    ///   - debounce: the quiet time before `onChange` runs. Must not be negative.
    ///   - trace: optional; receives one line per state transition (the file
    ///     appeared / was removed / was replaced, a path that could not be
    ///     opened, an empty file held back). Route it to the app's `Log`.
    ///   - onChange: runs on the main actor after a change has settled.
    public init(path: String,
                debounce: Duration = .milliseconds(150),
                trace: (@MainActor (String) -> Void)? = nil,
                onChange: @escaping @MainActor () -> Void) {
        precondition(debounce >= .zero, "FileWatcher: debounce must not be negative")
        self.path = path.hasPrefix("/")
            ? path
            : (FileManager.default.currentDirectoryPath as NSString).appendingPathComponent(path)
        self.debounce = debounce
        self.trace = trace
        self.onChange = onChange
        let parts = debounce.components
        let nanoseconds = Double(parts.seconds) * 1e9 + Double(parts.attoseconds) / 1e9
        // Clamped so an absurd value cannot trap in the Int conversion.
        self.delay = .nanoseconds(Int(min(nanoseconds, Double(Int.max / 2))))
    }

    deinit {
        file?.source.cancel()
        for watch in anchors.values { watch.source.cancel() }
    }

    /// Starts watching. The file's state right now is the baseline: only
    /// changes after this call reach `onChange`. Does nothing when running.
    public func start() {
        guard !isRunning else { return }
        isRunning = true
        _ = resync()
        knownSize = fileNode?.size
        if fileNode != nil {
            trace?("watching \(path)")
        } else {
            trace?("waiting for \(path) (watching \(anchors.keys.sorted().joined(separator: ", ")))")
        }
    }

    /// Stops watching and drops a change that has not been delivered yet.
    /// The sources' descriptors are closed. Does nothing when stopped.
    /// Releasing the watcher stops it too.
    public func stop() {
        guard isRunning else { return }
        isRunning = false
        file?.source.cancel()
        file = nil
        for watch in anchors.values { watch.source.cancel() }
        anchors = [:]
        fileNode = nil
        pending = false
        knownSize = nil
        graceEnd = nil
        deliveryToken &+= 1
    }

    // MARK: - events

    private func sourceFired(serial: Int, isFile: Bool) {
        guard isRunning, isCurrent(serial) else { return }
        let transition = resync()
        if let transition { trace?("\(path) \(transition.rawValue)") }
        // Any event on the file itself is a change; on a directory, only a
        // change of what the path resolves to is.
        if isFile || transition != nil { markChanged() }
    }

    /// The kernel registers a source a moment after it is resumed. Anything
    /// that happened in between raised no event, so look again now.
    private func sourceRegistered(serial: Int, isFile: Bool, fd: Int32) {
        guard isRunning, isCurrent(serial) else { return }
        var changed = false
        if isFile, let watch = file, watch.serial == serial, Node(fd: fd) != watch.node {
            changed = true
        }
        if let transition = resync() {
            trace?("\(path) \(transition.rawValue)")
            changed = true
        }
        if changed { markChanged() }
    }

    private func markChanged() {
        pending = true
        scheduleDelivery(at: .now() + delay)
    }

    private func scheduleDelivery(at deadline: DispatchTime) {
        deliveryToken &+= 1
        let token = deliveryToken
        DispatchQueue.main.asyncAfter(deadline: deadline) { [weak self] in
            MainActor.assumeIsolated { self?.deliveryDue(token) }
        }
    }

    private func deliveryDue(_ token: Int) {
        guard isRunning, pending, token == deliveryToken else { return }
        let size = Node(path: path)?.size
        if size == 0, knownSize != 0 {
            if graceEnd == nil {
                graceEnd = .now() + Self.emptyGrace
                trace?("\(path) is empty; waiting for its content")
            }
            if let end = graceEnd, .now() < end { return scheduleDelivery(at: end) }
        }
        graceEnd = nil
        knownSize = size
        pending = false
        onChange()
    }

    private func isCurrent(_ serial: Int) -> Bool {
        file?.serial == serial || anchors.values.contains { $0.serial == serial }
    }

    // MARK: - arming

    private enum Transition: String { case appeared, removed, replaced }

    /// Brings the armed sources in line with the disk. Returns how the file
    /// at the path changed, or nil when it is the same file as before.
    private func resync() -> Transition? {
        syncAnchors()

        let before = fileNode
        var now = Node(path: path)
        if Node.isSameObject(now, before) { return nil }
        file?.source.cancel()
        file = nil
        if now != nil {
            switch arm(path, isFile: true) {
            case .armed(let watch):
                file = watch
                now = watch.node
            case .missing:
                now = nil   // gone again before it could be opened
            case .failed:
                break       // there but unopenable: keep its stat, watch the directory
            }
        }
        fileNode = now
        if Node.isSameObject(now, before) { return nil }
        switch (before, now) {
        case (nil, _): return .appeared
        case (_, nil): return .removed
        default: return .replaced
        }
    }

    /// Watches the deepest existing directory above the path and above each
    /// hop of its symlink chain. A directory that vanishes between `stat` and
    /// `open` sends the search one level up, so the watch is never left with
    /// a hole above the path.
    private func syncAnchors() {
        for _ in 0..<Self.maxPasses {
            let wanted = Self.anchorDirectories(for: path)
            for (dir, watch) in anchors where wanted[dir]?.isSameObject(as: watch.node) != true {
                watch.source.cancel()
                anchors[dir] = nil
            }
            var vanished = false
            for dir in wanted.keys.sorted() where anchors[dir] == nil {
                switch arm(dir, isFile: false) {
                case .armed(let watch): anchors[dir] = watch
                case .missing: vanished = true
                case .failed: break
                }
            }
            if !vanished { return }
        }
    }

    /// Bounds the retry in `syncAnchors` and the symlink chain walk. A config
    /// file is one or two links deep; past this the chain is treated as a loop.
    private static let maxPasses = 8

    private enum Armed {
        case armed(Watch)
        /// Nothing at the path any more (ENOENT / ENOTDIR): not an error.
        case missing
        /// There, but it could not be opened; already traced.
        case failed
    }

    private func arm(_ target: String, isFile: Bool) -> Armed {
        let fd = open(target, O_EVTONLY | O_CLOEXEC)
        guard fd >= 0 else { return openFailed(target, errno) }
        guard let node = Node(fd: fd) else {
            let code = errno
            close(fd)
            return openFailed(target, code)
        }
        nextSerial &+= 1
        let serial = nextSerial
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: isFile
                ? [.write, .extend, .attrib, .delete, .rename, .revoke]
                : [.write, .link, .delete, .rename, .revoke],
            queue: .main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.sourceFired(serial: serial, isFile: isFile) }
        }
        source.setRegistrationHandler { [weak self] in
            MainActor.assumeIsolated { self?.sourceRegistered(serial: serial, isFile: isFile, fd: fd) }
        }
        source.setCancelHandler { close(fd) }
        source.resume()   // a new source is inactive; resume activates it
        return .armed(Watch(serial: serial, node: node, source: source))
    }

    private func openFailed(_ target: String, _ code: Int32) -> Armed {
        if code == ENOENT || code == ENOTDIR { return .missing }
        trace?("cannot watch \(target): \(String(cString: strerror(code))) (errno \(code))")
        return .failed
    }

    // MARK: - paths

    /// The deepest existing directory above `path`, and above every hop of
    /// its symlink chain, each with the `stat` it had when looked at.
    private static func anchorDirectories(for path: String) -> [String: Node] {
        var result: [String: Node] = [:]
        var hop = path
        for _ in 0..<maxPasses {
            if let anchor = deepestDirectory(above: hop) { result[anchor.path] = anchor.node }
            guard let dest = try? FileManager.default.destinationOfSymbolicLink(atPath: hop)
            else { break }
            if dest.hasPrefix("/") {
                hop = dest
            } else {
                // Resolve against the link's REAL directory: `..` in a link
                // that sits under a symlinked directory climbs from the target.
                let linkDir = (hop as NSString).deletingLastPathComponent
                hop = ((realPath(linkDir) ?? linkDir) as NSString).appendingPathComponent(dest)
            }
        }
        return result
    }

    private static func deepestDirectory(above path: String) -> (path: String, node: Node)? {
        var dir = (path as NSString).deletingLastPathComponent
        while true {
            if let node = Node(path: dir), node.isDirectory { return (dir, node) }
            let up = (dir as NSString).deletingLastPathComponent
            if up == dir || up.isEmpty { return nil }
            dir = up
        }
    }

    private static func realPath(_ path: String) -> String? {
        guard let resolved = realpath(path, nil) else { return nil }
        defer { free(resolved) }
        return String(cString: resolved)
    }
}

/// One armed source and the file it was opened on.
private final class Watch {
    let serial: Int
    let node: Node
    let source: any DispatchSourceFileSystemObject

    init(serial: Int, node: Node, source: any DispatchSourceFileSystemObject) {
        self.serial = serial
        self.node = node
        self.source = source
    }
}

/// The parts of a `stat` that say WHICH file is at a path (device + inode)
/// and whether it changed (size, modification and status-change times).
private struct Node: Equatable {
    let device: Int64
    let inode: UInt64
    let isDirectory: Bool
    let size: Int64
    let modified: Int64
    let statusChanged: Int64

    init(_ st: stat) {
        device = Int64(st.st_dev)
        inode = UInt64(st.st_ino)
        isDirectory = (st.st_mode & S_IFMT) == S_IFDIR
        size = Int64(st.st_size)
        modified = Int64(st.st_mtimespec.tv_sec) * 1_000_000_000 + Int64(st.st_mtimespec.tv_nsec)
        statusChanged = Int64(st.st_ctimespec.tv_sec) * 1_000_000_000 + Int64(st.st_ctimespec.tv_nsec)
    }

    /// `stat(2)`, following symlinks; nil when nothing is there.
    init?(path: String) {
        var st = stat()
        guard stat(path, &st) == 0 else { return nil }
        self.init(st)
    }

    init?(fd: Int32) {
        var st = stat()
        guard fstat(fd, &st) == 0 else { return nil }
        self.init(st)
    }

    func isSameObject(as other: Node?) -> Bool {
        guard let other else { return false }
        return device == other.device && inode == other.inode
    }

    static func isSameObject(_ a: Node?, _ b: Node?) -> Bool {
        switch (a, b) {
        case (nil, nil): return true
        case let (a?, b): return a.isSameObject(as: b)
        default: return false
        }
    }
}
