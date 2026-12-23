import Palette
import Toml
import XCTest
import ConfigSchema

/// The shapes of four real configs, each decoded straight into a model like the
/// app's own. They are here for what `Spec` has to be able to say; the apps' own
/// vocabularies are cut down.
private func decoded<Root>(
    _ spec: ConfigSchema.Spec<Root>, _ toml: String, into root: Root
) throws -> (root: Root, decode: [String], validate: [String]) {
    var root = root
    let tree = try Toml.parse(toml)
    let decode = spec.decode(tree, into: &root).map(\.message)
    return (root, decode, spec.validate(tree).map(\.message))
}

// MARK: - perch: three tables whose names the user picks

private struct Perch {
    enum Effect: String, CaseIterable { case fade, pop }
    struct Overrides: Equatable {
        var roles: [String]?
        var minSize: Double?
        var match: Effect?
    }
    struct Palette: Equatable {
        var accent = HexColor(0xFFFFFF)
        var alpha = 0.55
        var font = FontKind.mono
    }
    var minSize = 0.0
    var webRoles: [String]?
    var perApp: [String: Overrides] = [:]
    var palettes: [String: Palette] = [:]
    var synonyms: [String: [String]] = [:]

    static var spec: ConfigSchema.Spec<Perch> {
        let palette = ConfigSchema.Table<Palette>(fields: [
            .string("accent", \.accent, default: "#FFFFFF", parse: parseColorToken),
            .number("alpha", \.alpha, min: 0, max: 1, default: 0.55),
            .string("font", \.font, domain: ["mono", "rounded"], default: "mono") {
                $0.lowercased() == "rounded" ? .rounded : .mono
            },
        ])
        let overrides = ConfigSchema.Table<Overrides>(doc: "Per-app overrides.", fields: [
            .strings("roles", \.roles), .number("min-size", \.minSize, min: 0),
            .enumeration("match-effect", \.match),
        ])
        return ConfigSchema.Spec(title: "perch", sections: [
            .init("behavior", fields: [.number("min-size", \.minSize, min: 0, default: 0)]),
            .init("behavior.web", fields: [.strings("roles", \.webRoles)]),
            .tables("behavior", \.perApp, seed: Overrides(), table: overrides) { row, entry in
                row == Overrides() ? nil : (entry.name, row)
            },
            .tables("overlay.themes", \.palettes, seed: Palette(), table: palette) { palette, entry in
                let name = entry.name.lowercased()
                guard !canonicalThemeNames.contains(name) else {
                    entry.report("a built-in theme has this name")
                    return nil
                }
                return (name, palette)
            },
            .map("search.synonyms", \.synonyms, entry: .strings("<word>", \.self)) { words, entry in
                let word = entry.name.lowercased()
                let others = words.map { $0.lowercased() }.filter { !$0.isEmpty && $0 != word }
                return others.isEmpty ? nil : (word, others)
            },
        ])
    }
}

// MARK: - wand: two headers of rules in one list, and menu items

private struct Wand {
    enum Action: Equatable { case keys(String), shell(String) }
    enum Context { case cursor, focused }
    struct Rule: Equatable {
        var name: String, pattern: String, apps: [String], context: Context, action: Action
    }
    struct Item: Equatable { var name = "", group: [String] = [], separator = false }
    struct RuleRow {
        var name = "", pattern = "", apps = ["*"], type = "", keys = "", cmd = ""
    }
    var rules: [Rule] = []
    var items: [Item] = []

    static var spec: ConfigSchema.Spec<Wand> {
        let row = ConfigSchema.Table<RuleRow>(fields: [
            .string("name", \.name, default: ""),
            .string("pattern", \.pattern, default: "").required(),
            .strings("apps", \.apps, default: ["*"]),
            .string("action-type", \.type, domain: ["key", "shell"], default: "").required(),
            .string("action-keys", \.keys, default: ""),
            .string("action-cmd", \.cmd, default: ""),
            .rejected("focused-fallback", "is gone. Move the row to [[cast.focused.rule]]."),
        ])
        func rules(_ header: String, _ context: Context) -> ConfigSchema.Section<Wand> {
            .rows(header, \.rules, seed: RuleRow(), row: row) { row, entry in
                let action: Action = row.type == "key" ? .keys(row.keys) : .shell(row.cmd)
                guard action != .keys(""), action != .shell("") else {
                    entry.report("`action-type = \"\(row.type)\"` needs its action")
                    return nil
                }
                if context == .focused, row.apps.contains("*") {
                    entry.report("fires in whichever app is in front")
                }
                return Rule(name: row.name.isEmpty ? row.pattern : row.name, pattern: row.pattern,
                            apps: row.apps, context: context, action: action)
            }
        }
        return ConfigSchema.Spec(title: "wand", sections: [
            .init("cast", fields: [.rejected("rule", "is now [[cast.cursor.rule]].")]),
            rules("cast.cursor.rule", .cursor), rules("cast.focused.rule", .focused),
            .rows("tome.cursor.item", \.items, seed: Item(), row: .init(fields: [
                .string("name", \.name, default: "").required(),
                .strings("group", \.group, default: []),
                .bool("separator-before", \.separator, default: false),
            ])),
        ])
    }
}

// MARK: - facet: rows inside a numbered table

private struct Facet {
    enum Treatment: String, CaseIterable { case float, ignore }
    enum Kind: String, CaseIterable { case workspace, isolate }
    struct Exclude: Equatable { var app: String?, maxWidth: Double?, action = Treatment.float }
    struct Adopt: Equatable { var match = "", tags: [String] = [], floating: Bool? }
    struct Cell: Equatable { var label = "", layout: String? }
    struct Desktop: Equatable {
        var type = Kind.workspace, match = "", layout: String?, sections: [Cell] = []
    }
    var excludes: [Exclude] = []
    var adopts: [Adopt] = []
    var desktops: [Int: Desktop] = [:]
    var aliases: [String: String] = [:]

    static var spec: ConfigSchema.Spec<Facet> {
        let desktop = ConfigSchema.Table<Desktop>(
            fields: [
                .enumeration("type", \.type, default: .workspace).required(),
                .string("match", \.match, default: ""), .string("layout", \.layout),
            ],
            sections: [.rows("section", \.sections, seed: Cell(), row: .init(fields: [
                .string("label", \.label, default: ""), .string("layout", \.layout),
            ]))])
        return ConfigSchema.Spec(title: "facet", sections: [
            .map("alias", \.aliases, entry: .string("<name>", \.self)),
            .rows("exclude", \.excludes, seed: Exclude(), row: .init(
                rules: [.anyOfRequired(["app", "max-width"])],
                fields: [.string("app", \.app), .int("max-width", \.maxWidth),
                         .enumeration("action", \.action, default: .float)])),
            .rows("rule", \.adopts, seed: Adopt(), row: .init(
                rules: [.anyOfRequired(["tags", "floating"])],
                fields: [.string("match", \.match, default: "").required(),
                         .strings("tags", \.tags, default: []), .bool("floating", \.floating)])),
            .tables("desktop", \.desktops, seed: Desktop(), keyPattern: "^0*[1-9][0-9]*$",
                    table: desktop) { row, entry in
                if row.type == .isolate && row.match.isEmpty {
                    entry.report("an isolate desktop needs `match`")
                    return nil
                }
                if row.type == .workspace && !row.match.isEmpty {
                    entry.report("`match` is for an isolate desktop, and is ignored")
                }
                return Int(entry.name).map { ($0, row) }
            },
        ])
    }
}

// MARK: - chord: rows whose grammar the app reads itself

private struct Chord {
    enum Repeat: String, CaseIterable { case fireEach = "fire-each", ignore }
    struct Scope: Equatable {
        var apps: [String] = [], inputSource: [String] = [], onRepeat = Repeat.fireEach
        var passthrough = false
    }
    struct Battery: Equatable { var threshold: Int?, shell: String? }
    var passthroughUnmatched = true
    var battery = Battery()
    var actionAliases: [String: String] = [:]
    var vkeys: [String: UInt8] = [:]

    static func scope<Row>(_ path: WritableKeyPath<Row, Scope>) -> [ConfigSchema.Field<Row>] {
        [.strings("apps", path.appending(path: \.apps), default: []),
         .stringOrStrings("input-source", path.appending(path: \.inputSource)),
         .enumeration("repeat", path.appending(path: \.onRepeat), default: .fireEach),
         .bool("passthrough", path.appending(path: \.passthrough), default: false)]
    }

    static var binding: ConfigSchema.Table<Scope> {
        let actions: [ConfigSchema.Field<Scope>] = [
            .schemaOnly("action-shell"), .schemaOnly("action-keys", .stringOrStringArray),
            .schemaOnly("action-noop", .constTrue),
            .rejected("action-toggle-var-on-up", "toggle-var has no on-up half."),
        ]
        let perApp = ConfigSchema.Table<Scope>(fields: [.schemaOnly("bundle-id").required()] + actions)
        return ConfigSchema.Table(
            rules: [.anyOfRequired(["action-shell", "action-keys", "action-noop"]),
                    .forbidsTogether(["apps", "per-app"])],
            initKeys: ["input", "action-keys"], constraints: ["Names are unique."],
            fields: [.schemaOnly("name"), .schemaOnly("input").required()] + actions + scope(\.self),
            sections: [.rows("per-app", row: perApp)])
    }

    static var spec: ConfigSchema.Spec<Chord> {
        ConfigSchema.Spec(title: "chord", comment: "The input schema.", sections: [
            .init("options", fields: [
                .bool("passthrough-unmatched", \.passthroughUnmatched, default: true),
            ]),
            .init("battery", fields: [
                .int("threshold", \.battery.threshold, min: 1, max: 100).required(),
                .string("action-shell", \.battery.shell).required(),
            ]),
            .map("action-aliases", \.actionAliases, entry: .string("<name>", \.self)),
            .map("v-key-aliases", \.vkeys, entry: .int("<name>", \.self, min: 1, max: 255)),
            .rows("bindings", doc: "The bindings.", row: binding),
        ])
    }
}

final class AppConfigTests: XCTestCase {

    func testPerch() throws {
        let got = try decoded(Perch.spec, """
        [behavior]
        min-size = 4
        [behavior.web]
        roles = ["AXLink"]
        [behavior."com.apple.Safari"]
        roles = []
        min-size = -2
        match-effect = "Pop"
        [behavior."com.foo.Typo"]
        rolse = ["AXButton"]
        [overlay.themes.Mine]
        accent = "red"
        alpha = 3
        [overlay.themes.dracula]
        accent = "red"
        [search.synonyms]
        Close = ["Shut", "close", ""]
        open = "launch"
        """, into: Perch())
        XCTAssertEqual(got.root.minSize, 4)
        XCTAssertEqual(got.root.webRoles, ["AXLink"])
        XCTAssertEqual(got.root.perApp, ["com.apple.Safari": .init(roles: [], minSize: 0, match: .pop)])
        XCTAssertEqual(got.root.palettes, ["mine": .init(accent: HexColor(0xFF0000), alpha: 1)])
        XCTAssertEqual(got.root.synonyms, ["close": ["shut"]])
        XCTAssertEqual(got.decode, ["overlay.themes.dracula: a built-in theme has this name"])
        XCTAssertEqual(got.validate, [
            "behavior.com.apple.Safari.min-size: must be ≥ 0 (got -2), so 0 is used",
            "behavior.com.foo.Typo.rolse: unknown key 'rolse'",
            "overlay.themes.Mine.alpha: must be ≤ 1 (got 3), so 1 is used",
            "search.synonyms.open: expected array of strings, so it is ignored",
        ])
    }

    func testWand() throws {
        let got = try decoded(Wand.spec, """
        [[cast.focused.rule]]
        pattern = "D"
        action-type = "shell"
        action-cmd = "true"
        [[cast.cursor.rule]]
        name = "Close"
        pattern = "DR"
        apps = ["com.apple.*"]
        action-type = "KEY"
        action-keys = "cmd+w"
        [[cast.cursor.rule]]
        pattern = "U"
        action-type = "shell"
        [[cast.cursor.rule]]
        pattern = "L"
        focused-fallback = true
        [[cast.rule]]
        pattern = "R"
        [[tome.cursor.item]]
        name = "One"
        group = ["Sub"]
        separator-before = true
        [[tome.cursor.item]]
        group = ["Nameless"]
        """, into: Wand())
        XCTAssertEqual(got.root.rules, [
            .init(name: "Close", pattern: "DR", apps: ["com.apple.*"], context: .cursor, action: .keys("cmd+w")),
            .init(name: "D", pattern: "D", apps: ["*"], context: .focused, action: .shell("true")),
        ])
        XCTAssertEqual(got.root.items, [.init(name: "One", group: ["Sub"], separator: true)])
        XCTAssertEqual(got.decode, [
            "cast.cursor.rule[1]: `action-type = \"shell\"` needs its action",
            "cast.focused.rule[0]: fires in whichever app is in front",
        ])
        XCTAssertEqual(got.validate, [
            "cast.rule: is now [[cast.cursor.rule]].",
            "cast.cursor.rule[2]: required key 'action-type' is missing",
            "cast.cursor.rule[2].focused-fallback: is gone. Move the row to [[cast.focused.rule]].",
            "tome.cursor.item[1]: required key 'name' is missing",
        ])
    }

    func testFacet() throws {
        let got = try decoded(Facet.spec, """
        [alias]
        web = "app~=Chrome"
        [[exclude]]
        app = "Finder"
        action = "ignore"
        [[exclude]]
        action = "ignore"
        [[exclude]]
        max-width = 300
        [[rule]]
        match = "@web"
        tags = ["w"]
        [[rule]]
        match = "app=Safari"
        [desktop.1]
        type = "workspace"
        match = "app=Safari"
        [[desktop.1.section]]
        label = "code"
        layout = "bsp"
        [[desktop.1.section]]
        [desktop.2]
        type = "isolate"
        [desktop.03]
        type = "isolate"
        match = "@web"
        [desktop.3]
        type = "workspace"
        [desktop.0]
        type = "workspace"
        """, into: Facet())
        XCTAssertEqual(got.root.aliases, ["web": "app~=Chrome"])
        XCTAssertEqual(got.root.excludes, [.init(app: "Finder", action: .ignore), .init(maxWidth: 300)])
        XCTAssertEqual(got.root.adopts, [.init(match: "@web", tags: ["w"])])
        XCTAssertEqual(got.root.desktops, [
            1: .init(match: "app=Safari", sections: [.init(label: "code", layout: "bsp"), .init()]),
            3: .init(type: .isolate, match: "@web"),
        ])
        XCTAssertEqual(got.decode, [
            "desktop.1: `match` is for an isolate desktop, and is ignored",
            "desktop.2: an isolate desktop needs `match`",
            "desktop.3: means the same as '03', which is kept",
        ])
        XCTAssertEqual(got.validate, [
            "desktop.0: '0' does not match the required pattern '^0*[1-9][0-9]*$'",
            "exclude[1]: at least one of [app, max-width] is required",
            "rule[1]: at least one of [tags, floating] is required",
        ])
    }

    func testChord() throws {
        let toml = """
        [options]
        passthrough-unmatched = false
        [battery]
        threshold = 20
        [action-aliases]
        focus = "open -a Foo"
        [v-key-aliases]
        hyper = 42
        big = 999
        [[bindings]]
        input = "cmd - c"
        action-keys = ["cmd - a", "cmd - c"]
        apps = ["com.apple.*"]
        input-source = "com.apple.keylayout.ABC"
        repeat = "ignore"
        passthrough = true
        [[bindings]]
        input = "cmd - x"
        apps = ["*"]
        action-toggle-var-on-up = "v"
        [[bindings.per-app]]
        action-noop = true
        """
        let got = try decoded(Chord.spec, toml, into: Chord())
        XCTAssertFalse(got.root.passthroughUnmatched)
        XCTAssertEqual(got.root.battery, Chord.Battery(), "half a battery table is none")
        XCTAssertEqual(got.root.actionAliases, ["focus": "open -a Foo"])
        XCTAssertEqual(got.root.vkeys, ["hyper": 42, "big": 255])
        XCTAssertEqual(got.decode, [])
        XCTAssertEqual(got.validate, [
            "battery: required key 'action-shell' is missing",
            "bindings[1].action-toggle-var-on-up: toggle-var has no on-up half.",
            "bindings[1]: at least one of [action-shell, action-keys, action-noop] is required",
            "bindings[1]: [apps, per-app] cannot be set together",
            "bindings[1].per-app[0]: required key 'bundle-id' is missing",
            "v-key-aliases.big: must be ≤ 255 (got 999), so 255 is used",
        ])

        let rows = try XCTUnwrap(try Toml.parse(toml)["bindings"]?.asArrayOfTables)
        var scope = Chord.Scope()
        XCTAssertEqual(Chord.binding.decode(rows[0].fields, into: &scope), [])
        XCTAssertEqual(scope, Chord.Scope(
            apps: ["com.apple.*"], inputSource: ["com.apple.keylayout.ABC"],
            onRepeat: .ignore, passthrough: true))
    }
}
