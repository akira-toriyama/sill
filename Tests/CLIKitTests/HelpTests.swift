// Help is rendered from the grammar. The golden texts pin the layout on a
// small grammar that uses every layout rule; the app checks pin that each
// app's every verb reaches its help — the reason an app writes a verb once.

import XCTest
@testable import CLIKit

final class HelpTests: XCTestCase {

    /// Every layout rule in one grammar: a verb with values, a required and an
    /// optional modifier, a multi-line summary, a left cell too wide for the
    /// summary column, a standalone modifier every verb takes and one only
    /// some verbs take, a note on a floor exit code, an app code, a footer.
    static let demo = CLIKit.Grammar(
        tool: "demo", version: "2.0.0",
        summary: "a grammar that uses every layout rule",
        bare: "run the daemon",
        domains: [
            CLIKit.Domain("panel", "panels", verbs: [
                Fixture.verb("--open", .takes("NAME"), "open NAME\n(tree | grid)",
                             modifiers: ["--edge", "--theme", "--json"], requires: ["--at"]),
                Fixture.verb("--close", .takes("NAME"), "close NAME", modifiers: ["--theme"]),
                Fixture.verb("--reposition-every-open-panel", .takes("FIRST", "SECOND"), "a long left cell",
                             modifiers: ["--theme"]),
            ], modifiers: [
                Fixture.modifier("--at", .takes("X", "Y"), "where (negatives OK)"),
                Fixture.modifier("--edge", .takes("SIDE"), "dock edge"),
                Fixture.modifier("--theme", .takes("NAME"), "theme override", standalone: true),
                Fixture.modifier("--json", "print JSON"),
            ]),
            CLIKit.Domain("daemon", "lifecycle", verbs: [
                Fixture.verb("--reload", "reload config", modifiers: ["--dry-run", "--pause"]),
                Fixture.client("--quit", "stop the daemon"),
            ], modifiers: [
                Fixture.modifier("--dry-run", "only show what would change"),
                // Standalone and taken by --reload only: under --reload, and
                // on its own line naming --reload.
                Fixture.modifier("--pause", .takes("SECONDS"), "pause bindings", standalone: true),
            ]),
        ],
        exitCodes: [3: "also: --quit when the daemon will not stop", 4: "the status file is malformed"],
        footer: "CONFIG\n  ~/.config/demo/config.toml\n")

    func testWholeHelp() {
        XCTAssertEqual(CLIKit.help(Self.demo), """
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
          demo panel --reposition-every-open-panel FIRST SECOND
                                                   a long left cell
          demo panel --theme NAME                  theme override
                                                   (alone, or with any verb above)

        daemon — lifecycle
          demo daemon --reload                     reload config
            --dry-run                              only show what would change
            --pause SECONDS                        pause bindings
          demo daemon --quit                       stop the daemon
          demo daemon --pause SECONDS              pause bindings
                                                   (alone, or with --reload)

        EXIT CODES
          0   success
          2   usage error (stderr says why)
          3   daemon precondition: no daemon running
              also: --quit when the daemon will not stop
          4   the status file is malformed

        CONFIG
          ~/.config/demo/config.toml
        """)
    }

    func testDomainHelp() {
        XCTAssertEqual(CLIKit.help(Self.demo, domain: "daemon"), """
        demo daemon — lifecycle
          demo daemon --reload         reload config
            --dry-run                  only show what would change
            --pause SECONDS            pause bindings
          demo daemon --quit           stop the daemon
          demo daemon --pause SECONDS  pause bindings
                                       (alone, or with --reload)

        EXIT CODES
          0   success
          2   usage error (stderr says why)
          3   daemon precondition: no daemon running
              also: --quit when the daemon will not stop
          4   the status file is malformed

        `demo --help` lists every domain.
        """)
    }

    /// Without domains: one action line in USAGE, and FLAGS where the domains
    /// would be.
    func testHelpWithoutDomains() {
        XCTAssertEqual(CLIKit.help(Fixture.glance), """
        glance — display stdin in a non-activating macOS popover

        USAGE
          glance [--<flag> …]   show stdin in a panel
          glance --help, -h     this help
          glance --version, -V  print the version

        FLAGS
          --title TEXT          window title
          --at X Y              the panel's top-left (Cocoa screen point, Y-up)
                                (default: screen center)
          --markdown            render stdin as Markdown
          --copy                also copy stdin to the clipboard
          --auto-close SECONDS  dismiss after SECONDS (> 0)
          --width PT            panel width (> 0)
          --height PT           panel height, title bar not included (> 0)
          --font-size PT        body font size (> 0)
          --hud                 borderless rounded-corner mode
          --sticky              only the close button dismisses the panel

        EXIT CODES
          0   success
          2   usage error (stderr says why)

        EXAMPLES
          printf 'Hello world' | glance --title 'Greeting'
        """)
    }

    /// Nothing declared, nothing listed: no `<domain>` line, no FLAGS heading.
    func testHelpOfAGrammarWithNoCommandOrNoFlag() {
        XCTAssertEqual(CLIKit.help(Fixture.noCommand), """
        myapp — an empty app

        USAGE
          myapp                run the app
          myapp --help, -h     this help
          myapp --version, -V  print the version

        EXIT CODES
          0   success
          2   usage error (stderr says why)
        """)
        XCTAssertEqual(CLIKit.help(Fixture.flagless), """
        once — one action

        USAGE
          once                do it
          once --help, -h     this help
          once --version, -V  print the version

        EXIT CODES
          0   success
          2   usage error (stderr says why)
        """)
    }

    /// The whole help and each domain's, for every app.
    private func helps(_ g: CLIKit.Grammar) -> [String] {
        [CLIKit.help(g)] + g.domains.map { CLIKit.help(g, domain: $0.name) }
    }

    /// 0 and 2 are in every help, even when the app adds no code. 3 is in the
    /// help of the apps that have a command for the running daemon.
    func testTheExitCodeFloor() {
        for g in Fixture.apps {
            for text in helps(g) {
                let lines = text.components(separatedBy: "\n")
                for line in ["  0   success", "  2   usage error (stderr says why)"] {
                    XCTAssertTrue(lines.contains(line), "\(g.tool) help lacks '\(line)': \(text)")
                }
                XCTAssertEqual(lines.contains("  3   daemon precondition: no daemon running"), g.tool != "halo",
                               "\(g.tool): \(text)")
            }
        }
    }

    /// halo has no command that needs its daemon, so it never exits 3 and no
    /// help of halo's mentions 3.
    func testAToolThatNeverNeedsTheDaemonDoesNotListExit3() {
        XCTAssertEqual(CLIKit.help(Fixture.halo, domain: "config"), """
        halo config — config.toml (never starts the agent)
          halo config --emit-schema  print the config.toml JSON Schema

        EXIT CODES
          0   success
          2   usage error (stderr says why)

        `halo --help` lists every domain.
        """)
        for text in helps(Fixture.halo) { XCTAssertFalse(text.contains("\n  3 "), text) }
    }

    /// One declaration anywhere lists 3: on a verb, or on a standalone
    /// modifier. Without one, 3 is an app code like any other.
    func testWhatListsExit3() {
        func codes(_ verb: CLIKit.Verb, _ modifiers: [CLIKit.Modifier] = [],
                   exitCodes: [Int32: String] = [:]) -> [String] {
            let g = CLIKit.Grammar(tool: "t", version: "0", summary: "s", bare: "b",
                                   domains: [CLIKit.Domain("d", "d", verbs: [verb], modifiers: modifiers)],
                                   exitCodes: exitCodes)
            return CLIKit.help(g).components(separatedBy: "EXIT CODES\n")[1].components(separatedBy: "\n")
        }
        let floor = ["  0   success", "  2   usage error (stderr says why)"]
        let daemon = "  3   daemon precondition: no daemon running"
        XCTAssertEqual(codes(Fixture.verb("--go", "go")), floor)
        XCTAssertEqual(codes(Fixture.client("--go", "go")), floor + [daemon])
        XCTAssertEqual(codes(Fixture.verb("--go", "go", modifiers: ["--m"]),
                             [Fixture.modifier("--m", .flag, "m", needsDaemon: true, standalone: true)]),
                       floor + [daemon])
        XCTAssertEqual(codes(Fixture.client("--go", "go"), exitCodes: [3: "also: x"]),
                       floor + [daemon, "      also: x"])
        XCTAssertEqual(codes(Fixture.verb("--go", "go"), exitCodes: [3: "a daemon is running"]),
                       floor + ["  3   a daemon is running"])
    }

    /// Each verb (and standalone modifier) of each app reaches both the whole
    /// help and its domain's help, as `<tool> <domain> --<verb> VALUES`.
    func testEveryVerbOfEveryAppIsInItsHelp() {
        for g in Fixture.apps {
            let whole = CLIKit.help(g)
            for d in g.domains {
                let part = CLIKit.help(g, domain: d.name)
                let commands = d.verbs.map { ($0.flag, $0.arity) }
                    + d.modifiers.filter { $0.standalone != nil }.map { ($0.flag, $0.arity) }
                for (flag, arity) in commands {
                    let usage = ["\(g.tool) \(d.name) \(flag)", arity.usage].filter { !$0.isEmpty }.joined(separator: " ")
                    XCTAssertTrue(whole.contains("  " + usage), "\(g.tool) help lacks '\(usage)'")
                    XCTAssertTrue(part.contains("  " + usage), "\(g.tool) \(d.name) help lacks '\(usage)'")
                }
            }
        }
    }

    /// No line ends in a space: a summary-less row and the blank lines
    /// between blocks are trimmed.
    func testNoTrailingWhitespace() {
        for g in Fixture.apps + [Self.demo] {
            for line in CLIKit.help(g).split(separator: "\n", omittingEmptySubsequences: false) {
                XCTAssertFalse(line.hasSuffix(" "), "\(g.tool): '\(line)'")
            }
        }
    }
}
