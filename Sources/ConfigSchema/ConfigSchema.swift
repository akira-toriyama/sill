// ConfigSchema — one declaration of a `config.toml` that decodes it, checks it
// and emits its JSON Schema.
//
// An app writes one `Spec<Root>`: every table, key, row and open map the file
// may hold, and where each lands in the app's config struct. The same value then
// drives
//
//   • `decode(_:into:)`  — fill the struct (Decode.swift)
//   • `validate(_:)`     — report what is wrong with the file (Validator.swift)
//   • `jsonSchema()`     — a Draft-07 schema for the editor, taplo (Emit.swift)
//
// so a key cannot be decoded and unknown to the editor, or the reverse.
// `ConfigFile` (ConfigFile.swift) puts a spec to work on the file itself. The
// first two read the NESTED tree of `Toml.parse`, never the flat one of `parseFlat`,
// which has no nested rows and drops a line it cannot read.
//
// `decode` and `validate` split the reporting between them, and nothing is said
// twice: `validate` reports whatever the declaration alone can judge, `decode`
// returns what only the app's own code (`parse:`, `finish`) could. An app shows
// both.
//
// What stays out: a grammar inside a string, a rule that compares two rows, a
// name reserved by the app. Those belong to `parse:`, to `finish`, or to the app
// after the decode; `Table.constraints` can tell the reader of the schema.
//
// Pure and Foundation-only, depending on `Toml` alone. Vocabularies (theme and
// effect names, app enums) are passed in, so this module stays free of `Palette`.
// How to write a spec, and how to move an older one: docs/config-schema.md.

import Foundation
import Toml

public enum ConfigSchema {

    public enum Scalar: Sendable, Equatable {
        case string, integer, number, boolean
    }

    /// The type of one key's value.
    public enum Kind: Sendable, Equatable {
        case scalar(Scalar)
        /// `item` is the domain of each element, when there is one.
        case stringArray(item: [String]?)
        /// One string, or a list of them.
        case stringOrStringArray
        /// A key whose only meaningful value is `true`.
        case constTrue
    }

    /// The default the schema shows. The value an app really starts from is the
    /// one it seeds `Root` with.
    public enum DefaultValue: Sendable, Equatable {
        case string(String)
        case int(Int)
        case number(Double)
        case bool(Bool)
        case stringArray([String])
    }

    /// A rule about which keys of one table may, or must, stand together. It
    /// looks only at whether a key is written, never at what it says. `decode` does
    /// not count a key whose value it refused.
    public enum CrossFieldRule: Sendable, Equatable {
        /// At least one of these is written.
        case anyOfRequired([String])
        /// Exactly one of these is written.
        case oneOfRequired([String])
        /// At most one of these is written.
        case forbidsTogether([String])
        /// `key` is written only beside `needs`.
        case dependency(key: String, needs: String)
    }

    /// One key: what the file may say, and how it lands in `Root`.
    ///
    /// Build it with a typed builder (FieldBuilders.swift). The initializer is for
    /// a conversion that belongs to one app, and there nothing keeps `kind` and
    /// `apply` in agreement.
    public struct Field<Root> {
        var shape: FieldShape
        let apply: (inout Root, Toml.Value) -> Bool

        public var key: String { shape.key }
        public var def: DefaultValue? { shape.def }

        /// - Parameters:
        ///   - apply: writes the value and answers true, or refuses it, leaves
        ///     `Root` alone and answers false. It is never handed a value that is
        ///     not of `kind`: `validate` reports such a value as unused, so it
        ///     must not be used.
        ///   - enumDocs: the editor's hover text for each value of `domain`, in
        ///     the same order; nil skips one.
        ///   - above: an exclusive lower bound.
        public init(
            key: String, kind: Kind,
            apply: @escaping (inout Root, Toml.Value) -> Bool,
            domain: [String]? = nil, enumDocs: [String?]? = nil,
            def: DefaultValue? = nil,
            min: Double? = nil, max: Double? = nil, above: Double? = nil,
            doc: String? = nil
        ) {
            shape = FieldShape(key: key, kind: kind, domain: domain, enumDocs: enumDocs,
                               def: def, min: min, max: max, above: above, doc: doc)
            self.apply = apply
        }

        /// The table is unusable without this key. A required key has no default,
        /// so the schema stops showing the one its builder was given.
        public func required() -> Self {
            var field = self
            field.shape.required = true
            field.shape.def = nil
            return field
        }

        /// What to tell the user about text this key refuses, in place of the list
        /// of `domain`: the name they probably meant, why a name is gone, what a
        /// `parse:` accepts. In a list, it is asked about each refused element.
        /// Answering nil leaves the report as it is.
        ///
        ///     .string("theme", \.theme, domain: canonicalThemeNames, default: "nord")
        ///         .hint { themeNameHint($0) }
        public func hint(_ hint: @escaping @Sendable (String) -> String?) -> Self {
            var field = self
            field.shape.hint = hint
            return field
        }
    }

    /// The contents of one table: its keys, the tables and rows inside it, and
    /// the rules between its keys.
    ///
    /// A table that lacks a required key, or breaks a rule, is reported by
    /// `validate` and not decoded: a row or a named table is dropped, and the keys
    /// of a `[header]` section keep their seeds. A required key, or one a rule needs,
    /// has to hold a value that can be used. So a decoded row never needs those checks
    /// again.
    public struct Table<Root> {
        let doc: String?
        let rules: [CrossFieldRule]
        let initKeys: [String]
        let constraints: [String]
        let fields: [Field<Root>]
        let sections: [Section<Root>]

        /// - Parameters:
        ///   - initKeys: the keys the editor fills in when it completes a new
        ///     table of this kind.
        ///   - constraints: rules the app enforces itself, in words, for the
        ///     reader of the schema. Nothing here checks them.
        ///   - sections: the tables, rows and maps inside this one, with headers
        ///     relative to it.
        public init(
            doc: String? = nil, rules: [CrossFieldRule] = [],
            initKeys: [String] = [], constraints: [String] = [],
            fields: [Field<Root>] = [], sections: [Section<Root>] = []
        ) {
            self.doc = doc
            self.rules = rules
            self.initKeys = initKeys
            self.constraints = constraints
            self.fields = fields
            self.sections = sections
        }
    }

    /// One header of the file. `init` declares a plain `[header]`; `rows`,
    /// `tables` and `map` (Decode.swift) declare the kinds that hold any number of
    /// entries.
    ///
    /// The header is the dotted path without quotes, and `""` is the scope above
    /// the first header. Sections may share a header: their keys add up, the first
    /// `doc` describes the table, and each is decoded or skipped on its own.
    public struct Section<Root> {
        public let header: String
        /// The keys of a plain `[header]`, empty for the other kinds.
        public let fields: [Field<Root>]
        let path: [String]
        let content: SectionShape
        let required: Bool
        let read: Reader

        /// Answers whether the value could be used, as `Field.apply` does. `names`
        /// answers the keys the table at this header declares elsewhere, which an open
        /// map in the same table must leave alone.
        typealias Reader = (
            _ value: Toml.Value, _ root: inout Root, _ path: [Toml.PathSegment],
            _ names: () -> Set<String>, _ errors: inout [ValidationError]
        ) -> Bool

        init(
            _ header: String, _ content: SectionShape, required: Bool,
            fields: [Field<Root>] = [], read: @escaping Reader
        ) {
            self.header = header
            self.fields = fields
            self.path = header.split(separator: ".").map(String.init)
            self.content = content
            self.required = required
            self.read = read
        }

        /// - Parameter required: the table this header sits in must hold it. Under a
        ///   dotted header (`a.b`), its absence is reported and `[a]` is still decoded.
        public init(
            _ header: String, required: Bool = false, doc: String? = nil,
            rules: [CrossFieldRule] = [], constraints: [String] = [],
            fields: [Field<Root>]
        ) {
            let table = Table(doc: doc, rules: rules, constraints: constraints, fields: fields)
            self.init(header, .table(table.shape), required: required, fields: fields) {
                value, root, path, _, errors in
                guard let value = value.asTable else { return false }
                var decoded = root
                guard table.read(value, into: &decoded, at: path, &errors) else { return false }
                root = decoded
                return true
            }
        }
    }

    /// The whole file.
    public struct Spec<Root> {
        public let title: String
        /// The schema's `$comment`: how to regenerate the file, for example.
        public let comment: String?
        public let sections: [Section<Root>]

        public init(title: String, comment: String? = nil, sections: [Section<Root>]) {
            self.title = title
            self.comment = comment
            self.sections = sections
        }

        var table: Table<Root> { Table(sections: sections) }
    }
}
