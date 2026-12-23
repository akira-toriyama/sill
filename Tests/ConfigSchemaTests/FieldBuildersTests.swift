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
            ("plain", "speed = 0"), ("plain", "speed = nan"), ("plain", "noop = false"),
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
        var narrow: Float = 7
        XCTAssertFalse(ConfigSchema.Field<Float>.number("f", \.self, default: 7)
            .take(.double(1e300), into: &narrow))
        XCTAssertEqual(narrow, 7, "1e300 is infinite as a Float, and there is no bound")
    }

    func testAParseRefusalKeepsTheSeedAndIsNotReported() throws {
        var seed = Settings()
        seed.tintOpt = HexColor(0x123456)
        let toml = "[plain]\ncolor = \"bluish\"\npeek = \" \"\n[optional]\ntint = \"bluish\""
        XCTAssertEqual(decode(toml, seed: seed), seed)
        XCTAssertEqual(try errors(toml), [])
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
        var seconds = 3.0
        XCTAssertFalse(field.take(.double(2500.5), into: &seconds))
        XCTAssertEqual(seconds, 3)
        XCTAssertTrue(field.take(.int(2500), into: &seconds))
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
