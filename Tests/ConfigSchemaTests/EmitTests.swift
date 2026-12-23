import Foundation
import XCTest
import ConfigSchema

/// The emitted Draft-07 schema, feature by feature. The expected JSON is written
/// out, so a change in the lowering is a visible change here and not only in the
/// schema files the apps commit.
final class EmitTests: XCTestCase {

    private struct Root {
        var words: [String: [String]] = [:]
        var ids: [String: Int] = [:]
        var themes: [String: Root2] = [:]
        var rows: [Root2] = []
    }
    private struct Root2 { var vars: [String: Int] = [:]; var inner: [Root2] = [] }
    private typealias Section = ConfigSchema.Section<Root>

    private func schema(_ sections: [Section], comment: String? = nil) -> String {
        ConfigSchema.Spec(title: "t", comment: comment, sections: sections).jsonSchema()
    }

    /// Compare the schema of `sections` at `path` (keys of the JSON) with `want`.
    private func check(
        _ sections: [Section], at path: String..., is want: String, line: UInt = #line
    ) throws {
        var got = try JSONSerialization.jsonObject(with: Data(schema(sections).utf8))
        for key in path { got = try XCTUnwrap((got as? [String: Any])?[key], key, line: line) }
        let expected = try JSONSerialization.jsonObject(with: Data(want.utf8))
        XCTAssertEqual(got as? NSDictionary, expected as? NSDictionary, line: line)
    }

    func testTheRootIsAStrictTable() throws {
        let sections = [Section("", doc: "Top.", fields: [
            .schemaOnly("view", domain: ["tree", "grid"], enumDocs: ["Sidebar.", nil]).required(),
        ])]
        try check(sections, is: """
        {"$schema": "http://json-schema.org/draft-07/schema#", "title": "t",
         "type": "object", "additionalProperties": false, "description": "Top.",
         "required": ["view"],
         "properties": {"view": {"type": "string", "enum": ["tree", "grid"],
           "x-taplo": {"docs": {"enumValues": ["Sidebar.", null]}}}}}
        """)
        XCTAssertTrue(schema([], comment: "Regenerate.").contains(#""$comment" : "Regenerate.""#))
    }

    func testEveryKindOfField() throws {
        try check([Section("s", fields: [
            .schemaOnly("i", .scalar(.integer), min: 1, max: 12, default: .int(4), doc: "I."),
            .schemaOnly("n", .scalar(.number), above: 0, default: .number(0.5)),
            .schemaOnly("b", .scalar(.boolean), default: .bool(true)),
            .schemaOnly("l", .stringArray(item: ["a", "b"]), default: .stringArray(["a"])),
            .schemaOnly("free", .stringArray(item: nil), doc: ""),
            .schemaOnly("either", .stringOrStringArray),
            .schemaOnly("only-true", .constTrue),
            .rejected("old", "Write `new`."),
        ])], at: "properties", "s", is: """
        {"type": "object", "additionalProperties": false, "properties": {
          "i": {"type": "integer", "minimum": 1, "maximum": 12, "default": 4, "description": "I."},
          "n": {"type": "number", "exclusiveMinimum": 0, "default": 0.5},
          "b": {"type": "boolean", "default": true},
          "l": {"type": "array", "items": {"type": "string", "enum": ["a", "b"]}, "default": ["a"]},
          "free": {"type": "array", "items": {"type": "string"}},
          "either": {"oneOf": [{"type": "string"}, {"type": "array", "items": {"type": "string"}}]},
          "only-true": {"const": true}}}
        """)
    }

    func testDottedHeadersNestAndSectionsShareATable() throws {
        try check([
            Section("cast.overlay", required: true, doc: "Overlay.", fields: [.schemaOnly("on")]),
            Section("cast.overlay", required: true, fields: []),
            Section("cast", doc: "Cast.", fields: [.schemaOnly("button")]),
            Section("cast", doc: "Ignored: the table has a doc.", fields: [.schemaOnly("theme")]),
            .rows("cast.cursor.rule", row: ConfigSchema.Table<Root2>(fields: [.schemaOnly("name")])),
        ], at: "properties", is: """
        {"cast": {"type": "object", "additionalProperties": false, "description": "Cast.",
          "required": ["overlay"], "properties": {
            "button": {"type": "string"}, "theme": {"type": "string"},
            "overlay": {"type": "object", "additionalProperties": false, "description": "Overlay.",
              "properties": {"on": {"type": "string"}}},
            "cursor": {"type": "object", "additionalProperties": false, "properties": {
              "rule": {"type": "array", "items": {"type": "object", "additionalProperties": false,
                "properties": {"name": {"type": "string"}}}}}}}}}
        """)
    }

    func testRowsRulesAndHints() throws {
        let inner = ConfigSchema.Table<Root2>(doc: "An override.", fields: [
            ConfigSchema.Field<Root2>.schemaOnly("id").required(),
        ])
        let row = ConfigSchema.Table<Root2>(
            doc: "A binding.",
            rules: [
                .anyOfRequired(["a", "b"]), .oneOfRequired(["c", "d"]),
                .forbidsTogether(["a", "b", "c"]),
                .dependency(key: "a", needs: "b"), .dependency(key: "a", needs: "c"),
            ],
            initKeys: ["a"], constraints: ["Names are unique."],
            fields: [.schemaOnly("a").required(), .schemaOnly("b"), .schemaOnly("c"), .schemaOnly("d")],
            sections: [
                .rows("inner", \.inner, seed: Root2(), required: true, nonEmpty: true, row: inner),
                .map("vars", \.vars, nonEmpty: true, entry: .int("<name>", \.self)),
            ])
        try check([.rows("rows", \.rows, seed: Root2(), doc: "The bindings.", row: row)],
                  at: "properties", "rows", is: """
        {"type": "array", "description": "The bindings.", "items": {
          "type": "object", "additionalProperties": false, "description": "A binding.",
          "required": ["a", "inner"],
          "dependencies": {"a": ["b", "c"]},
          "allOf": [
            {"anyOf": [{"required": ["a"]}, {"required": ["b"]}]},
            {"oneOf": [{"required": ["c"]}, {"required": ["d"]}]},
            {"not": {"required": ["a", "b"]}}, {"not": {"required": ["a", "c"]}},
            {"not": {"required": ["b", "c"]}}],
          "x-taplo": {"initKeys": ["a"]}, "x-constraints": ["Names are unique."],
          "properties": {
            "a": {"type": "string"}, "b": {"type": "string"},
            "c": {"type": "string"}, "d": {"type": "string"},
            "inner": {"type": "array", "minItems": 1, "items": {
              "type": "object", "additionalProperties": false, "description": "An override.",
              "required": ["id"], "properties": {"id": {"type": "string"}}}},
            "vars": {"type": "object", "minProperties": 1,
              "additionalProperties": {"type": "integer"}}}}}
        """)
    }

    func testOpenMaps() throws {
        try check([
            .map("words", \.words, doc: "Synonyms.", entry: .strings("<word>", \.self, doc: "Its words.")),
            .map("ids", \.ids, keyPattern: "^[a-z]+$", entry: .int("<name>", \.self, min: 1, max: 255)),
            Section("themes", doc: "Themes.", fields: [.schemaOnly("name")]),
            .tables("themes", \.themes, seed: Root2(), table: .init(doc: "A palette.", fields: [.schemaOnly("bg")])),
        ], at: "properties", is: """
        {"words": {"type": "object", "description": "Synonyms.", "additionalProperties":
           {"type": "array", "items": {"type": "string"}, "description": "Its words."}},
         "ids": {"type": "object", "additionalProperties": false, "patternProperties":
           {"^[a-z]+$": {"type": "integer", "minimum": 1, "maximum": 255}}},
         "themes": {"type": "object", "description": "Themes.",
           "properties": {"name": {"type": "string"}},
           "additionalProperties": {"type": "object", "additionalProperties": false,
             "description": "A palette.", "properties": {"bg": {"type": "string"}}}}}
        """)
    }

    /// The bytes matter: every app commits this text and compares it in CI.
    func testTheTextIsStable() {
        let sections = [Section("s", fields: [
            .schemaOnly("n", .scalar(.number), min: 0.1, max: 30, default: .number(0.9)),
        ])]
        let text = schema(sections)
        XCTAssertEqual(text, schema(sections))
        XCTAssertTrue(text.hasSuffix("}\n"))
        XCTAssertFalse(text.contains(#"\/"#))
        XCTAssertTrue(text.contains(#""maximum" : 30"#))
        XCTAssertFalse(text.contains("30.0"))
        XCTAssertTrue(text.contains(#""default" : 0.90000000000000002"#))
        XCTAssertTrue(text.contains(#""minimum" : 0.10000000000000001"#))
    }
}
