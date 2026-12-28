# CLIKit — the family's one command-line grammar

`CLIKit` is the pure module (Foundation only) that owns the command line of the
daemon apps (chord, perch, wand, facet and halo) and of a tool with one action
(glance). An app declares its command line once, as a `CLIKit.Grammar`, and CLIKit
derives from that one table how argv resolves, which handler runs, what help
prints, and how the process exits.

The rules themselves, and the order in which they are checked, are written once
in the header of [`Sources/CLIKit/CLIKit.swift`](../Sources/CLIKit/CLIKit.swift).
This page is the guide: how to declare a grammar, what help looks like, and how
to move an app to a new major.

## The shape

```
<tool>                                    bare: the app runs its daemon
<tool> <domain> --<verb> [VALUE …] [--<modifier> [VALUE …] …]
<tool> [<domain>] --help | -h             help for the tool, or for one domain
<tool> --version | -V                     the version
```

A tool with one action has no domain. Bare `<tool>` is the action, and every flag
modifies it:

```
<tool> [--<modifier> [VALUE …] …]         run the action
<tool> --help | -h                        help
<tool> --version | -V                     the version
```

Either shape may be empty, and then `--help` and `--version` are the whole command
line ([A grammar with no command](#a-grammar-with-no-command)).

## Declaring a grammar

```swift
import CLIKit

enum PerchCLI {
    static func grammar(version: String) -> CLIKit.Grammar { CLIKit.Grammar(
        tool: "perch", version: version,
        summary: "keyboard-driven UI navigator for macOS",
        bare: "run as agent (waits for the hotkey)",
        domains: [
            CLIKit.Domain("overlay", "hint / mode entry (needs a running daemon)", verbs: [
                CLIKit.Verb("--activate", "show the hint overlay now", modifiers: ["--theme"],
                            needsDaemon: true, run: activate),
                CLIKit.Verb("--grid", "coordinate grid", modifiers: ["--theme"],
                            needsDaemon: true, run: grid),
            ], modifiers: [
                CLIKit.Modifier("--theme", .takes("NAME"), "live theme override ('' clears it)",
                                needsDaemon: true, standalone: applyTheme),
            ]),
            CLIKit.Domain("config", "settings (no daemon required)", verbs: [
                CLIKit.Verb("--doctor", "health check", modifiers: ["--json"], run: doctor),
            ], modifiers: [
                CLIKit.Modifier("--json", "print the report as JSON"),
            ]),
        ],
        exitCodes: [1: "a diagnostic check failed"],
        footer: """
        CONFIG
          ~/.config/perch/config.toml is the single source of truth.
        """) }

    @MainActor static func activate(_ inv: CLIKit.Invocation) -> CLIKit.Outcome { … }
}

@main enum PerchApp {
    @MainActor static func main() {
        let argv = Array(CommandLine.arguments.dropFirst())
        // `version` is what the bundle's Info.plist says.
        if let outcome = CLIKit.dispatch(argv, PerchCLI.grammar(version: version)) {
            CLIKit.finish(outcome)
        }
        runServer()
    }
}
```

- A **verb** is the action; a domain takes exactly one. Its handler gets the
  `Invocation` (`inv.value("--theme")`, `inv.values("--at")`, `inv.has("--json")`)
  and returns an `Outcome`.
- A **modifier** applies only to the verbs that list it, in `modifiers:` (optional)
  or `requires:` (needed). A modifier no verb lists is a grammar error.
- A **standalone** modifier (`standalone: handler`) may also be given alone, in
  place of a verb, and then runs that handler — perch's `overlay --theme NAME`.
- **`needsDaemon: true`** declares that the command exits 3 when no daemon runs.
  It goes on a verb, and on a standalone modifier for when it is given alone.
  The handler makes the check, with DaemonKit's `requireRunning`, `send` or
  `showStatus` ([daemon-link.md](daemon-link.md)), once it has judged its values.
  The declaration is what lists 3 in help ([Exit codes](#exit-codes)).
- An **arity** names its values: `.flag`, `.takes("NAME")`, `.takes("X", "Y")`,
  `.takes("PATTERN", optional: "APP")`. The labels are what help prints, so a
  flag's arity and its help cannot disagree.
- `Grammar.init` crashes, listing every problem, when the table contradicts
  itself (a name declared twice, a modifier no verb lists, a malformed flag …):
  a broken grammar is a programming error, and any test that calls `resolve` or
  `dispatch` finds it. `GrammarTests` pins each problem.

## Declaring a grammar without domains

Give `Grammar` its `modifiers` and one `run` handler in place of `domains`:

```swift
enum GlanceCLI {
    static func grammar(version: String) -> CLIKit.Grammar { CLIKit.Grammar(
        tool: "glance", version: version,
        summary: "display stdin in a non-activating macOS popover",
        bare: "show stdin in a panel",
        modifiers: [
            CLIKit.Modifier("--title", .takes("TEXT"), "window title"),
            CLIKit.Modifier("--at", .takes("X", "Y"), "the panel's top-left"),
            CLIKit.Modifier("--markdown", "render stdin as Markdown"),
            CLIKit.Modifier("--hud", "borderless rounded-corner mode"),
            CLIKit.Modifier("--sticky", "only the close button dismisses the panel"),
        ],
        run: show) }

    @MainActor static func show(_ inv: CLIKit.Invocation) -> CLIKit.Outcome {
        if inv.has("--sticky"), inv.has("--hud") {
            return .fail(CLIKit.ExitCode.usage,
                         "glance: --sticky needs a close button, and --hud has none. See `glance --help`.")
        }
        …
    }
}
```

- **The handler runs for every argv that resolves, the bare one included**, so
  `dispatch` never returns nil. `main` keeps the same
  `if let outcome = CLIKit.dispatch(argv, grammar) { CLIKit.finish(outcome) }`.
- **`inv.domain` and `inv.verb` are empty.** So is the `domain` of every
  `UsageError`, and the message leaves the domain out:
  ``glance: '--at' needs 2 values (X Y), got 1. See `glance --help`.``
- **`--help` and `--version` answer wherever a flag belongs**, as `--help` does after
  a domain: `glance --markdown --help` prints help.
- **Help has one FLAGS block** where the domains would be
  (`HelpTests.testHelpWithoutDomains`).
- **A pair of flags that contradict each other is the handler's to refuse**, as
  `--sticky` with `--hud` is above. Return exit 2 with one line that ends by
  pointing at help, like CLIKit's own usage errors.
- A modifier here cannot be `standalone` or declare `needsDaemon`: there is no verb
  to stand in for, and no daemon.

## A grammar with no command

An app that so far only runs declares `domains: []`:

```swift
CLIKit.Grammar(tool: "myapp", version: version, summary: "an empty app",
               bare: "run the app", domains: [])
```

- **A bare argv is nil from `dispatch`**, as in every app that runs a daemon, and
  `main` is the same.
- **`--help` and `--version` answer; every other argument is a usage error**, exit 2:

  ```
  myapp: unknown flag '--foo'. See `myapp --help`.
  myapp: unexpected argument 'config'. See `myapp --help`.
  ```

- **Help lists only what exists**: no `<domain>` line in USAGE and no block for a
  domain (`HelpTests.testHelpOfAGrammarWithNoCommandOrNoFlag`).

A tool whose one action takes no flag declares `modifiers: []` with its `run`.
There, a bare argv runs the handler, and help has no FLAGS block.

`Grammar.init` accepts both, because `domains` and `modifiers` have no default: a
table that forgot its commands does not compile, and `[]` says there are none. A
domain with no verb is still a grammar error, since no argv could use it.

## What argv resolves to

`CLIKit.resolve(argv, grammar)` is pure and returns
`Result<Resolution, UsageError>`: `.bare`, `.help(domain:)`, `.version` or
`.run(Invocation)`. Test an app's routes with it — no handler runs.
`CLIKit.dispatch` does the same and acts on it: nil for bare, help or the
version as `.ok`, the handler's outcome, or a usage error as exit 2 with one
`<tool>: <reason>` line on stderr.

Every usage error names its cause and ends by pointing at the help that answers
it. Each wording below is pinned in `DispatchTests.testUsageErrorLines`:

```
chord: '--validate' needs a domain before it: `chord config --validate`. See `chord --help`.
chord: unknown flag '--valdate' (did you mean `chord config --validate`?). Domains: config daemon query. See `chord --help`.
chord: unknown domain 'confg' (did you mean 'config'?). Domains: config daemon query. See `chord --help`.
chord: unknown flag '--valdate' for `chord config` (did you mean '--validate'?). See `chord config --help`.
chord: '--reload' is given twice. See `chord daemon --help`.
chord: `chord config` takes one verb, got --validate --doctor. See `chord config --help`.
chord: '--include-dropped' has no effect with --validate. See `chord config --help`.
wand: `wand tome --open` needs --at X Y. See `wand tome --help`.
wand: '--at' needs 2 values (X Y), got 1. See `wand tome --help`.
```

Values are taken by arity, verbatim: `--at -100 50`, `--selection -rf`,
`--rename ''` and even `--rename --` reach the handler as written. A `-`-leading
token is judged "flag or value" only where a flag belongs (`ResolveTests.
testRequiredValuesAreTakenVerbatim`).

## Help

`CLIKit.help(grammar)` and `CLIKit.help(grammar, domain:)` render from the table.
`HelpTests.testWholeHelp` pins the layout on a grammar that uses every rule:

```
demo — a grammar that uses every layout rule

USAGE
  demo                                     run the daemon
  demo <domain> --<verb> [--<modifier> …]  a domain takes one verb
  demo <domain> --help, -h                 help for one domain
  demo --help, -h                          this help
  demo --version, -V                       print the version

panel — panels
  demo panel --open NAME --at X Y          open NAME
                                           (tree | grid)
    --edge SIDE                            dock edge
    --json                                 print JSON
  demo panel --close NAME                  close NAME
  …
  demo panel --theme NAME                  theme override
                                           (alone, or with any verb above)

EXIT CODES
  0   success
  2   usage error (stderr says why)
  3   daemon precondition: no daemon running
      also: --quit when the daemon will not stop
  4   the status file is malformed

CONFIG
  ~/.config/demo/config.toml
```

- Required modifiers sit on their verb's line; optional ones are indented under it.
- A standalone modifier has a line of its own that names the verbs it also
  modifies; when that is every verb, it is not repeated under each one.
- A summary may hold `\n`; the next line continues in the summary column. A left
  cell wider than 44 characters puts its summary on the next line.
- The app writes prose only where the table cannot: each summary, and the
  `footer` (CONFIG, DOCS, environment variables).

## Exit codes

| code | meaning | who |
|---|---|---|
| 0 | success | floor |
| 2 | usage error — `resolve` failed | floor; `dispatch` returns it |
| 3 | daemon precondition: no daemon running | floor, in a tool with a `needsDaemon` command; the app's handlers return it |
| 1, 4, … | the app's own (a failed check, malformed data …) | the app, through `Grammar.exitCodes` |

Every help lists 0 and 2. The whole help and each domain's list 3 when any command
of the tool declares `needsDaemon`, so halo, which has none, does not list it
(`HelpTests.testTheExitCodeFloor`). An app that gives a listed floor code in
`exitCodes` adds a second line under the floor's wording instead of replacing it —
wand's `3: "also: cast --record while a daemon is running"`. The constants are
`CLIKit.ExitCode.ok`, `.usage`, `.daemonNotRunning`.

In a debug build, `dispatch` stops with an assertion when a command exits 3, does
not declare `needsDaemon`, and the app gives 3 no text in `exitCodes`: help would
not list a code the tool returns
(`DispatchTests.testAnExit3TheTableDoesNotDeclareIsReported`). An app test that
dispatches each daemon verb with no daemon running therefore finds a missing
declaration.

## Outcome and the one exit site

A handler returns an `Outcome` instead of exiting: `.ok(text)` (stdout, exit 0),
`.fail(code, "<tool>: message")` (stderr, exit `code`), or `.code(n)` when the
handler already printed (a streaming watch). `CLIKit.finish(outcome)` writes it
and exits; the app calls it once, from `main`. Nothing else in CLIKit exits or
prints, so a test can dispatch any argv and read the outcome.

## DoctorReport

`config --doctor` builds a `CLIKit.DoctorReport` of checks — `.verdict(ok, label,
detail)` (pass or fail) and `.info(label, detail)` (never fails) — and returns
`report.outcome(json: inv.has("--json"))`: aligned text or pretty JSON with sorted
keys, exit 1 (`DoctorReport.failureExitCode`) when a check failed, else 0
(`DoctorReportTests`).

```
perch doctor
  ·  macOS          26.1
  ✓  Accessibility  granted
  ✗  Daemon         not running — start with `perch`
```

## What stays in the app

The vocabulary (domain, verb and modifier names, summaries), what a value means
(parse an integer, canonicalise a view name, clamp or refuse), any rule that
depends on a value (facet: `--edge` only with `--view rail`), the wire strings a
verb posts to the daemon, and each handler's own output. Talking to the daemon
(liveness, posting a command, reading its status file) is `DaemonKit`'s
([daemon-link.md](daemon-link.md)).

## Moving an app to v12

v12 lists exit 3 from a declaration, and gives a flag that no domain knows its own
error.

1. Add `needsDaemon: true` to each command that exits 3 when no daemon runs.
   Without it, the app's help does not list 3.

   | app | commands |
   |---|---|
   | chord | `daemon --reload`, `--show`, `--quit`, `--pause`, `--resume`, `--toggle`; every `query` verb |
   | wand | `daemon --reload`, `--show`, `--quit`; `tome --open` |
   | facet | every verb of `view`, `workspace`, `section`, `window`, `scratchpad` and `query`; `daemon --theme`, `--reload`, `--quit` |
   | halo | none; delete the `exitCodes` text that says halo never exits 3 |

   wand and facet give 3 a text of their own, so the assertion in `dispatch` does not
   find a missing declaration there: check their `--help` for `daemon precondition`.
2. Update each test that expects `needs a domain before it` for a flag no domain
   knows. The line is `unknown flag '--foo'`, and the error is
   `UsageError.unknownFlag`, whose `domain` is optional and nil there.

## Moving an app to v10

v10 is a major: the v9 tokenizer API is gone, not deprecated. Move each app in
one pull request, in this order.

1. Bump the sill pin to `.upToNextMinor(from: "10.0.0")`.
2. Write the grammar: one `Domain` per domain the app has, one `Verb` per verb
   with the handler it dispatched to, the modifiers it accepted, and the
   summaries from the hand-written help. Keep the help's prose that is not a
   verb line in `footer`.
3. Make each handler return an `Outcome` instead of exiting; replace `main`'s
   dispatch with `CLIKit.dispatch` + `CLIKit.finish`.
4. Delete what the grammar replaces: the hand-written help text, `parseOrDie`,
   `requireOneVerb` / `requireExactlyOneAction` / `dispatchDomain`, every
   `preconditionFailure("unreachable …")`, the app's own `die`, the per-domain
   `CLIKit.Spec` tables, and (chord) `SubcommandOutcome` / `applyOutcome`.
5. Add an app test that resolves each route (`CLIKit.resolve`) and dispatches the
   handlers that need no daemon. chord's `CLIDispatchTests` already has this
   shape.
6. Say in the app's release notes what a user sees change: `<domain> --help` is
   domain help (it was a usage error), a flag given twice is an error, a modifier
   a verb does not take is an error instead of being ignored, a mistyped domain
   gets a hint, and `--version` / `-V` work in every app.

| v9 | v10 |
|---|---|
| `CLIKit.parse(_:spec:)`, `CLIKit.Spec`, `Spec.defaultAliases`, `CLIKit.Flag` | the `Grammar` table; `CLIKit.resolve` / `CLIKit.dispatch` |
| `CLIKit.Invocation(flags:positionals:)`, `.names`, `.flag(_:)` | `CLIKit.Invocation(domain:verb:flags:)`; `has`, `value`, `values` stay |
| `CLIKit.ParseError`, `.usageMessage` | `CLIKit.UsageError`; `dispatch` writes the message |
| `Arity.value` · `.values(n)` · `.requiredThenOptional(n)` | `.takes("NAME")` · `.takes("X", "Y")` · `.takes("PATTERN", optional: "APP")` |
| `Arity.optional`, `Arity.variadic` | removed — no app used them |
| `allowsPositionals`, `positionals`, the `--` terminator | removed — no app used them; a bare word is `unexpectedArgument`, and `--` in value position is a value |
| custom `aliases` | removed — `-h` and `-V` are the only short forms (rule D7) |
| `CLIKit.die(tool, message, code:)`, `CLIKit.warn` | return `.fail(code, "<tool>: message")`; `CLIKit.finish` exits |
| `CLIKit.emitShow(human:json:asJSON:)` | return `.ok(asJSON ? json : human)` |
| `CLIKit.ExitCode` | unchanged |

Per app, from the survey (projects t-eyts):

- **chord** — closest already: its verb table, `dispatchDomain` and
  `SubcommandOutcome` are what CLIKit lifted. `config --doctor` moves to
  `DoctorReport`, which changes its output.
- **wand** — `tome --open` requires `--items` and `--at`; `tome --validate`
  requires `--items` and no longer takes `--at`, `--selection` or `--title`
  (they were silently ignored). Six `CLIKit.die` calls become outcomes.
- **facet** — the `ArgCursor` parsers go; every flag fits `.flag` or `.takes`.
  The top-level verbs (`--view`, `--theme`, `--quit`, …) need a domain, and bare
  `facet query` needs a verb. `Tests/CLIKitTests/AppGrammars.swift` shows one
  provisional placement; the one that facet chose is its `FacetApp+Grammar.swift`.

`Tests/CLIKitTests/AppGrammars.swift` holds the five apps' command lines as
grammars (a snapshot; its header has the dates), and
`ResolveTests.testEveryVerbOfEveryAppResolves` resolves every verb and modifier
of each: no app needs a rule CLIKit lacks.
