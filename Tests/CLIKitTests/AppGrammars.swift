// The CLIs of the family's five daemon apps, as CLIKit grammars — the fixture
// that shows sill's rules can carry each app's whole command line, so an app's
// adoption cannot break on a rule sill lacks.
//
// A SNAPSHOT, not a mirror: each table is the app's surface as read on
// 2026-12-15 (chord d90962b, perch 5ee1220, wand d684162, facet aa5930d, all
// pinned to sill 9.0.0) or 2026-12-22 (halo 4694c08; `needsDaemon` in the
// other four), written in this grammar. An app that later changes its
// surface does not have to update this file; a rule change in sill that breaks
// one of these tables does have to explain itself.
//
// facet is the one table that is not a transcription: facet's top-level verbs
// (`--view NAME`, `--theme NAME`, `--quit`, …) had no domain then, so they
// sit here under PROVISIONAL domains `view` and `daemon`, and bare `facet query`
// is `facet query --status`. The spelling that facet chose is in its
// `FacetApp+Grammar.swift`; what this table proves is that the shape fits.
//
// glance, the last table, is the one grammar without domains: its flags are the
// ones of glance 75d4e1a (2026-12-23). It is not in `apps`, whose tests walk
// domains.
//
// `noCommand` and `flagless`, below glance, are no app's: they are the two
// grammars whose whole command line is `--help` and `--version`.
//
// Every handler is `Fixture.echo`, which prints what it received, so a
// dispatch test can see which verb ran and with what.

import CLIKit

enum Fixture {

    /// `<domain> <verb>` then each flag in sorted order with its values in
    /// brackets: `tome --open --at[-1,2] --items[m.toml] --open[]`.
    static let echo: CLIKit.Handler = { inv in
        let flags = inv.flags.keys.sorted().map { "\($0)[\(inv.values($0).joined(separator: ","))]" }
        return .ok(([inv.domain, inv.verb].filter { !$0.isEmpty } + flags).joined(separator: " "))
    }

    static func verb(_ flag: String, _ summary: String,
                     modifiers: [String] = [], requires: [String] = []) -> CLIKit.Verb {
        CLIKit.Verb(flag, summary, modifiers: modifiers, requires: requires, run: echo)
    }

    static func verb(_ flag: String, _ arity: CLIKit.Arity, _ summary: String,
                     modifiers: [String] = [], requires: [String] = []) -> CLIKit.Verb {
        CLIKit.Verb(flag, arity, summary, modifiers: modifiers, requires: requires, run: echo)
    }

    /// A verb that needs the running daemon.
    static func client(_ flag: String, _ summary: String,
                       modifiers: [String] = [], requires: [String] = []) -> CLIKit.Verb {
        client(flag, .flag, summary, modifiers: modifiers, requires: requires)
    }

    static func client(_ flag: String, _ arity: CLIKit.Arity, _ summary: String,
                       modifiers: [String] = [], requires: [String] = []) -> CLIKit.Verb {
        CLIKit.Verb(flag, arity, summary, modifiers: modifiers, requires: requires,
                    needsDaemon: true, run: echo)
    }

    static func modifier(_ flag: String, _ summary: String) -> CLIKit.Modifier {
        CLIKit.Modifier(flag, summary)
    }

    static func modifier(_ flag: String, _ arity: CLIKit.Arity, _ summary: String,
                         needsDaemon: Bool = false, standalone: Bool = false) -> CLIKit.Modifier {
        CLIKit.Modifier(flag, arity, summary, needsDaemon: needsDaemon, standalone: standalone ? echo : nil)
    }

    // MARK: chord — config · daemon · query

    static let chord = CLIKit.Grammar(
        tool: "chord", version: "1.0.0",
        summary: "global keyboard + mouse hotkey daemon for macOS",
        bare: "run the daemon",
        domains: [
            CLIKit.Domain("config", "settings (no daemon required)", verbs: [
                verb("--validate", "parse config.toml; exit 0 on clean", modifiers: ["--strict", "--json"]),
                verb("--show", "the parsed config", modifiers: ["--json", "--include-dropped"]),
                verb("--doctor", "report Accessibility / config / daemon"),
                verb("--emit-schema", "config.toml JSON Schema for editors"),
                verb("--observe", "stream pressed keys live"),
            ], modifiers: [
                modifier("--strict", "warnings and drops fail with exit 1"),
                modifier("--json", "print a chord.bindings.v4 document"),
                modifier("--include-dropped", "also list dropped bindings"),
            ]),
            CLIKit.Domain("daemon", "lifecycle (needs a running daemon)", verbs: [
                client("--reload", "reload config", modifiers: ["--dry-run"]),
                client("--show", "print the last status line"),
                client("--quit", "stop the daemon"),
                client("--pause", "suspend all bindings"),
                client("--resume", "re-enable bindings"),
                client("--toggle", "flip paused and resumed"),
                verb("--watch", "live per-event trace"),
                verb("--resign", "re-sign Chord.app and restart"),
            ], modifiers: [
                modifier("--dry-run", "preview what --reload would change"),
            ]),
            CLIKit.Domain("query", "live daemon state as JSON (needs a running daemon)", verbs: [
                client("--status", "paused / ax-granted / uptime"),
                client("--vars", "current state-variable values"),
                client("--loaded-bindings", "binding / fallback / alias counts"),
                client("--recent-fires", "recently fired bindings", modifiers: ["--limit"]),
            ], modifiers: [
                modifier("--limit", .takes("N"), "cap to the N most recent"),
            ]),
        ],
        exitCodes: [1: "config --validate --strict tripped"])

    // MARK: perch — overlay · daemon · config · ax

    static let perchModes = ["--activate", "--scroll", "--search", "--regional", "--menu", "--windows",
                             "--emoji", "--grid", "--rgrid", "--nudge", "--drag", "--vision", "--cancel"]

    static let perch = CLIKit.Grammar(
        tool: "perch", version: "1.0.0",
        summary: "keyboard-driven UI navigator for macOS",
        bare: "run as agent (waits for the hotkey)",
        domains: [
            CLIKit.Domain("overlay", "hint / mode entry (needs a running daemon)",
                          verbs: perchModes.map { client($0, "enter \($0.dropFirst(2)) mode", modifiers: ["--theme"]) },
                          modifiers: [
                            modifier("--theme", .takes("NAME"), "live theme override ('' clears it)",
                                     needsDaemon: true, standalone: true),
                          ]),
            CLIKit.Domain("daemon", "lifecycle (needs a running daemon)", verbs: [
                client("--reload", "re-read config.toml"),
                client("--show", "print hotkey, alphabet, last event"),
                client("--quit", "stop the daemon"),
            ]),
            CLIKit.Domain("config", "settings (no daemon required)", verbs: [
                verb("--validate", "validate config.toml against the schema"),
                verb("--doctor", "health check"),
                verb("--emit-schema", "print the config.toml JSON Schema"),
            ]),
            CLIKit.Domain("ax", "accessibility diagnostics (no daemon required)", verbs: [
                verb("--dump", "AX elements perch would label"),
                verb("--tree", "the raw AX tree of the focused window"),
                verb("--regions", "what overlay --regional would label"),
            ]),
        ],
        exitCodes: [1: "a diagnostic check failed"])

    // MARK: wand — daemon · cast · tome · config

    static let wand = CLIKit.Grammar(
        tool: "wand", version: "1.0.0",
        summary: "global mouse-gesture daemon for macOS",
        bare: "run as agent (CGEventTap loop)",
        domains: [
            CLIKit.Domain("daemon", "lifecycle (needs a running daemon)", verbs: [
                client("--reload", "re-read config.toml"),
                client("--show", "rule count, trigger, last gestures"),
                client("--quit", "stop the daemon"),
                verb("--resign", "re-sign Wand.app and restart"),
            ]),
            CLIKit.Domain("cast", "stroke recognition", verbs: [
                verb("--test", .takes("PATTERN", optional: "APP"), "which rule would fire"),
                verb("--record", "draw a gesture, get a rule"),
            ]),
            CLIKit.Domain("tome", "menu rows", verbs: [
                client("--open", "pop the tome menu at a screen point",
                     modifiers: ["--selection", "--title"], requires: ["--items", "--at"]),
                verb("--validate", "validate a standalone items file", requires: ["--items"]),
            ], modifiers: [
                modifier("--items", .takes("PATH"), "the [[tome.cursor.item]] file"),
                modifier("--at", .takes("X", "Y"), "Cocoa screen point (Y-up; negatives OK)"),
                modifier("--selection", .takes("TEXT"), "exported as $WAND_SELECTION"),
                modifier("--title", .takes("TEXT"), "overrides $WAND_TARGET_TITLE"),
            ]),
            CLIKit.Domain("config", "settings", verbs: [
                verb("--validate", "validate config.toml against the schema"),
                verb("--doctor", "health check"),
                verb("--emit-schema", "print the config.toml JSON Schema"),
            ]),
        ],
        exitCodes: [1: "config --validate or --doctor found a problem",
                    3: "also: cast --record while a daemon is running"])

    // MARK: facet — view · daemon (provisional) · workspace · section · window · scratchpad · query · config

    static let facet = CLIKit.Grammar(
        tool: "facet", version: "1.0.0",
        summary: "Swift workspace + window manager for macOS",
        bare: "run the server",
        domains: [
            CLIKit.Domain("view", "panels (tree | grid | rail)", verbs: [
                client("--open", .takes("NAME"), "open NAME (idempotent)",
                     modifiers: ["--edge", "--loading", "--pos-x", "--pos-y", "--width", "--height"]),
                client("--hide", .takes("NAME"), "close NAME"),
                client("--toggle", .takes("NAME"), "toggle NAME"),
            ], modifiers: [
                modifier("--edge", .takes("SIDE"), "rail: dock against top|bottom|left|right"),
                modifier("--loading", .takes("MS"), "tree: loading skeleton, cleared after MS"),
                modifier("--pos-x", .takes("N"), "tree: left edge"),
                modifier("--pos-y", .takes("N"), "tree: top edge"),
                modifier("--width", .takes("N"), "tree: width"),
                modifier("--height", .takes("N"), "tree: height"),
            ]),
            CLIKit.Domain("daemon", "server controls", verbs: [
                client("--theme", .takes("NAME"), "session theme"),
                client("--reload", "re-read config.toml"),
                client("--quit", "stop the server"),
                verb("--resign", "re-sign Facet.app and restart"),
                verb("--rescue", "move stranded windows back on-screen"),
            ]),
            CLIKit.Domain("workspace", "the active workspace", verbs: [
                client("--focus", .takes("TARGET"), "switch (N | NAME | next | prev | recent)"),
                client("--layout", .takes("NAME"), "set the layout"),
                client("--retile", "re-apply the layout"),
                client("--balance", "reset master ratio / count"),
                client("--rotate", .takes("DEGREES"), "rotate the bsp tree"),
                client("--mirror", .takes("AXIS"), "flip the bsp tree"),
                client("--add", "append a workspace"),
                client("--remove", .takes("TARGET"), "remove a workspace (current | N)"),
                client("--rename", .takes("NAME"), "rename the active workspace"),
                client("--move", .takes("N"), "move it to position N"),
            ]),
            CLIKit.Domain("section", "a section by index or label", verbs: [
                client("--focus", .takes("TARGET"), "focus the section"),
                client("--rename", .takes("N", "LABEL"), "rename the Nth section"),
                client("--match", .takes("N", "PREDICATE"), "retarget an isolate desktop"),
            ]),
            CLIKit.Domain("window", "the focused window", verbs: [
                client("--move-to", .takes("N"), "move it to workspace N", modifiers: ["--follow"]),
                client("--mark", .takes("NAME"), "mark it"),
                client("--focus-mark", .takes("NAME"), "focus the marked window"),
                client("--unmark", .takes("NAME"), "remove a mark"),
                client("--tag", .takes("NAME"), "add a tag"),
                client("--untag", .takes("NAME"), "remove a tag"),
                client("--toggle-tag", .takes("NAME"), "add or remove a tag"),
                client("--retag", .takes("OLD", "NEW"), "replace a tag"),
                client("--toggle-float", "flip its float flag"),
                client("--toggle-sticky", "pin it across workspaces"),
                client("--focus", .takes("DIR"), "focus the neighbour"),
                client("--move", .takes("DIR"), "swap with the neighbour"),
                client("--toggle-orientation", "bsp: rotate the parent split"),
                client("--cycle-stack", .takes("DIR"), "rotate the stack"),
                client("--grow-master", "widen the master area"),
                client("--shrink-master", "narrow the master area"),
                client("--inc-master", "one more window in master"),
                client("--dec-master", "one fewer window in master"),
            ], modifiers: [
                modifier("--follow", "switch there too"),
            ]),
            CLIKit.Domain("scratchpad", "named hidden shelves", verbs: [
                client("--stash", .takes("NAME"), "park the focused window"),
                client("--toggle", .takes("NAME"), "summon or re-park"),
                client("--release", .takes("NAME"), "drop it off the shelf"),
            ]),
            CLIKit.Domain("query", "read-only state", verbs: [
                client("--status", "the server's view of the world"),
                client("--windows", "every window as JSON", modifiers: ["--filter"]),
                client("--tags", "the tag vocabulary as JSON"),
            ], modifiers: [
                modifier("--filter", .takes("EXPR"), "post-filter with a facet filter expression"),
            ]),
            CLIKit.Domain("config", "config.toml (no server required)", verbs: [
                verb("--validate", "the strict counterpart to the lenient load"),
                verb("--emit-schema", "print the config.toml JSON Schema"),
            ]),
        ],
        exitCodes: [1: "--resign failed, or config --validate found a violation",
                    3: "also: query when the status file is missing",
                    4: "query data present but malformed"])

    // MARK: halo — config (config-driven: no command needs the daemon)

    static let halo = CLIKit.Grammar(
        tool: "halo", version: "1.0.0",
        summary: "active-window border for macOS",
        bare: "run as agent (config-driven; no runtime CLI)",
        domains: [
            CLIKit.Domain("config", "config.toml (never starts the agent)", verbs: [
                verb("--emit-schema", "print the config.toml JSON Schema"),
            ]),
        ])

    static let apps: [CLIKit.Grammar] = [chord, perch, wand, facet, halo]

    // MARK: glance — no domains

    static let glance = CLIKit.Grammar(
        tool: "glance", version: "1.0.0",
        summary: "display stdin in a non-activating macOS popover",
        bare: "show stdin in a panel",
        modifiers: [
            modifier("--title", .takes("TEXT"), "window title"),
            modifier("--at", .takes("X", "Y"), "the panel's top-left (Cocoa screen point, Y-up)\n"
                        + "(default: screen center)"),
            modifier("--markdown", "render stdin as Markdown"),
            modifier("--copy", "also copy stdin to the clipboard"),
            modifier("--auto-close", .takes("SECONDS"), "dismiss after SECONDS (> 0)"),
            modifier("--width", .takes("PT"), "panel width (> 0)"),
            modifier("--height", .takes("PT"), "panel height, title bar not included (> 0)"),
            modifier("--font-size", .takes("PT"), "body font size (> 0)"),
            modifier("--hud", "borderless rounded-corner mode"),
            modifier("--sticky", "only the close button dismisses the panel"),
        ],
        footer: """
        EXAMPLES
          printf 'Hello world' | glance --title 'Greeting'
        """,
        run: echo)

    // MARK: nothing but --help and --version

    /// An app that so far only runs.
    static let noCommand = CLIKit.Grammar(
        tool: "myapp", version: "0.1.0", summary: "an empty app", bare: "run the app", domains: [])

    /// One action that takes no flag.
    static let flagless = CLIKit.Grammar(
        tool: "once", version: "0.1.0", summary: "one action", bare: "do it", modifiers: [], run: echo)
}
