import Toml
import XCTest
import ConfigSchema

/// What `decode` does with rows, open maps, required keys and rules. Real config
/// shapes are in AppConfigTests.
final class DecodeTests: XCTestCase {

    private struct Row: Equatable {
        var name = ""
        var size = 10
        var tags: [String] = []
        var inner: [Row] = []
    }
    private struct Root: Equatable {
        struct Overlay: Equatable {
            struct Trail: Equatable { var width = 3 }
            var trail = Trail()
        }
        var overlay = Overlay()
        var title = "seed"
        var rows: [Row] = []
        var named: [String: Row] = [:]
        var numbered: [Int: Row] = [:]
        var words: [String: String] = [:]
        var lengths: [Character: Int] = [:]
    }
    private typealias Section = ConfigSchema.Section<Root>
    private typealias Table = ConfigSchema.Table<Row>

    private let table = Table(fields: [
        .string("name", \.name, default: "").required(),
        .int("size", \.size, min: 1, max: 99, default: 10),
        .strings("tags", \.tags, default: []),
    ])

    private func decode(
        _ sections: [Section], _ toml: String, seed: Root = Root()
    ) throws -> (Root, [String]) {
        var root = seed
        let errors = ConfigSchema.Spec(title: "t", sections: sections)
            .decode(try Toml.parse(toml), into: &root)
        return (root, errors.map(\.message))
    }

    /// A key path reaches any depth of the model, so a spec needs no flat struct
    /// between the file and it.
    func testKeysLandInANestedModel() throws {
        let sections = [
            Section("", fields: [.string("title", \.title, default: "")]),
            Section("overlay.trail", fields: [.int("width", \.overlay.trail.width, default: 3)]),
        ]
        let (root, _) = try decode(sections, "title = \"t\"\n[overlay.trail]\nwidth = 7")
        XCTAssertEqual(root.title, "t")
        XCTAssertEqual(root.overlay.trail.width, 7)
        XCTAssertEqual(try decode(sections, "overlay = { trail = { width = 8 } }").0.overlay.trail.width, 8)
        XCTAssertEqual(try decode(sections, "overlay = 3").0, Root())
    }

    func testRowsStartFromTheSeedAndKeepFileOrder() throws {
        let sections: [Section] = [
            .rows("a", \.rows, seed: Row(size: 5), row: table),
            .rows("b", \.rows, seed: Row(size: 6), row: table),
        ]
        let (root, errors) = try decode(sections, """
        [[b]]
        name = "three"
        [[a]]
        name = "one"
        size = 500
        [[a]]
        name = "two"
        tags = ["x"]
        """)
        XCTAssertEqual(root.rows, [
            Row(name: "one", size: 99), Row(name: "two", size: 5, tags: ["x"]),
            Row(name: "three", size: 6),
        ], "two headers fill one list, in the order the spec declares them")
        XCTAssertEqual(errors, [])
    }

    /// `validate` names the reason, so `decode` drops these without a word.
    func testARowThatCannotBeWholeIsDropped() throws {
        let sections: [Section] = [.rows("a", \.rows, seed: Row(), row: Table(
            rules: [.forbidsTogether(["size", "tags"])],
            fields: [.string("name", \.name, default: "").required(),
                     .int("size", \.size, default: 10), .strings("tags", \.tags, default: [])],
            sections: [.rows("must", required: true, row: Table())]))]
        let toml = """
        [[a]]
        name = "whole"
        must = [{}]
        [[a]]
        must = [{}]
        [[a]]
        name = 3
        must = [{}]
        [[a]]
        name = "no must"
        [[a]]
        name = "both"
        size = 1
        tags = []
        must = [{}]
        """
        let (root, errors) = try decode(sections, toml)
        XCTAssertEqual(root.rows.map(\.name), ["whole"])
        XCTAssertEqual(errors, [])
        XCTAssertEqual(ConfigSchema.Spec(title: "t", sections: sections)
            .validate(try Toml.parse(toml)).map(\.pathString), ["a[1]", "a[2].name", "a[3]", "a[4]"])
    }

    func testAHeaderThatCannotBeWholeKeepsTheSeeds() throws {
        let sections = [Section("s", rules: [.dependency(key: "title", needs: "width")], fields: [
            .string("title", \.title, default: ""),
            .int("width", \.overlay.trail.width, default: 3),
        ])]
        XCTAssertEqual(try decode(sections, "[s]\ntitle = \"x\"").0, Root())
        XCTAssertEqual(try decode(sections, "[s]\ntitle = \"x\"\nwidth = 1").0.title, "x")
    }

    /// `[[exclude]]` with `app = 3` must not become a rule with no condition.
    func testAValueThatCannotBeUsedDoesNotSatisfyARule() throws {
        let part = ConfigSchema.Section<Row>(
            "part", required: true, fields: [.int("size", \.size, default: 10).required()])
        let sections: [Section] = [.rows("a", \.rows, seed: Row(), row: Table(
            rules: [.anyOfRequired(["name", "tags"]), .dependency(key: "tags", needs: "name")],
            fields: [.string("name", \.name, default: ""), .strings("tags", \.tags, default: [])],
            sections: [part, .rows("inner", required: true, row: Table())]))]
        let whole = "part = { size = 1 }\ninner = []\n"
        for (row, want) in [
            (whole + "name = \"x\"", nil),
            (whole + "name = 3", "a[0].name"),
            (whole + "name = 3\ntags = []", "a[0].name"),
            ("name = \"x\"\npart = 3\ninner = []", "a[0].part"),
            ("name = \"x\"\npart = {}\ninner = []", "a[0].part"),
            ("name = \"x\"\npart = { size = 1 }\ninner = 3", "a[0].inner"),
        ] as [(String, String?)] {
            let toml = "[[a]]\n\(row)"
            XCTAssertEqual(try decode(sections, toml).0.rows.count, want == nil ? 1 : 0, row)
            XCTAssertEqual(ConfigSchema.Spec(title: "t", sections: sections)
                .validate(try Toml.parse(toml)).map(\.pathString), want.map { [$0] } ?? [], row)
        }
    }

    func testRowsInsideRows() throws {
        let sections: [Section] = [.rows("a", \.rows, seed: Row(), row: Table(
            fields: [.string("name", \.name, default: "")],
            sections: [.rows("inner", \.inner, seed: Row(size: 1), row: table) { row, entry in
                entry.report("seen")
                return row
            }]))]
        let (root, errors) = try decode(sections, """
        [[a]]
        name = "x"
        [[a.inner]]
        name = "y"
        [[a]]
        [[a.inner]]
        name = "z"
        """)
        XCTAssertEqual(root.rows, [Row(name: "x", inner: [Row(name: "y", size: 1)]),
                                   Row(inner: [Row(name: "z", size: 1)])])
        XCTAssertEqual(errors, ["a[0].inner[0]: seen", "a[1].inner[0]: seen"])
    }

    func testFinishKeepsConvertsOrDrops() throws {
        let sections: [Section] = [.rows("a", \.rows, seed: Row(), row: table) { row, entry in
            if entry["old"] != nil { entry.report("is ignored", at: "old") }
            guard row.size > 1 else {
                entry.report("too small")
                return nil
            }
            return Row(name: "\(row.name)\(entry.name)", size: row.size)
        }]
        var root = Root()
        let errors = ConfigSchema.Spec(title: "t", sections: sections).decode(try Toml.parse("""
        [[a]]
        name = "small"
        size = 1
        [[a]]
        name = "kept"
        old = true
        """), into: &root)
        XCTAssertEqual(root.rows, [Row(name: "kept[1]")])
        XCTAssertEqual(errors.map(\.message), ["a[0]: too small", "a[1].old: is ignored"])
        XCTAssertEqual(errors.map(\.rule), [.dropped, .noted])
        XCTAssertEqual(errors.first?.path, [.key("a"), .index(0)])
    }

    func testNamedTablesLeaveTheDeclaredKeysAlone() throws {
        let sections: [Section] = [
            Section("s", fields: [.string("title", \.title, default: "")]),
            Section("s.web", fields: [.int("width", \.overlay.trail.width, default: 3)]),
            .tables("s", \.named, seed: Row(), table: table),
        ]
        let (root, errors) = try decode(sections, """
        [s]
        title = "t"
        [s.web]
        width = 9
        [s."com.foo.Bar"]
        name = "x"
        [s.unnamed]
        size = 3
        """)
        XCTAssertEqual(root.named, ["com.foo.Bar": Row(name: "x")])
        XCTAssertEqual(root.title, "t")
        XCTAssertEqual(root.overlay.trail.width, 9)
        XCTAssertEqual(errors, [])
    }

    func testTwoNamesForOneKey() throws {
        let sections: [Section] = [.tables(
            "n", \.numbered, seed: Row(), keyPattern: "^[0-9]+$", table: table
        ) { row, entry in Int(entry.name).map { ($0, row) } }]
        let (root, errors) = try decode(sections, """
        [n.1]
        name = "second"
        [n.01]
        name = "first"
        [n.x]
        name = "not a number"
        [n.2]
        size = 1
        [n.02]
        name = "the other one is not whole"
        """)
        XCTAssertEqual(root.numbered, [1: Row(name: "first"), 2: Row(name: "the other one is not whole")])
        XCTAssertEqual(errors, ["n.1: means the same as '01', which is kept"])
    }

    func testMapsOfPlainValues() throws {
        let sections: [Section] = [
            .map("words", \.words, entry: .string("<name>", \.self)),
            .map("lengths", \.lengths, entry: .string("<name>", \.self)) { text, entry in
                entry.name.first.map { ($0, text.count) }
            },
        ]
        let (root, errors) = try decode(sections, """
        words = { a = "x", b = 3 }
        [lengths]
        abc = "four"
        """)
        XCTAssertEqual(root.words, ["a": "x"], "`b` is not a string, which `validate` reports")
        XCTAssertEqual(root.lengths, ["a": 4])
        XCTAssertEqual(errors, [])
    }

    func testDescribedRowsAreNotDecoded() throws {
        let sections: [Section] = [.rows("a", row: table)]
        XCTAssertEqual(try decode(sections, "[[a]]\nname = \"x\"").0, Root())
        var row = Row()
        XCTAssertEqual(table.decode(["name": .string("x"), "size": .int(-3)], into: &row), [])
        XCTAssertEqual(row, Row(name: "x", size: 1), "the app decodes such a row with the same table")
    }
}
