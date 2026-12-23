import CoreGraphics
import Foundation
import Palette
import Toml
import XCTest
@testable import ConfigSchema

private enum Edge: String, CaseIterable { case top, bottom, leftSide = "Left-Side" }

private struct Settings: Equatable {
    struct Ring: Equatable {
        var width: CGFloat = 3
        var glow = true
        var effect = "neon"
        var color = HexColor(0x39C5C8)
    }
    var ring = Ring()
    var cols = 4
    var gap: CGFloat = 0
    var volume = 0.3
    var speed = 1.0
    var path = "seed"
    var peek = "seed"
    var edge = Edge.bottom
    var intensity = EffectIntensity.normal
    var pets: [LinePet] = [.ghost]
    var apps = ["seed"]
    var tags = ["seed"]
    var bespoke = "seed"
    var keys = ["seed"]
    var noop = false

    var glowOpt: Bool?
    var colsOpt: Int?
    var gapOpt: CGFloat?
    var widthOpt: CGFloat?
    var pathOpt: String?
    var themeOpt: String?
    var edgeOpt: Edge?
    var tintOpt: HexColor?
    var rolesOpt: [String]?
}

private typealias Field = ConfigSchema.Field<Settings>

/// Trimmed and lowercased, with empty refused: the shape of a key-name setting.
private func keyName(_ raw: String) -> String? {
    let t = raw.trimmingCharacters(in: .whitespaces).lowercased()
    return t.isEmpty ? nil : t
}

private func makeSpec() -> ConfigSchema.Spec<Settings> {
    let plain: [Field] = [
        .number("width", \.ring.width, min: 0.5, max: 30, default: 3, doc: "Ring width."),
        .bool("glow", \.ring.glow, default: true),
        .string("effect", \.ring.effect, domain: canonicalEffectNames, default: "neon"),
        .string("color", \.ring.color, default: "#39C5C8", parse: parseColorToken),
        .int("cols", \.cols, min: 1, max: 12, default: 4),
        .int("gap", \.gap, min: 0, max: 1000, default: 0),
        .number("volume", \.volume, min: 0, default: 0.3),
        .string("path", \.path, default: ""),
        .string("peek", \.peek, default: "", parse: keyName),
        .enumeration("edge", \.edge, enumDocs: ["T", nil, "L"], default: .bottom),
        .enumeration("intensity", \.intensity, default: .normal),
        .enumerations("pets", \.pets, default: []),
        .strings("apps", \.apps, default: []),
        .strings("tags", \.tags, domain: ["red", "blue"], default: ["red"]),
        .schemaOnly("bespoke", .scalar(.integer), min: 1, max: 9, default: .int(5)),
        .number("speed", \.speed, above: 0, default: 1),
        .stringOrStrings("keys", \.keys),
        .flag("noop", \.noop),
    ]
    let optional: [Field] = [
        .bool("glow", \.glowOpt),
        .int("cols", \.colsOpt, min: 1, max: 12),
        .int("gap", \.gapOpt),
        .number("width", \.widthOpt, max: 30),
        .string("path", \.pathOpt),
        .string("theme", \.themeOpt, domain: canonicalThemeNames + [""]),
        .enumeration("edge", \.edgeOpt),
        .string("tint", \.tintOpt, parse: parseColorToken),
        .strings("roles", \.rolesOpt),
    ]
    return ConfigSchema.Spec(title: "t", sections: [
        .init("plain", fields: plain), .init("optional", fields: optional),
    ])
}

final class FieldBuildersTests: XCTestCase {

    private func decode(_ toml: String, seed: Settings = Settings()) -> Settings {
        var out = seed
        XCTAssertEqual(makeSpec().decode(try Toml.parse(toml), into: &out), [])
        return out
    }

    private func errors(_ toml: String) throws -> [ValidationError] {
        makeSpec().validate(try Toml.parse(toml))
    }

    func testEveryBuilderWritesItsKey() throws {
        let toml = """
        [plain]
        width = 2
        glow = false
        effect = "off"
        color = "#fff"
        cols = 6
        gap = 8
        volume = 1.5
        path = " As Is "
        peek = " Tab "
        edge = "top"
        intensity = "wild"
        pets = ["ghost", "chomp"]
        apps = ["A*", ""]
        tags = ["blue", "red"]
        bespoke = 7
        speed = 0.5
        keys = "cmd - c"
        noop = true
        [optional]
        glow = true
        cols = 2
        gap = 3
        width = 1.5
        path = "p"
        theme = ""
        edge = "Left-Side"
        tint = "red"
        roles = []
        """
        var want = Settings()
        want.ring = .init(width: 2, glow: false, effect: "off", color: HexColor(0xFFFFFF))
        want.cols = 6; want.gap = 8; want.volume = 1.5
        want.path = " As Is "; want.peek = "tab"
        want.edge = .top; want.intensity = .wild; want.pets = [.ghost, .chomp]
        want.apps = ["A*", ""]; want.tags = ["blue", "red"]
        want.speed = 0.5; want.keys = ["cmd - c"]; want.noop = true
        want.glowOpt = true; want.colsOpt = 2; want.gapOpt = 3; want.widthOpt = 1.5
        want.pathOpt = "p"; want.themeOpt = ""; want.edgeOpt = .leftSide
        want.tintOpt = HexColor(0xFF0000); want.rolesOpt = []

        XCTAssertEqual(decode(toml), want)
        XCTAssertEqual(try errors(toml), [])
    }

    func testAbsentKeysKeepTheSeed() {
        XCTAssertEqual(decode("[plain]\n[optional]"), Settings())
    }

    /// Every correction a builder makes silently, next to the report that makes
    /// the silence safe: `validate` names the same key.
    func testClampedNumbersAreReported() throws {
        func check<V: Equatable>(
            _ section: String, _ line: String, _ path: KeyPath<Settings, V>, _ want: V,
            line at: UInt = #line
        ) throws {
            let toml = "[\(section)]\n\(line)"
            XCTAssertEqual(decode(toml)[keyPath: path], want, line, line: at)
            let key = String(line.prefix { $0 != " " })
            let found = try errors(toml)
            XCTAssertEqual(found.map(\.pathString), ["\(section).\(key)"], line, line: at)
            guard case .outOfRange? = found.first?.rule else {
                return XCTFail("\(line): \(found)", line: at)
            }
        }
        try check("plain", "width = 0", \.ring.width, 0.5)
        try check("plain", "width = 99", \.ring.width, 30)
        try check("plain", "cols = -3", \.cols, 1)
        try check("plain", "cols = 13", \.cols, 12)
        try check("plain", "gap = 5000", \.gap, 1000)
        try check("plain", "volume = -0.5", \.volume, 0)
        try check("optional", "cols = 99", \.colsOpt, 12)
        try check("optional", "width = 30.5", \.widthOpt, 30)
    }

    func testUnusableValuesKeepTheSeedAndAreReported() throws {
        var seed = Settings()
        seed.colsOpt = 7; seed.widthOpt = 7; seed.edgeOpt = .top; seed.themeOpt = "dracula"
        let lines: [(section: String, line: String)] = [
            ("plain", "width = \"2\""), ("plain", "width = nan"),
            ("plain", "glow = \"yes\""), ("plain", "effect = \"glitter\""),
            ("plain", "color = 3"), ("plain", "cols = 2.0"), ("plain", "gap = 1.5"),
            ("plain", "volume = inf"), ("plain", "path = 1"),
            ("plain", "edge = \"middle\""), ("plain", "intensity = \"\""),
            ("plain", "speed = 0"), ("plain", "speed = -1"), ("plain", "speed = nan"), ("plain", "noop = false"),
            ("plain", "noop = 1"), ("plain", "keys = 3"),
            ("plain", "pets = \"ghost\""), ("plain", "apps = \"x\""),
            ("optional", "cols = \"2\""), ("optional", "width = nan"),
            ("optional", "width = -inf"), ("optional", "edge = \"middle\""),
            ("optional", "theme = \"nope\""),
        ]
        for (section, line) in lines {
            let toml = "[\(section)]\n\(line)"
            XCTAssertEqual(decode(toml, seed: seed), seed, line)
            XCTAssertEqual(try errors(toml).count, 1, line)
        }
    }

    /// `inf` past a bound is an ordinary out-of-range number.
    func testInfinityClampsToABound() throws {
        XCTAssertEqual(decode("[plain]\nwidth = inf").ring.width, 30)
        XCTAssertEqual(decode("[plain]\nwidth = -inf").ring.width, 0.5)
        XCTAssertEqual(try errors("[plain]\nwidth = inf").count, 1)
    }

    /// A refusal by the app's own conversion keeps the seed, and `decode` reports it,
    /// because the declaration has nothing against the value.
    func testOnlyDecodeReportsARefusal() throws {
        struct Root: Equatable {
            var color = HexColor(0x123456)
            var tint: HexColor?
            var font = "seed"
            var id: UInt8 = 7
            var width: Float = 7
            var tags: [String: HexColor] = [:]
        }
        let spec = ConfigSchema.Spec<Root>(title: "t", sections: [
            .init("", fields: [
                .string("color", \.color, default: "red", parse: parseColorToken)
                    .hint { $0.isEmpty ? nil : "write a color name or #RRGGBB" },
                .string("tint", \.tint, parse: parseColorToken),
                .string("font", \.font, domain: ["mono"], default: "mono") { $0 == "any" ? $0 : nil },
                .int("id", \.id, default: 1),
                .number("width", \.width, default: 1),
            ]),
            .map("tags", \.tags, entry: .string("<name>", \.self, parse: parseColorToken)),
        ])
        func check(
            _ toml: String, decode: String? = nil, validate: String? = nil, line: UInt = #line
        ) throws {
            let tree = try Toml.parse(toml)
            var root = Root()
            XCTAssertEqual(spec.decode(tree, into: &root).map(\.message),
                           decode.map { [$0] } ?? [], line: line)
            XCTAssertEqual(root, Root(), line: line)
            XCTAssertEqual(spec.validate(tree).map(\.message),
                           validate.map { [$0] } ?? [], line: line)
        }
        try check("color = \"bluish\"",
                  decode: "color: 'bluish' is not accepted: write a color name or #RRGGBB")
        try check("color = \"\"", decode: "color: '' is not accepted")
        try check("tint = \"bluish\"", decode: "tint: 'bluish' is not accepted")
        try check("id = 300", decode: "id: 300 is not accepted")
        try check("width = 1e300", decode: "width: 1e+300 is not accepted")
        try check("tags = { a = \"bluish\" }", decode: "tags.a: 'bluish' is not accepted")
        try check("color = 3", validate: "color: expected string, so the default is used")
        try check("font = \"serif\"", validate: "font: 'serif' not in [mono]")

        var root = Root()
        let refused = spec.decode(["id": .int(300)], into: &root)
        XCTAssertEqual(refused.map(\.rule), [.refused(key: "id")])
    }

    /// The report names the value `decode` used, whatever the key is declared as.
    func testTheReportSaysWhatIsUsed() throws {
        struct Root: Equatable {
            var plain = 7.0, optional: Double?, id = 7, count: Int?, name = "seed", names = ["seed"]
        }
        let spec = ConfigSchema.Spec<Root>(title: "t", sections: [.init("", fields: [
            .number("plain", \.plain, min: 0.5, max: 9, above: 0, default: 7),
            .number("optional", \.optional, min: -1, max: 9),
            .int("id", \.id, min: 0, max: 9, default: 7),
            .int("count", \.count, min: 1),
            .string("name", \.name, default: "seed"),
            .strings("names", \.names, default: ["seed"]),
            .schemaOnly("own", .scalar(.integer), min: 0, default: .int(1)),
            .init(key: "custom", kind: .scalar(.integer), apply: { _, _ in true }, def: .int(1), min: 0),
        ])])
        func check(_ toml: String, _ report: String, line: UInt = #line, _ change: (inout Root) -> Void = { _ in }) throws {
            let tree = try Toml.parse(toml)
            var root = Root(), want = Root()
            change(&want)
            XCTAssertEqual(spec.decode(tree, into: &root), [], line: line)
            XCTAssertEqual(root, want, line: line)
            XCTAssertEqual(spec.validate(tree).map(\.message), [report], line: line)
        }
        try check("id = -5", "id: must be ≥ 0 (got -5), so 0 is used") { $0.id = 0 }
        try check("id = 10", "id: must be ≤ 9 (got 10), so 9 is used") { $0.id = 9 }
        try check("count = 0", "count: must be ≥ 1 (got 0), so 1 is used") { $0.count = 1 }
        try check("plain = 0.2", "plain: must be ≥ 0.5 (got 0.2), so 0.5 is used") { $0.plain = 0.5 }
        try check("plain = inf", "plain: must be ≤ 9 (got inf), so 9 is used") { $0.plain = 9 }
        try check("optional = -2", "optional: must be ≥ -1 (got -2), so -1 is used") { $0.optional = -1 }
        try check("plain = 0", "plain: must be > 0 (got 0), so the default is used")
        try check("plain = nan", "plain: expected finite number, so the default is used")
        try check("id = \"a\"", "id: expected integer, so the default is used")
        try check("names = \"a\"", "names: expected array of strings, so the default is used")
        try check("count = \"a\"", "count: expected integer, so it is ignored")
        try check("names = [\"a\", 1]", "names[1]: expected string, so it is ignored") { $0.names = ["a"] }
        // Whoever reads the key decides, and the report does not guess.
        try check("own = -1", "own: must be ≥ 0 (got -1)")
        try check("own = \"a\"", "own: expected integer")
        try check("custom = -1", "custom: must be ≥ 0 (got -1)")
        try check("custom = \"a\"", "custom: expected integer, so the default is used")
    }

    func testAHintReplacesTheListOfNames() throws {
        struct Root { var theme = "", pets: [String] = [] }
        let spec = ConfigSchema.Spec<Root>(title: "t", sections: [.init("", fields: [
            .string("theme", \.theme, domain: canonicalThemeNames, default: "nord")
                .hint { themeNameHint($0) },
            .strings("pets", \.pets, domain: ["chomp", "ghost"], default: [])
                .hint { $0 == "gost" ? "did you mean 'ghost'?" : nil },
        ])])
        func messages(_ toml: String) throws -> [String] {
            spec.validate(try Toml.parse(toml)).map(\.message)
        }
        XCTAssertEqual(try messages("theme = \"drakula\""),
                       ["theme: 'drakula' is not accepted: did you mean 'dracula'?"])
        let retired = try XCTUnwrap(try messages("theme = \"catppuccin-latte\"").first)
        XCTAssertTrue(retired.hasPrefix(
            "theme: 'catppuccin-latte' is not accepted: retired from the sill catalog in v1.36.0"), retired)
        XCTAssertEqual(try messages("theme = \"Dracula\"\npets = [\"gost\", \"ghost\", \"cat\"]"),
                       ["pets[0]: 'gost' is not accepted: did you mean 'ghost'?",
                        "pets[2]: 'cat' not in [chomp, ghost]"])
    }

    func testListsDropOnlyTheBadElement() throws {
        let toml = "[plain]\npets = [\"chomp\", \"cat\", 3]\ntags = [\"green\", \"BLUE\"]"
        let got = decode(toml)
        XCTAssertEqual(got.pets, [.chomp])
        XCTAssertEqual(got.tags, ["blue"])
        XCTAssertEqual(Set(try errors(toml).map(\.pathString)),
                       ["plain.pets[1]", "plain.pets[2]", "plain.tags[0]"])
        XCTAssertEqual(decode("[plain]\nkeys = [\"a\", 1, \"b\"]").keys, ["a", "b"])
    }

    /// halo's `color-cycle-ms = 2500.5` was reported as "expected integer" and used
    /// all the same, because its own `apply` read a double.
    func testAnApplyNeverSeesAValueOfAnotherType() throws {
        let field = ConfigSchema.Field<Double>(key: "ms", kind: .scalar(.integer), apply: {
            $0 = $1.asDouble ?? -1
            return true
        })
        let spec = ConfigSchema.Spec(title: "t", sections: [.init("", fields: [field])])
        var seconds = 3.0
        XCTAssertEqual(spec.decode(["ms": .double(2500.5)], into: &seconds), [])
        XCTAssertEqual(seconds, 3)
        XCTAssertEqual(spec.decode(["ms": .int(2500)], into: &seconds), [])
        XCTAssertEqual(seconds, 2500)
    }

    func testNamesMatchLooselyAndAreWrittenInTheDomainSpelling() {
        let got = decode("[plain]\neffect = \" Neon-X \"\nedge = \" left-side \"\npets = [\"GHOST\"]\n[optional]\ntheme = \"Dracula\"")
        XCTAssertEqual(got.ring.effect, "neon", "outside the domain: the seed")
        XCTAssertEqual(got.edge, .leftSide)
        XCTAssertEqual(got.pets, [.ghost])
        XCTAssertEqual(got.themeOpt, "dracula")
    }

    func testSchemaCarriesWhatTheBuilderWasGiven() throws {
        let data = Data(makeSpec().jsonSchema().utf8)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let sections = try XCTUnwrap(json["properties"] as? [String: Any])
        func field(_ section: String, _ key: String) throws -> NSDictionary {
            let table = try XCTUnwrap(sections[section] as? [String: Any])
            let fields = try XCTUnwrap(table["properties"] as? [String: Any])
            return try XCTUnwrap(fields[key] as? NSDictionary)
        }
        XCTAssertEqual(try field("plain", "width"),
                       ["type": "number", "minimum": 0.5, "maximum": 30, "default": 3,
                        "description": "Ring width."])
        XCTAssertEqual(try field("plain", "gap"),
                       ["type": "integer", "minimum": 0, "maximum": 1000, "default": 0])
        XCTAssertEqual(try field("plain", "pets"),
                       ["type": "array", "default": [String](),
                        "items": ["type": "string", "enum": ["chomp", "ghost"]]])
        XCTAssertEqual(try field("plain", "speed"),
                       ["type": "number", "exclusiveMinimum": 0, "default": 1])
        XCTAssertEqual(try field("plain", "bespoke"),
                       ["type": "integer", "minimum": 1, "maximum": 9, "default": 5])
        let edge = try field("plain", "edge")
        XCTAssertEqual(edge["enum"] as? [String], ["top", "bottom", "Left-Side"])
        XCTAssertEqual(edge["default"] as? String, "bottom")
        XCTAssertNotNil(edge["x-taplo"])
        XCTAssertEqual(try field("optional", "cols"),
                       ["type": "integer", "minimum": 1, "maximum": 12])
    }
}
