# DaemonKit — the link between a daemon and its own CLI

`DaemonKit` is the module that answers three questions for the daemon apps
(facet, perch, wand, chord): is the daemon running, how does a command reach it,
and what is it doing. Its one type is `DaemonLink`. The mechanism and every
guarantee are written once, in the header of
[`Sources/DaemonKit/DaemonLink.swift`](../Sources/DaemonKit/DaemonLink.swift);
this page is the guide: how to declare the link, what each half calls, and how
each app moves onto it.

## Why it exists

facet, perch and wand each carried the same liveness check: `pgrep -f` with the
patterns `/Contents/MacOS/<app>` and `\.build/.*/<app>`. It looked at command
lines, so a daemon started through Homebrew's symlink (`/opt/homebrew/bin/facet`)
did not match, and every client command said "not running" and was dropped
(projects t-han2, measured in a VM). When `pgrep` could not be spawned, the check
answered "running". chord waited for its status file's mtime to move instead,
which told "a daemon is there" and "it acted" apart from nothing.

## The mechanism, in one paragraph

The daemon holds `/tmp/<app>.lock` with `flock(LOCK_EX)` for its whole life; the
kernel drops the lock when the process ends, however it ends. A client opens the
file and asks for a shared lock without waiting: refused means a daemon runs.
The answer does not depend on how either process was started, no child process
is spawned, and an error is reported, never guessed. A second daemon's claim is
refused. The lock file is watched, and re-created at once if something removes
it.

## Declaring the link

One constant per app, used by both halves:

```swift
import DaemonKit

extension PerchApp {
    static let link = DaemonLink(app: "perch", controlName: "com.perch.app.control")
}
```

The DNC name and the status path are FROZEN wire: pass today's strings, so an old
CLI keeps driving a new daemon and back.

| app | `controlName` | `statusPath` | `lockPath` |
|---|---|---|---|
| perch | `com.perch.app.control` | default (`/tmp/perch.status`) | default (`/tmp/perch.lock`) |
| wand | `com.wand.app.control` | default (`/tmp/wand.status`) | default |
| facet | `com.facet.app.control` | `/tmp/facet-status.json` | default |
| chord | `com.chord.app.control` | default (`/tmp/chord.status`) | default |

## The daemon's half

```swift
@MainActor
static func runServer() -> Never {
    do {
        try link.claim(trace: { log.line("daemon-link: \($0)") })
    } catch {
        log.line("perch: \(error)")
        FileHandle.standardError.write(Data("perch: \(error)\n".utf8))
        exit(1)
    }
    // … install taps, hotkeys, the config watcher …
    link.observe { message in controller.handleControl(message) }
    try? link.writeStatus(statusText)
    app.run()
}
```

- `claim` comes FIRST, before anything a second daemon would fight over. It
  refuses with `ClaimError.alreadyRunning(pid:path:)` — `another daemon is
  already running (pid 4954, lock /tmp/perch.lock)` — or `.lockFile` when the
  file cannot be opened or locked. Exit 1 on either: the daemon did not start.
  Under launchd, `KeepAlive = { SuccessfulExit = true }` (chord's formula)
  leaves a refused daemon down; a plain `keep_alive true` (wand's formula)
  relaunches it every 10 s until the other daemon exits, and the log says why
  each time.
- `observe` runs the handler on the main actor for each command. The handler
  gets a `DaemonLink.Message`: the command string, plus the `userInfo` values
  that are strings (`strings`) and numbers (`numbers`) — wand's
  `tome --open` sends `items`, `x`, `y`, `selection`, `title` that way.
- `writeStatus` replaces the status file atomically. What it says is the app's.

## The client's half

Every verb that needs the daemon:

```swift
static func reload(_: CLIKit.Invocation) -> CLIKit.Outcome {
    link.send(ControlCommand.reload.rawValue)
}

// More than one post after one check (perch: the theme, then the mode).
static func overlay(_ mode: ControlCommand?, _ inv: CLIKit.Invocation) -> CLIKit.Outcome {
    if let refused = link.requireRunning() { return refused }
    if let name = inv.value("--theme") { link.post(ControlCommand.theme(name)) }
    if let mode { link.post(mode.rawValue) }
    return .ok()
}

static func show(_: CLIKit.Invocation) -> CLIKit.Outcome { link.showStatus() }
```

| call | returns |
|---|---|
| `requireRunning()` | nil when a daemon runs; otherwise exit 3 and a message (below) |
| `send(_:userInfo:)` | `requireRunning`, then `post`, then exit 0 |
| `post(_:userInfo:)` | nothing: the DNC post alone, no check |
| `showStatus()` | `daemon --show`: the status file verbatim, or exit 3 with no daemon — the file outlives the daemon and would describe a dead one |
| `doctorCheck(label:)` | the `config --doctor` line: `info` running (pid N) / not running, `fail` when the lock cannot be read |
| `probe()` | `.running(pid:)` / `.notRunning`, or throws `LockFileError` |
| `readStatus()` | the status file's text or nil, unchecked |

The two exit-3 messages, the same for every app:

```
perch: no daemon running — start it with `perch` (or `PERCH_DEBUG=1 perch`) first
perch: cannot tell whether a daemon is running — /tmp/perch.lock: open: Permission denied
```

A verb that must NOT run beside the daemon (wand `cast --record`, which would
fight it for the event tap) asks `probe()` and refuses on `.running`.

`requireRunning` has the shape `() -> CLIKit.Outcome?` on purpose: when CLIKit
learns which verbs need the daemon (projects t-yp4v), a grammar can take it as
that precondition unchanged.

## Moving an app onto it

Delete, per app, and call the link instead:

| app | delete | becomes |
|---|---|---|
| perch | `enum DaemonLink` in PerchCLI.swift (`post`, `isServerRunning`), `noDaemon`, the hand-written `showStatus`, `writeStatus`'s `try? text.write(toFile: statusPath …)`, `installControlObserver`'s DNC block, `controlNotificationName` / `statusPath` as standalone constants | `link.send` / `requireRunning` + `post`, `link.showStatus()`, `link.writeStatus`, `link.observe`, `link.doctorCheck()` in Doctor.swift |
| wand | `isServerRunning` and `runClient` (Commands+Tome.swift), `runShow` (Commands+Diagnostics.swift), the daemon line of `doctor`, `installCLIControl`'s DNC block and its userInfo unpacking | the same calls; `tome --open` posts its userInfo through `send`, and the daemon reads `message.strings` / `message.numbers` |
| facet | `isServerRunning` and `requireServerAlive` (Main.swift), `postControl` (FacetApp+Client.swift), the DNC block in Controller+CLIDispatch.swift | `requireRunning` + `post`; `facet query` reads `/tmp/facet-status.json` only after `probe` says running; FacetApp+Rescue's "server is running" note asks `probe` |
| chord | `Control.postAndWait`'s use as a liveness check, the doctor's socket-as-liveness line | `requireRunning` + `post`, `doctorCheck()`. See below |

Each app also claims the lock at the top of its daemon path, and the formula's
`brew services` and stop.sh need nothing new: stop.sh waits for the process to
exit, and the exit drops the lock.

### chord

chord's wire differs from the other three: it posts the COMMAND as the
notification name (`chord.reload`) with `com.chord.app.control` as the object.
`post` and `observe` use one name and the command as the object, so adopting
them changes chord's wire. A CLI from the new release talking to a daemon from
the old one (an upgrade before the daemon restarts) is then a silent no-op; the
release notes should say "restart the daemon". `postAndWait`'s ack goes with
it: liveness, its real job, is now exact. chord's query socket stays — it is a
reply channel, which DaemonKit does not offer.

## Decisions

- **No acknowledgement.** A post stays fire-and-forget, as in every copy.
  chord's ack mostly stood in for liveness; a real ack needs a reply channel,
  and no second app asked for one. Add it when one does.
- **The lock lives in /tmp, next to the log and the status file.** macOS's
  daily `periodic` clean-up removes /tmp files untouched for 3 days, and a lock
  file is never written to after the claim. The claim watches its file (kqueue:
  delete, rename, revoke) and locks a new one at the path at once, so neither
  the clean-up nor an `rm` leaves a running daemon invisible.
- **The descriptor is close-on-exec.** wand and chord run shell actions; a child
  that inherited the lock would keep the daemon "running" after it died, and
  block its restart.
- **Symlinks and non-regular files at the lock path are errors.** A link planted
  in /tmp cannot make `claim` truncate the file it points at, and a FIFO cannot
  hang a client.
- **One user.** The /tmp files are shared by every account on the Mac. A second
  user's daemon cannot open the first user's lock file and exits 1 with the
  reason; the family's log and status files had the same limit already.

## Measured

The unit tests (`Tests/DaemonKitTests`) cover the lock, the refusals, the
repair and the outcomes, with a second open file description standing in for a
second process. The cross-process behaviour was measured in a capsule VM with a
throwaway daemon/client built from this module — see the result recorded on
projects t-wwjv.
