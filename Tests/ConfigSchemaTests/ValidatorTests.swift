import Toml
import XCTest
@testable import ConfigSchema

final class ValidatorTests: XCTestCase {

    private struct Root {
        var aliases: [String: String] = [:]
        var ids: [String: Int] = [:]
        var words: [String: [String]] = [:]
        var desktops: [String: Row] = [:]
        var rows: [Row] = []
    }
    private struct Row { var vars: [String: Int] = [:]; var inner: [Row] = [] }

    private func spec() -> ConfigSchema.Spec<Root> {
        let inner = ConfigSchema.Table<Row>(fields: [.schemaOnly("id").required()])
        let row = ConfigSchema.Table<Row>(
            rules: [
                .anyOfRequired(["keys", "noop", "set-var"]),
                .dependency(key: "set-value", needs: "set-var"),
                .forbidsTogether(["hold", "hold-timeout"]),
                .oneOfRequired(["input", "inputs"]),
            ],
            fields: [
                .schemaOnly("input"), .schemaOnly("inputs", .stringArray(item: nil)),
                .schemaOnly("keys", .stringOrStringArray), .schemaOnly("noop", .constTrue),
                .schemaOnly("set-var"), .schemaOnly("set-value", .scalar(.integer)),
                .schemaOnly("repeat", domain: ["each", "ignore"]),
                .schemaOnly("hold"), .schemaOnly("hold-timeout", .scalar(.integer), above: 0),
                .rejected("fallback", "is gone. Move the row to [[focused]]."),
            ],
            sections: [
                .rows("inner", \.inner, seed: Row(), nonEmpty: true, row: inner),
                .map("vars", \.vars, nonEmpty: true, entry: .int("<name>", \.self)),
            ])
        return ConfigSchema.Spec(title: "t", sections: [
            .init("", fields: [.schemaOnly("view", domain: ["tree", "grid"])]),
            .init("options", rules: [.dependency(key: "scale", needs: "verbose")], fields: [
                .schemaOnly("verbose", .scalar(.boolean)),
                .schemaOnly("scale", .scalar(.number), min: 0, max: 1),
                .schemaOnly("open", .scalar(.number)),
                .schemaOnly("pets", .stringArray(item: ["chomp", "ghost"])),
            ]),
            .init("options.sub", fields: [.schemaOnly("on", .scalar(.boolean))]),
            .map("aliases", \.aliases, entry: .string("<name>", \.self)),
            .map("ids", \.ids, entry: .int("<name>", \.self, min: 1, max: 255)),
            .map("words", \.words, keyPattern: "^[a-z]+$", entry: .strings("<word>", \.self)),
            .tables("desktop", \.desktops, seed: Row(), keyPattern: "^0*[1-9][0-9]*$",
                    table: .init(fields: [.schemaOnly("type", domain: ["a", "b"])])),
            .rows("rows", \.rows, seed: Row(), row: row),
        ])
    }

    private func messages(_ toml: String) throws -> [String] {
        spec().validate(try Toml.parse(toml)).map(\.message)
    }

    func testAValidFileHasNoErrors() throws {
        XCTAssertEqual(try messages("""
        view = "grid"
        [options]
        verbose = true
        scale = 1
        pets = ["ghost"]
        [options.sub]
        on = false
        [aliases]
        focus = "open -a Foo"
        [ids]
        hyper = 42
        [words]
        close = ["shut"]
        [desktop.01]
        type = "a"
        [desktop.10]
        [[rows]]
        input = "c"
        keys = ["a", "c"]
        [[rows.inner]]
        id = "com.foo"
        [[rows]]
        inputs = ["m"]
        set-var = "mode"
        set-value = 2
        vars = { a = 1, b = 2 }
        """), [])
    }

    /// The emitted root refuses both, and so must the loader.
    func testUnknownTopLevelNamesAreReported() throws {
        XCTAssertEqual(try messages("""
        vew = "tree"
        view = "list"
        [nope]
        x = 1
        [[nopes]]
        [options]
        verbos = true
        [options.sbu]
        on = true
        """), [
            "nope: unknown table 'nope'",
            "nopes: unknown table 'nopes'",
            "vew: unknown key 'vew'",
            "view: 'list' not in [tree, grid]",
            "options.sbu: unknown table 'sbu'",
            "options.verbos: unknown key 'verbos'",
        ])
    }

    /// swift-toml-edit 3.0.1 left a `[header]` without a key out of the tree.
    func testEmptyTablesAreChecked() throws {
        XCTAssertEqual(try messages("[nope]\n[options]"), ["nope: unknown table 'nope'"])
        let battery = ConfigSchema.Spec<Root>(title: "t", sections: [
            .init("battery", fields: [.schemaOnly("threshold").required()]),
        ])
        XCTAssertEqual(battery.validate(try Toml.parse("[battery]")).map(\.message),
                       ["battery: required key 'threshold' is missing"])
        XCTAssertEqual(battery.validate(try Toml.parse("")), [])
    }

    func testANumberBelowTwoBoundsIsReportedOnce() throws {
        let spec = ConfigSchema.Spec<Root>(title: "t", sections: [
            .init("", fields: [.schemaOnly("n", .scalar(.number), min: 0.5, above: 0)]),
        ])
        XCTAssertEqual(spec.validate(["n": .int(-1)]).map(\.message), ["n: must be > 0 (got -1)"])
        XCTAssertEqual(spec.validate(["n": .double(0.2)]).map(\.message), ["n: must be ≥ 0.5 (got 0.2)"])
    }

    func testRequiredAtTheTopLevel() throws {
        let spec = ConfigSchema.Spec<Root>(title: "t", sections: [
            .init("", fields: [.schemaOnly("name").required()]),
            .init("battery", required: true, fields: []),
        ])
        XCTAssertEqual(spec.validate([:]).map(\.message),
                       ["required key 'name' is missing", "required key 'battery' is missing"])
    }

    func testTypes() throws {
        XCTAssertEqual(try messages("""
        aliases = 1
        rows = "x"
        desktop = { 1 = 2 }
        [options]
        verbose = "yes"
        scale = "big"
        pets = "ghost"
        sub = 3
        [words]
        close = "shut"
        open = ["a", 3]
        """), [
            "aliases: expected table",
            "desktop.1: expected table",
            "options.verbose: expected boolean",
            "options.scale: expected number",
            "options.pets: expected array of strings",
            "options.sub: expected table",
            "rows: expected array of tables",
            "words.close: expected array of strings",
            "words.open[1]: expected string",
        ])
        XCTAssertEqual(try messages("[aliases]\na = 1\n[ids]\nb = 1.5"),
                       ["aliases.a: expected string", "ids.b: expected integer"])
    }

    func testRanges() throws {
        XCTAssertEqual(try messages("""
        [options]
        verbose = true
        scale = 1e300
        [ids]
        big = 999
        ok = 200
        """), ["ids.big: must be ≤ 255 (got 999)",
               "options.scale: must be ≤ 1 (got 1e+300)"])
        for value in ["nan", "inf", "-inf"] {
            let errors = try messages("[options]\nverbose = true\nscale = \(value)\nopen = \(value)")
            XCTAssertEqual(errors.count, 2, value)
        }
    }

    func testRowRules() throws {
        func check(_ row: String, _ want: String..., line: UInt = #line) throws {
            XCTAssertEqual(try messages("[[rows]]\n\(row)"), want, line: line)
        }
        let base = "input = \"c\"\nkeys = \"v\"\n"
        try check("input = \"c\"", "rows[0]: at least one of [keys, noop, set-var] is required")
        try check("keys = \"v\"", "rows[0]: exactly one of [input, inputs] is required (found 0)")
        try check(base + "inputs = []", "rows[0]: exactly one of [input, inputs] is required (found 2)")
        try check(base + "set-value = 3", "rows[0]: 'set-value' requires 'set-var'")
        try check(base + "hold = \"cmd\"\nhold-timeout = 800",
                  "rows[0]: [hold, hold-timeout] cannot be set together")
        try check(base + "hold-timeout = 0", "rows[0].hold-timeout: must be > 0 (got 0)")
        try check(base + "noop = false", "rows[0].noop: only `true` is meaningful")
        try check(base + "keys = [\"a\", 42]", "rows[0].keys[1]: expected string")
        try check(base + "fallback = true", "rows[0].fallback: is gone. Move the row to [[focused]].")
        try check(base + "vars = {}", "rows[0].vars: must have at least one entry")
        try check(base + "vars = { a = \"1\" }", "rows[0].vars.a: expected integer")
        try check(base + "inner = []", "rows[0].inner: must have at least one entry")
        try check(base + "[[rows.inner]]", "rows[0].inner[0]: required key 'id' is missing")
    }

    /// The same rows, written inline. The emitted schema accepts them.
    func testInlineRowsAreRows() throws {
        XCTAssertEqual(try messages("rows = [{ input = \"c\", noop = true }]"), [])
        XCTAssertEqual(try messages("rows = [{ input = \"c\" }]").count, 1)
    }

    func testNamesOutsideThePattern() throws {
        XCTAssertEqual(try messages("[desktop.0]\ntype = \"a\"\n[desktop.foo]\ntype = \"a\"\n[desktop.1]\ntype = \"c\""), [
            "desktop.0: '0' does not match the required pattern '^0*[1-9][0-9]*$'",
            "desktop.1.type: 'c' not in [a, b]",
            "desktop.foo: 'foo' does not match the required pattern '^0*[1-9][0-9]*$'",
        ])
        let broken = OpenShape(keyPattern: "desktop.[", entry: .table(TableShape()), nonEmpty: false)
        XCTAssertFalse(broken.admits("1"), "a pattern that does not compile admits nothing")
    }

    /// `decode` accepts these, so they are not errors.
    func testNamesMatchAsDecodeMatchesThem() throws {
        XCTAssertEqual(try messages("""
        view = " GRID "
        [options]
        pets = ["Ghost", " chomp"]
        [[rows]]
        input = "c"
        noop = true
        repeat = "Ignore"
        """), [])
    }

    func testTheErrorCarriesItsPathAndRule() throws {
        let error = try XCTUnwrap(spec().validate(try Toml.parse(
            "[[rows]]\ninput = \"c\"\nnoop = true\nrepeat = \"sometimes\"")).first)
        XCTAssertEqual(error.path, [.key("rows"), .index(0), .key("repeat")])
        XCTAssertEqual(error.pathString, "rows[0].repeat")
        XCTAssertEqual(error.rule, .notInEnum(
            key: "repeat", value: "sometimes", allowed: ["each", "ignore"]))
    }
}
