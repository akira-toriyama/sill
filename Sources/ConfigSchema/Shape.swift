// Shape — what a `Table` allows, with `Root` erased.
//
// Rows of different types nest in one spec, so the emitter and the validator
// cannot walk `Table<Root>` itself. Both walk this instead, and it is built in
// one place (`Table.shape`), which is why the editor and `validate` agree.
// Dotted headers fold here: `[cast.overlay]` becomes the child `overlay` of the
// child `cast`.

import Foundation
import Toml

struct FieldShape: Sendable {
    var key: String
    var kind: ConfigSchema.Kind
    /// Meaningful for a string only; a list carries its domain in `kind`.
    var domain: [String]?
    var enumDocs: [String?]?
    var def: ConfigSchema.DefaultValue?
    var min: Double?
    var max: Double?
    var above: Double?
    var doc: String?
    var required = false
    /// Known, and wrong: the schema leaves it out, and `validate` answers with `doc`.
    var rejected = false
    /// `decode` turns a number past `min` or `max` into that bound. Only the number
    /// builders promise it: an `apply` of the app's own may do something else.
    var clamps = false
    /// Nothing here decodes the key (`schemaOnly`), so no report says what became of
    /// its value.
    var isReadByApp = false
    var hint: (@Sendable (String) -> String?)?
}

struct TableShape: Sendable {
    var doc: String?
    var fields: [FieldShape] = []
    var children: [String: Child] = [:]
    /// Keys and children, in the order they were declared.
    var required: [String] = []
    var rules: [ConfigSchema.CrossFieldRule] = []
    var initKeys: [String] = []
    var constraints: [String] = []
    /// What the names nobody declared may hold. Without it they are unknown keys.
    var open: OpenShape?

    enum Child: Sendable {
        case table(TableShape)
        case rows(RowsShape)
    }

    var names: Set<String> { Set(fields.map(\.key)).union(children.keys) }

    func table(at path: [String]) -> TableShape? {
        var here = self
        for name in path {
            guard case .table(let next)? = here.children[name] else { return nil }
            here = next
        }
        return here
    }
}

struct RowsShape: Sendable {
    var doc: String?
    var row: TableShape
    var nonEmpty: Bool
}

struct OpenShape: Sendable {
    /// A regular expression every name has to match.
    var keyPattern: String?
    var entry: Entry
    var nonEmpty: Bool

    indirect enum Entry: Sendable {
        case table(TableShape)
        /// Its `key` is a placeholder.
        case field(FieldShape)
    }

    /// A pattern that does not compile admits nothing, like the schema it is
    /// emitted into.
    func admits(_ name: String) -> Bool {
        guard let keyPattern else { return true }
        return name.range(of: keyPattern, options: .regularExpression) != nil
    }
}

enum SectionShape: Sendable {
    case table(TableShape)
    case rows(RowsShape)
    case open(OpenShape, doc: String?)
}

extension ConfigSchema.Table {
    var shape: TableShape {
        var shape = TableShape(
            doc: doc, fields: fields.map(\.shape),
            required: fields.filter(\.shape.required).map(\.key),
            rules: rules, initKeys: initKeys, constraints: constraints)
        for section in sections {
            shape.add(section.content, at: section.path[...], required: section.required)
        }
        return shape
    }
}

private extension TableShape {
    /// The preconditions catch a spec that contradicts itself. A spec is written
    /// in code, so the first test that touches one reports it.
    mutating func add(_ section: SectionShape, at path: ArraySlice<String>, required isRequired: Bool) {
        guard let name = path.first else {
            switch section {
            case .table(let table):
                doc = doc ?? table.doc
                fields += table.fields
                required += table.required
                rules += table.rules
                constraints += table.constraints
            case .open(let map, let mapDoc):
                precondition(open == nil, "two open maps in one table")
                doc = doc ?? mapDoc
                open = map
            case .rows:
                preconditionFailure("rows need a header")
            }
            return
        }
        if path.count == 1 {
            // Draft-07 refuses a `required` list that names a key twice.
            if isRequired && !required.contains(name) { required.append(name) }
            if case .rows(let rows) = section {
                precondition(children[name] == nil, "[[\(name)]] is declared twice")
                children[name] = .rows(rows)
                return
            }
        }
        var child = TableShape()
        switch children[name] {
        case .table(let known)?: child = known
        case .rows?: preconditionFailure("[\(name)] is declared as rows too")
        case nil: break
        }
        child.add(section, at: path.dropFirst(), required: isRequired)
        children[name] = .table(child)
    }
}
