// The four daemon CLIs of the family, as CLIKit grammars — the fixture that
// shows sill's rules can carry each app's whole command line, so an app's
// adoption cannot break on a rule sill lacks.
//
// A SNAPSHOT, not a mirror: each table is the app's surface as read on
// 2026-12-15 (chord d90962b, perch 5ee1220, wand d684162, facet aa5930d, all
// pinned to sill 9.0.0), written in this grammar. An app that later changes its
// surface does not have to update this file; a rule change in sill that breaks
// one of these tables does have to explain itself.
//
// facet is the one table that is not a transcription: facet's top-level verbs
// (`--view NAME`, `--theme NAME`, `--quit`, …) have no domain today, so they
// sit here under PROVISIONAL domains `view` and `daemon`, and bare `facet query`
// is `facet query --status`. The spelling facet ships is its adoption task's
// call (projects t-jxd2); what this table proves is that the shape fits.
//
// Every handler is `Fixture.echo`, which prints what it received, so a
// dispatch test can see which verb ran and with what.

import CLIKit

enum Fixture {

    /// `<domain> <verb>` then each flag in sorted order with its values in
    /// brackets: `tome --open --at[-1,2] --items[m.toml] --open[]`.
    static let echo: CLIKit.Handler = { inv in
        let flags = inv.flags.keys.sorted().map { "\($0)[\(inv.values($0).joined(separator: ","))]" }
        return .ok(([inv.domain, inv.verb] + flags).joined(separator: " "))
    }

    static func verb(_ flag: String, _ summary: String,
                     modifiers: [String] = [], requires: [String] = []) -> CLIKit.Verb {
        CLIKit.Verb(flag, summary, modifiers: modifiers, requires: requires, run: echo)
    }

    static func verb(_ flag: String, _ arity: CLIKit.Arity, _ summary: String,
                     modifiers: [String] = [], requires: [String] = []) -> CLIKit.Verb {
        CLIKit.Verb(flag, arity, summary, modifiers: modifiers, requires: requires, run: echo)
    }

    static func modifier(_ flag: String, _ summary: String) -> CLIKit.Modifier {
        CLIKit.Modifier(flag, summary)
    }

    static func modifier(_ flag: String, _ arity: CLIKit.Arity, _ summary: String,
                         standalone: Bool = false) -> CLIKit.Modifier {
        CLIKit.Modifier(flag, arity, summary, standalone: standalone ? echo : nil)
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
                verb("--reload", "reload config", modifiers: ["--dry-run"]),
                verb("--show", "print the last status line"),
                verb("--quit", "stop the daemon"),
                verb("--pause", "suspend all bindings"),
                verb("--resume", "re-enable bindings"),
                verb("--toggle", "flip paused and resumed"),
                verb("--watch", "live per-event trace"),
                verb("--resign", "re-sign Chord.app and restart"),
            ], modifiers: [
                modifier("--dry-run", "preview what --reload would change"),
            ]),
            CLIKit.Domain("query", "live daemon state as JSON (needs a running daemon)", verbs: [
                verb("--status", "paused / ax-granted / uptime"),
                verb("--vars", "current state-variable values"),
                verb("--loaded-bindings", "binding / fallback / alias counts"),
                verb("--recent-fires", "recently fired bindings", modifiers: ["--limit"]),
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
                          verbs: perchModes.map { verb($0, "enter \($0.dropFirst(2)) mode", modifiers: ["--theme"]) },
                          modifiers: [
                            modifier("--theme", .takes("NAME"), "live theme override ('' clears it)", standalone: true),
                          ]),
            CLIKit.Domain("daemon", "lifecycle (needs a running daemon)", verbs: [
                verb("--reload", "re-read config.toml"),
                verb("--show", "print hotkey, alphabet, last event"),
                verb("--quit", "stop the daemon"),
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
                verb("--reload", "re-read config.toml"),
                verb("--show", "rule count, trigger, last gestures"),
                verb("--quit", "stop the daemon"),
                verb("--resign", "re-sign Wand.app and restart"),
            ]),
            CLIKit.Domain("cast", "stroke recognition", verbs: [
                verb("--test", .takes("PATTERN", optional: "APP"), "which rule would fire"),
                verb("--record", "draw a gesture, get a rule"),
            ]),
            CLIKit.Domain("tome", "menu rows", verbs: [
                verb("--open", "pop the tome menu at a screen point",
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
                verb("--open", .takes("NAME"), "open NAME (idempotent)",
                     modifiers: ["--edge", "--loading", "--pos-x", "--pos-y", "--width", "--height"]),
                verb("--hide", .takes("NAME"), "close NAME"),
                verb("--toggle", .takes("NAME"), "toggle NAME"),
            ], modifiers: [
                modifier("--edge", .takes("SIDE"), "rail: dock against top|bottom|left|right"),
                modifier("--loading", .takes("MS"), "tree: loading skeleton, cleared after MS"),
                modifier("--pos-x", .takes("N"), "tree: left edge"),
                modifier("--pos-y", .takes("N"), "tree: top edge"),
                modifier("--width", .takes("N"), "tree: width"),
                modifier("--height", .takes("N"), "tree: height"),
            ]),
            CLIKit.Domain("daemon", "server controls", verbs: [
                verb("--theme", .takes("NAME"), "session theme"),
                verb("--reload", "re-read config.toml"),
                verb("--quit", "stop the server"),
                verb("--resign", "re-sign Facet.app and restart"),
                verb("--rescue", "move stranded windows back on-screen"),
            ]),
            CLIKit.Domain("workspace", "the active workspace", verbs: [
                verb("--focus", .takes("TARGET"), "switch (N | NAME | next | prev | recent)"),
                verb("--layout", .takes("NAME"), "set the layout"),
                verb("--retile", "re-apply the layout"),
                verb("--balance", "reset master ratio / count"),
                verb("--rotate", .takes("DEGREES"), "rotate the bsp tree"),
                verb("--mirror", .takes("AXIS"), "flip the bsp tree"),
                verb("--add", "append a workspace"),
                verb("--remove", .takes("TARGET"), "remove a workspace (current | N)"),
                verb("--rename", .takes("NAME"), "rename the active workspace"),
                verb("--move", .takes("N"), "move it to position N"),
            ]),
            CLIKit.Domain("section", "a section by index or label", verbs: [
                verb("--focus", .takes("TARGET"), "focus the section"),
                verb("--rename", .takes("N", "LABEL"), "rename the Nth section"),
                verb("--match", .takes("N", "PREDICATE"), "retarget an isolate desktop"),
            ]),
            CLIKit.Domain("window", "the focused window", verbs: [
                verb("--move-to", .takes("N"), "move it to workspace N", modifiers: ["--follow"]),
                verb("--mark", .takes("NAME"), "mark it"),
                verb("--focus-mark", .takes("NAME"), "focus the marked window"),
                verb("--unmark", .takes("NAME"), "remove a mark"),
                verb("--tag", .takes("NAME"), "add a tag"),
                verb("--untag", .takes("NAME"), "remove a tag"),
                verb("--toggle-tag", .takes("NAME"), "add or remove a tag"),
                verb("--retag", .takes("OLD", "NEW"), "replace a tag"),
                verb("--toggle-float", "flip its float flag"),
                verb("--toggle-sticky", "pin it across workspaces"),
                verb("--focus", .takes("DIR"), "focus the neighbour"),
                verb("--move", .takes("DIR"), "swap with the neighbour"),
                verb("--toggle-orientation", "bsp: rotate the parent split"),
                verb("--cycle-stack", .takes("DIR"), "rotate the stack"),
                verb("--grow-master", "widen the master area"),
                verb("--shrink-master", "narrow the master area"),
                verb("--inc-master", "one more window in master"),
                verb("--dec-master", "one fewer window in master"),
            ], modifiers: [
                modifier("--follow", "switch there too"),
            ]),
            CLIKit.Domain("scratchpad", "named hidden shelves", verbs: [
                verb("--stash", .takes("NAME"), "park the focused window"),
                verb("--toggle", .takes("NAME"), "summon or re-park"),
                verb("--release", .takes("NAME"), "drop it off the shelf"),
            ]),
            CLIKit.Domain("query", "read-only state", verbs: [
                verb("--status", "the server's view of the world"),
                verb("--windows", "every window as JSON", modifiers: ["--filter"]),
                verb("--tags", "the tag vocabulary as JSON"),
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

    static let apps: [CLIKit.Grammar] = [chord, perch, wand, facet]
}
