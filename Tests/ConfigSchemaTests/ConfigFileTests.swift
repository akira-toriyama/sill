import Foundation
import Toml
import XCTest
import ConfigSchema

final class ConfigFileTests: XCTestCase {

    private struct Config: Equatable {
        struct Rule: Equatable { var app = "", size = 1, vars: [String: Int] = [:] }
        var width = 3
        var theme = "nord"
        var rules: [Rule] = []
        var aliases: [String: String] = [:]
    }

    private var directory = ""
    private var path: String { directory + "/config.toml" }
    private var file: ConfigFile<Config> { ConfigFile(path, seed: Config(), spec: spec) }

    private let spec = ConfigSchema.Spec<Config>(title: "t", sections: [
        .init("ring", fields: [
            .int("width", \.width, min: 1, max: 30, default: 3),
            .string("theme", \.theme, default: "nord") { $0 == "nord" || $0 == "dracula" ? $0 : nil },
            .rejected("color", "is gone. Write `theme`."),
        ]),
        .init("ring.pets", fields: [.schemaOnly("names", .stringArray(item: ["chomp", "ghost"]))]),
        .rows("rule", \.rules, seed: Config.Rule(), row: ConfigSchema.Table<Config.Rule>(
            fields: [.string("app", \.app, default: "").required(), .int("size", \.size, default: 1)],
            sections: [.map("vars", \.vars, entry: .int("<name>", \.self))])
        ) { rule, entry in
            if rule.size == 0 { entry.report("does nothing", at: "size") }
            if rule.app == "*" { entry.report("matches every app") }
            return rule.app == "none" ? nil : rule
        },
        .map("alias", \.aliases, entry: .string("<name>", \.self)),
    ])

    override func setUpWithError() throws {
        directory = NSTemporaryDirectory() + "sill-config-file-" + UUID().uuidString
        try FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(atPath: directory)
    }

    private func write(_ text: String) throws {
        try text.write(toFile: path, atomically: true, encoding: .utf8)
    }

    // MARK: - The four answers

    func testAMissingFileIsAValidConfigAtTheSeeds() {
        for path in [path, directory + "/no/such/directory/config.toml"] {
            let load = ConfigFile(path, seed: Config(width: 5), spec: spec).load()
            XCTAssertEqual(load.status, .missing)
            XCTAssertEqual(load.root, Config(width: 5))
            XCTAssertTrue(load.isValid)
            XCTAssertEqual(load.messages, ["no file at \(path): every setting has its default"])
        }
    }

    func testAFileThatCannotBeReadIsRefused() throws {
        func check(_ what: String, line: UInt = #line) {
            let load = file.load()
            guard case .unreadable(let reason) = load.status else {
                return XCTFail("\(what): \(load.status)", line: line)
            }
            XCTAssertFalse(reason.isEmpty, line: line)
            XCTAssertNil(load.root, line: line)
            XCTAssertFalse(load.isValid, line: line)
            XCTAssertEqual(load.messages, ["cannot read \(path): \(reason)"], line: line)
        }
        try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: false)
        check("a directory")
        try FileManager.default.removeItem(atPath: path)
        try Data([0x61, 0xFF, 0xFE]).write(to: URL(fileURLWithPath: path))
        check("not UTF-8")
        try write("")
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: path)
        if getuid() != 0 { check("no permission") }
    }

    /// The lines that can be read are not used either.
    func testAFileThatIsNotTomlIsRefused() throws {
        try write("[ring]\nwidth = 9\ntheme = nord\n")
        let load = file.load()
        guard case .malformed(let error) = load.status else { return XCTFail("\(load.status)") }
        XCTAssertEqual(error.line, 3)
        XCTAssertNil(load.root)
        XCTAssertFalse(load.isValid)
        XCTAssertEqual(load.messages, [
            "not valid TOML (config.toml:3), so nothing in it is used: \(error.message)",
        ])
    }

    func testAViolationIsReportedAndTheRestIsUsed() throws {
        try write("[ring]\nwidth = 99\ntheme = \"dracula\"")
        let load = file.load()
        XCTAssertEqual(load.status, .read)
        XCTAssertEqual(load.root, Config(width: 30, theme: "dracula"))
        XCTAssertFalse(load.isValid)
        XCTAssertEqual(load.messages, ["ring.width (config.toml:2:9): must be ≤ 30 (got 99), so 30 is used"])
    }

    func testAValidFile() throws {
        try write("[ring]\nwidth = 9\n[[rule]]\napp = \"a\"")
        let load = file.load()
        XCTAssertEqual(load.status, .read)
        XCTAssertEqual(load.root, Config(width: 9, rules: [.init(app: "a")]))
        XCTAssertTrue(load.isValid)
        XCTAssertEqual(load.messages, [])
        XCTAssertEqual(load.tree, try Toml.parseWithSpans("[ring]\nwidth = 9\n[[rule]]\napp = \"a\""))
        XCTAssertEqual(file.load(text: "").root, Config(), "an empty file is a valid config")
    }

    // MARK: - Reports

    /// One line for each mistake, whoever found it, in the order of the file.
    func testEveryMistakeIsReportedOnceAndPlaced() throws {
        try write("""
        nope = 1
        [ring]
          color = "red"
        theme = "drakula"
        width =   "3"
        [ring.pets]
        names = ["chomp", "cat"]
        [extra]
        [other.deep]
        x = 1
        [[rule]]
        size = 2
        [[rule]]
        app = "none"
        size = 0
        [[rule]]
        app = "a"
        vars = { x = 1, y = "2" }
        sise = 3
        [alias]
        web = 3
        """)
        XCTAssertEqual(file.load().messages, [
            "nope (config.toml:1:1): unknown key 'nope'",
            "ring.color (config.toml:3:3): is gone. Write `theme`.",
            "ring.theme (config.toml:4:9): 'drakula' is not accepted",
            "ring.width (config.toml:5:11): expected integer, so the default is used",
            "ring.pets.names[1] (config.toml:7:9): 'cat' not in [chomp, ghost]",
            "extra (config.toml:8:1): unknown table 'extra'",
            "other (config.toml:9:1): unknown table 'other'",
            "rule[0] (config.toml:11:1): required key 'app' is missing",
            "rule[1].size (config.toml:15:8): does nothing",
            "rule[2].vars.y (config.toml:18:8): expected integer, so it is ignored",
            "rule[2].sise (config.toml:19:1): unknown key 'sise'",
            "alias.web (config.toml:21:7): expected string, so it is ignored",
        ])
    }

    func testPlacesThatNoLineOpens() throws {
        func place(_ toml: String, _ sections: [ConfigSchema.Section<Config>]) -> String? {
            ConfigFile(path, seed: Config(), spec: .init(title: "t", sections: sections))
                .load(text: toml).errors.first { $0.rule != .dropped }.map { $0.message(in: "f") }
        }
        let table = ConfigSchema.Section<Config>("a", required: true, fields: [
            .schemaOnly("k", .scalar(.integer)).required()])
        let child = ConfigSchema.Section<Config>("a.b", fields: [])
        let row = ConfigSchema.Table<Config>(fields: [.schemaOnly("k", .scalar(.integer)).required()])
        XCTAssertEqual(place("", [table]), "required key 'a' is missing")
        XCTAssertEqual(place("x = 1", [table]), "required key 'a' is missing")
        XCTAssertEqual(place("\n[a.b]", [table, child]), "a (f:2:1): required key 'k' is missing")
        XCTAssertEqual(place("\n a = {}", [table]), "a (f:2:6): required key 'k' is missing")
        XCTAssertEqual(place("a = 5\n[a]", [table]), "a (f:2:1): required key 'k' is missing",
                       "the tree holds the table, which came last")
        XCTAssertEqual(place("a.k = 1\na = 5", [table]), "a (f:2:5): expected table")
        XCTAssertEqual(place("[[r]]\n[[r]]", [.rows("r", row: row)]),
                       "r[0] (f:1:1): required key 'k' is missing")
        XCTAssertEqual(place("r = [{ k = 1 }, {}]", [.rows("r", row: row)]),
                       "r[1] (f:1:5): required key 'k' is missing")
        XCTAssertEqual(place("[[r]]", [.init("", fields: [.rejected("r", "is gone.")])]),
                       "r (f:1:1): is gone.")
    }

    /// TOML refuses these files. The app runs on them, as it always has.
    func testANameDefinedTwiceIsReportedAndTheFileIsUsed() {
        func check(_ toml: String, _ want: String..., line: UInt = #line, _ change: (inout Config) -> Void) {
            let load = file.load(text: toml)
            var root = Config()
            change(&root)
            XCTAssertEqual(load.status, .read, line: line)
            XCTAssertEqual(load.root, root, line: line)
            XCTAssertFalse(load.isValid, line: line)
            XCTAssertEqual(load.messages, want, line: line)
        }
        let again = "defined again, which TOML does not allow: this"
        check("[ring]\nwidth = 5\n\n  width = 9",
              "ring.width (config.toml:4:3): \(again) replaces the one on line 2") { $0.width = 9 }
        check("[ring]\nwidth = 5\n# more\n [ring]\ntheme = \"dracula\"\nwidth = 9",
              "ring (config.toml:4:2): \(again) adds to the one on line 1",
              "ring.width (config.toml:6:1): \(again) replaces the one on line 2") {
            $0.width = 9
            $0.theme = "dracula"
        }
        check("[[rule]]\napp = \"a\"\n[[rule]]\napp = \"b\"\napp = \"c\"",
              "rule[1].app (config.toml:5:1): \(again) replaces the one on line 4") {
            $0.rules = [.init(app: "a"), .init(app: "c")]
        }
        // The text of the theme is right, so the table is what the reports are about.
        check("[ring]\ntheme = \"dracula\"\n[ring.theme.old]\nx = 1",
              "ring.theme (config.toml:3:1): \(again) replaces the one on line 2",
              "ring.theme (config.toml:3:1): expected string, so the default is used") { _ in }
        check("[ring.theme.old]\nx = 1\n[ring]\ntheme = \"dracula\"",
              "ring.theme (config.toml:4:1): \(again) replaces the one on line 1") { $0.theme = "dracula" }
        check("alias.a = \"x\"\nalias = { a = 5 }",
              "alias (config.toml:2:1): \(again) replaces the one on line 1",
              "alias.a (config.toml:2:9): expected string, so it is ignored") { _ in }
        check("alias = { a = 5 }\n[alias]",
              "alias.a (config.toml:1:9): expected string, so it is ignored",
              "alias (config.toml:2:1): \(again) adds to the one on line 1") { _ in }
    }

    func testANameThatNeedsQuotesIsPlacedAtItsHeader() {
        struct Root { var apps: [String: Int] = [:] }
        let app = ConfigSchema.Table<Int>(fields: [.int("size", \.self, default: 0)])
        let spec = ConfigSchema.Spec<Root>(title: "t", sections: [
            .tables("behavior", \.apps, seed: 0, table: app)])
        XCTAssertEqual(ConfigFile(path, seed: Root(), spec: spec).load(text: """
        [behavior.com.google.Keep]
        size = 1
        [behavior.com.google.Chrome]
        size = 2
        """).messages, [
            "behavior.com.google.Keep (config.toml:1:1): unknown table 'Keep'. "
                + "Quote a name that has dots: `[behavior.\"com.google.Keep\"]`",
            "behavior.com.google.Chrome (config.toml:3:1): unknown table 'Chrome'. "
                + "Quote a name that has dots: `[behavior.\"com.google.Chrome\"]`",
        ])
    }

    func testANoteAloneIsValid() {
        let noted = file.load(text: "[[rule]]\napp = \"*\"")
        XCTAssertTrue(noted.isValid)
        XCTAssertEqual(noted.messages, ["rule[0] (config.toml:1:1): matches every app"])
        XCTAssertFalse(file.load(text: "[[rule]]\napp = \"none\"\nsize = 0").isValid,
                       "a dropped row is not in the config")
    }

    // MARK: - The schema beside it

    func testInstallSchemaWritesOnlyWhatChanged() throws {
        let file = ConfigFile(directory + "/new/config.toml", seed: Config(), spec: spec)
        XCTAssertEqual(file.schemaPath, directory + "/new/config.schema.json")
        XCTAssertTrue(try file.installSchema(), "the directory is made")
        XCTAssertEqual(try String(contentsOfFile: file.schemaPath, encoding: .utf8), spec.jsonSchema())
        XCTAssertFalse(try file.installSchema())
        try "old".write(toFile: file.schemaPath, atomically: true, encoding: .utf8)
        XCTAssertTrue(try file.installSchema())
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path), "the config is the user's")

        try write("a file where the directory should be")
        XCTAssertThrowsError(try ConfigFile(path + "/config.toml", seed: Config(), spec: spec).installSchema())
    }

    func testTheHomeDirectoryIsExpanded() {
        XCTAssertEqual(ConfigFile("~/.config/t/config.toml", seed: Config(), spec: spec).path,
                       NSHomeDirectory() + "/.config/t/config.toml")
    }
}
