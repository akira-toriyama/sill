# DaemonKit — the link between a daemon and its own CLI

`DaemonKit` is the module that answers three questions for the daemon apps
(facet, perch, wand, chord): is the daemon running, how does a command reach it,
and what is it doing. It also signs an installed app and restarts its daemon
([Signing the installed app](#signing-the-installed-app)). Its one type is
`DaemonLink`. The mechanism and every guarantee are written once, in the header of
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

Every verb that needs the daemon declares `needsDaemon: true` in the app's
CLIKit grammar, which is what lists exit 3 in help
([clikit.md](clikit.md#declaring-a-grammar)), and calls the link from its handler:

```swift
CLIKit.Verb("--reload", "re-read config.toml", needsDaemon: true, run: reload)

static func reload(_: CLIKit.Invocation) -> CLIKit.Outcome {
    link.send(ControlCommand.reload.rawValue)
}

// A verb and its modifier in one post (perch: the mode, and the theme it opens with).
static func overlay(_ mode: ControlCommand, _ inv: CLIKit.Invocation) -> CLIKit.Outcome {
    link.send(mode.rawValue, userInfo: inv.value("--theme").map { ["theme": $0] })
}

static func show(_: CLIKit.Invocation) -> CLIKit.Outcome { link.showStatus() }
```

**Post once per command**, and put what goes with the command in `userInfo`. The
client exits right after it posts, and a second post often does not arrive: when
perch posted the theme and then the mode, the mode opened in 12 of 20 runs
(2026-12-22, [perch#230](https://github.com/akira-toriyama/perch/pull/230)).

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

The check is the handler's and not `CLIKit.dispatch`'s, because only the handler
knows when to make it: wand's `tome --open` and chord's `query --recent-fires`
judge their values first, so a bad value is exit 2 with or without a daemon, and
chord's `daemon --reload --dry-run` needs no daemon.

## Signing the installed app

`resign` is the whole of `<app> daemon --resign`: it signs the installed bundle
with the user's own identity and restarts the daemon.

macOS (TCC) ties the Accessibility grant to the identity that signed the app. The
Homebrew formulas sign ad-hoc, because an install cannot reach the login keychain
([homebrew-tap#41](https://github.com/akira-toriyama/homebrew-tap/pull/41)), and
an ad-hoc signature is a new identity every time, so an upgrade loses the grant.
The user creates a self-signed identity once, with the `setup-signing-cert.sh`
that the formula ships, and runs `daemon --resign` after every install and
upgrade.

```swift
CLIKit.Verb("--resign", "sign the installed app with your own identity, then restart it", run: resign)

static func resign(_: CLIKit.Invocation) -> CLIKit.Outcome {
    link.resign(bundle: "Facet.app", identity: "facet Local Signing")
}
```

| app | `bundle` | `identity` | `otherAgents` |
|---|---|---|---|
| facet | `Facet.app` | `facet Local Signing` | none |
| wand | `Wand.app` | `wand Local Signing` | none |
| chord | `Chord.app` | `chord-dev` | `com.chord.chord`, the label that its `scripts/install-launchagent.sh` installs |

- `identity` is the full name, equal to `SIGNING_CN` in the app's `app.vars`,
  which is where `setup-signing-cert.sh` reads it. Nothing checks that the two
  are equal.
- The app is looked for in Homebrew's Cellar (the newest version), then in
  `/Applications`, then in `~/Applications`. Only the first one found is signed.
- The restart is `brew services restart <app>`, then `launchctl kickstart -k` on
  `homebrew.mxcl.<app>` and on each of `otherAgents`, until one succeeds.
- Exit 0 means that the app is signed. A daemon that could not be restarted does
  not change that; stderr says it. Exit 1 means that the app was not signed: no
  app, no identity, or codesign failed. Exit 3 keeps its one meaning, "no daemon
  is running", and this verb needs no daemon, so do not declare `needsDaemon`.

## Moving an app onto it

Delete, per app, and call the link instead:

| app | delete | becomes |
|---|---|---|
| perch | `enum DaemonLink` in PerchCLI.swift (`post`, `isServerRunning`), `noDaemon`, the hand-written `showStatus`, `writeStatus`'s `try? text.write(toFile: statusPath …)`, `installControlObserver`'s DNC block, `controlNotificationName` / `statusPath` as standalone constants | `link.send`, `link.showStatus()`, `link.writeStatus`, `link.observe`, `link.doctorCheck()` in Doctor.swift |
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
- **The lock lives in /tmp, next to the log and the status file.** A lock file
  is never written to after the claim, so any age-based /tmp cleaner would pick
  it, and an `rm` can always happen. Older macOS ran `periodic`'s
  `110.clean-tmps` (files untouched for 3 days); the macOS 26.5 capsule guest
  has neither `/etc/defaults/periodic.conf` nor `/etc/periodic/daily`, and
  whether 26 cleans /tmp other than at boot is unverified. The claim watches
  its file (kqueue: delete, rename, revoke) and locks a new one at the path at
  once, so a removal never leaves a running daemon invisible.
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
second process.

The cross-process behaviour was measured on 2026-12-15 in a fresh capsule VM
(macOS 26.5), with `linkd`: a throwaway daemon/client built from this module at
the commit of sill#249 by a one-off capsule profile (bare `linkd` claims, then
counts `ping` commands into its status; `linkd ping`, `show`, `probe` are the
client). The daemon was started through a symlink (`/tmp/capsule-bin/linkd` →
`Linkd.app/Contents/MacOS/linkd`; the guest's `/opt/homebrew/bin` was not
writable), the shape of t-han2. All 19 checks passed:

| # | what | result |
|---|---|---|
| S1 | daemon started through the symlink (`ps`: `675 /tmp/capsule-bin/linkd`) | `probe` from the symlink and from the bundle path: `running pid=675` |
| S2 | control: the apps' `pgrep -f` copy, same daemon | `not running` — the t-han2 miss |
| S3 | `ping` from the symlink, then from the bundle path | exit 0 each; the daemon counted `pings=1`, `pings=2` |
| S4 | a second daemon from the bundle path | exit 1, `linkd: another daemon is already running (pid 675, lock /tmp/linkd.lock)`; the first still alive |
| S5 | `rm /tmp/linkd.lock` under the daemon | re-created holding pid 675 within 1 s; `ping` exit 0 (`pings=3`); a second daemon still exit 1; trace `/tmp/linkd.lock was removed or replaced; locked a new one (pid 675)` |
| S6 | the daemon spawns `/bin/sleep` (posix_spawn, no close-on-exec default), then `kill -9` | the child outlives it holding no `linkd.lock` (`lsof`: 0 lines); `probe`: `not running`; `ping` exit 3 with the family message; `show` exit 3 though the stale status file is there |
| S7 | a new daemon while the orphaned child lives, then `kill` (TERM) | starts; after TERM `probe`: `not running` |

`resign` was measured on 2026-12-24 in a fresh capsule VM (macOS 26.5), with
`resignd`: a throwaway daemon built from this module, whose `daemon --resign`
passes `Resignd.app`, `resignd Local Signing` and the agent `com.resignd`. The
identities were made as `setup-signing-cert.sh` makes them.

| # | what | result |
|---|---|---|
| R1 | no `Resignd.app` anywhere | exit 1, and the message says how to install it |
| R2 | the app signed ad-hoc, no identity | exit 1; the signature is still ad-hoc |
| R3 | the only identity is `resignd Local Signing 2` | exit 1; the signature is still ad-hoc |
| R4 | control for R3, without `resign`: `security find-certificate -c "resignd Local Signing"`, then `codesign --sign "resignd Local Signing"` | exit 0 each; the app's `Authority` is `resignd Local Signing 2` |
| R5 | both identities, no LaunchAgent | exit 0, `Authority=resignd Local Signing`; stderr says that the daemon could not be restarted |
| R6 | the daemon runs under the LaunchAgent `com.resignd` | exit 0 through `launchctl kickstart`; the daemon's pid goes from 707 to 759 |
| R7 | the login keychain is locked | `security find-identity` still lists both names |
| R8 | two identities named `resignd Local Signing` | exit 1; codesign prints `ambiguous`, and the signature stays as it was |

The guest has no Homebrew, so the restart through `brew services` is not measured.
The unit tests (`Tests/DaemonKitTests/ResignTests.swift`) check the command that
it runs.
