// Decode — a parsed file into the app's config struct, and the section kinds
// that hold any number of entries.
//
// Each entry is decoded into a value of its own, starting from `seed`, by the
// same `Table` and `Field`s a plain section uses. `finish` then turns it into
// what the config stores, or refuses it.

import Foundation
import Toml

public extension ConfigSchema.Spec {
    /// Fill `root` from `Toml.parse`'s tree. A key the file does not hold, or holds
    /// with a value it cannot use, keeps what `root` was seeded with.
    ///
    /// Returns what only the app's own code could find: a value that `parse:` or an
    /// `apply` refused, what `finish` reported, and the entries that lost their name
    /// to another one. Everything else that is wrong with the file is in `validate`.
    func decode(
        _ tree: [String: Toml.Value], into root: inout Root
    ) -> [ValidationError] {
        table.decode(tree, into: &root)
    }
}

public extension ConfigSchema.Table {
    /// Decode one table outside a spec: a row the app built itself, for example.
    /// The caller decides what a broken rule or a missing key means for it.
    func decode(
        _ table: [String: Toml.Value], into root: inout Root
    ) -> [ValidationError] {
        var errors: [ValidationError] = []
        _ = read(table, into: &root, at: [], &errors)
        return errors
    }
}

extension ConfigSchema {
    /// One row, or one named entry of an open map, as `finish` sees it.
    public struct Entry {
        public let path: [Toml.PathSegment]
        /// What the file says, before the decode. This is where a key that needs
        /// more than a `Field` is read.
        public let value: Toml.Value
        var notes: [(key: String?, text: String)] = []

        /// The name the user picked (`"com.apple.Safari"`), or `"[2]"` for a row.
        public var name: String { path.last?.description ?? "" }

        public subscript(key: String) -> Toml.Value? { value.asTable?[key] }

        /// Tell the user something about this entry, or about one `key` of it. The
        /// path is put in front, and the place in the file is that of the key.
        /// A refused entry is reported as dropped, a kept one as noted.
        public mutating func report(_ message: String, at key: String? = nil) {
            notes.append((key, message))
        }
    }
}

// MARK: - Entries

public extension ConfigSchema.Section {

    /// `[[header]]`. The rows are appended to the property in file order, so two
    /// headers can fill one list.
    ///
    /// - Parameter finish: answers nil to drop the row. Say why with
    ///   `Entry.report`; a drop without a report is silent.
    static func rows<Row, Element>(
        _ header: String, _ property: WritableKeyPath<Root, [Element]>, seed: Row,
        required: Bool = false, nonEmpty: Bool = false, doc: String? = nil,
        row table: ConfigSchema.Table<Row>,
        finish: @escaping (Row, inout ConfigSchema.Entry) -> Element?
    ) -> Self {
        let shape = RowsShape(doc: doc, row: table.shape, nonEmpty: nonEmpty)
        return Self(header, .rows(shape), required: required) { value, root, path, _, errors in
            guard let rows = value.asRows else { return false }
            for (index, row) in rows.enumerated() {
                let element = table.entry(row, seed, at: path + [.index(index)], &errors, finish)
                if let element { root[keyPath: property].append(element) }
            }
            return true
        }
    }

    static func rows<Row>(
        _ header: String, _ property: WritableKeyPath<Root, [Row]>, seed: Row,
        required: Bool = false, nonEmpty: Bool = false, doc: String? = nil,
        row table: ConfigSchema.Table<Row>
    ) -> Self {
        rows(header, property, seed: seed, required: required, nonEmpty: nonEmpty,
             doc: doc, row: table) { row, _ in row }
    }

    /// `[[header]]` for the schema and `validate` alone: the app reads the rows
    /// itself, with `Table.decode` for the keys that need no grammar.
    static func rows<Row>(
        _ header: String, required: Bool = false, nonEmpty: Bool = false,
        doc: String? = nil, row table: ConfigSchema.Table<Row>
    ) -> Self {
        let shape = RowsShape(doc: doc, row: table.shape, nonEmpty: nonEmpty)
        return Self(header, .rows(shape), required: required) { value, _, _, _, _ in
            value.asRows != nil
        }
    }

    /// `[header.<name>]`: one table for each name the user picks, beside whatever
    /// else `[header]` declares.
    ///
    /// - Parameters:
    ///   - keyPattern: a regular expression every name has to match.
    ///   - finish: answers the entry with the key it is stored under, or nil to
    ///     drop it. When two names get the same key, the one that sorts first is
    ///     kept and the other is reported.
    static func tables<Row, Key: Hashable, Value>(
        _ header: String, _ property: WritableKeyPath<Root, [Key: Value]>, seed: Row,
        keyPattern: String? = nil, required: Bool = false, nonEmpty: Bool = false,
        doc: String? = nil, table: ConfigSchema.Table<Row>,
        finish: @escaping (Row, inout ConfigSchema.Entry) -> (Key, Value)?
    ) -> Self {
        let shape = OpenShape(keyPattern: keyPattern, entry: .table(table.shape), nonEmpty: nonEmpty)
        return open(header, property, shape, required: required, doc: doc) { value, path, errors in
            guard let value = value.asTable else { return nil }
            return table.entry(value, seed, at: path, &errors, finish)
        }
    }

    static func tables<Row>(
        _ header: String, _ property: WritableKeyPath<Root, [String: Row]>, seed: Row,
        keyPattern: String? = nil, required: Bool = false, nonEmpty: Bool = false,
        doc: String? = nil, table: ConfigSchema.Table<Row>
    ) -> Self {
        tables(header, property, seed: seed, keyPattern: keyPattern, required: required,
               nonEmpty: nonEmpty, doc: doc, table: table) { row, entry in (entry.name, row) }
    }

    /// `[header]` with a plain value under each name the user picks. An inline
    /// table (`when = { a = 1 }`) is the same thing.
    ///
    /// - Parameters:
    ///   - entry: how one value is read, as a field of the value itself:
    ///     `.string("<name>", \.self)`. Its key is a placeholder.
    ///   - finish: as in `tables`.
    static func map<Item, Key: Hashable, Value>(
        _ header: String, _ property: WritableKeyPath<Root, [Key: Value]>,
        keyPattern: String? = nil, required: Bool = false, nonEmpty: Bool = false,
        doc: String? = nil, entry field: ConfigSchema.Field<Item?>,
        finish: @escaping (Item, inout ConfigSchema.Entry) -> (Key, Value)?
    ) -> Self {
        let shape = OpenShape(keyPattern: keyPattern, entry: .field(field.shape), nonEmpty: nonEmpty)
        return open(header, property, shape, required: required, doc: doc) { value, path, errors in
            var item: Item?
            guard field.take(value, into: &item, at: path, &errors), let item else { return nil }
            return finished(item, value, at: path, &errors, finish)
        }
    }

    static func map<Value>(
        _ header: String, _ property: WritableKeyPath<Root, [String: Value]>,
        keyPattern: String? = nil, required: Bool = false, nonEmpty: Bool = false,
        doc: String? = nil, entry field: ConfigSchema.Field<Value?>
    ) -> Self {
        map(header, property, keyPattern: keyPattern, required: required,
            nonEmpty: nonEmpty, doc: doc, entry: field) { value, entry in (entry.name, value) }
    }

    /// Names are visited sorted, because a TOML table has no order of its own and
    /// a collision must not depend on the hash seed.
    private static func open<Key: Hashable, Value>(
        _ header: String, _ property: WritableKeyPath<Root, [Key: Value]>,
        _ shape: OpenShape, required: Bool, doc: String?,
        read: @escaping (Toml.Value, [Toml.PathSegment], inout [ValidationError]) -> (Key, Value)?
    ) -> Self {
        Self(header, .open(shape, doc: doc), required: required) { value, root, path, names, errors in
            guard let table = value.asTable else { return false }
            let declared = names()
            var holders: [Key: String] = [:]
            for name in table.keys.sorted() where !declared.contains(name) && shape.admits(name) {
                guard let value = table[name],
                      let (key, decoded) = read(value, path + [.key(name)], &errors)
                else { continue }
                if let holder = holders[key] {
                    errors.append(ValidationError(
                        path + [.key(name)], .dropped,
                        "means the same as '\(holder)', which is kept"))
                } else {
                    holders[key] = name
                    root[keyPath: property][key] = decoded
                }
            }
            return true
        }
    }
}

// MARK: - One table

extension ConfigSchema.Table {
    /// Answers whether the table has every required key and keeps its rules, both as
    /// written and without the keys whose value was refused. The caller throws `root`
    /// away when it does not.
    func read(
        _ table: [String: Toml.Value], into root: inout Root,
        at path: [Toml.PathSegment], _ errors: inout [ValidationError]
    ) -> Bool {
        var usable = table
        for field in fields {
            guard let value = table[field.key] else { continue }
            if !field.take(value, into: &root, at: path + [.key(field.key)], &errors) {
                usable[field.key] = nil
            }
        }
        for section in sections {
            guard let value = table.value(at: section.path) else { continue }
            let isUsed = section.read(value, &root, path + section.path.map { .key($0) },
                                      { shape.table(at: section.path)?.names ?? [] }, &errors)
            if !isUsed, section.path.count == 1 { usable[section.path[0]] = nil }
        }
        return fields.allSatisfy { !$0.shape.required || usable[$0.key] != nil }
            && sections.allSatisfy {
                !$0.required || $0.path.count != 1 || usable[$0.path[0]] != nil
            }
            && rules.allSatisfy { $0.holds(in: table) && $0.holds(in: usable) }
    }

    func entry<Out>(
        _ table: [String: Toml.Value], _ seed: Root,
        at path: [Toml.PathSegment], _ errors: inout [ValidationError],
        _ finish: (Root, inout ConfigSchema.Entry) -> Out?
    ) -> Out? {
        var row = seed
        guard read(table, into: &row, at: path, &errors) else { return nil }
        return finished(row, .table(table), at: path, &errors, finish)
    }
}

private func finished<Row, Out>(
    _ row: Row, _ value: Toml.Value,
    at path: [Toml.PathSegment], _ errors: inout [ValidationError],
    _ finish: (Row, inout ConfigSchema.Entry) -> Out?
) -> Out? {
    var entry = ConfigSchema.Entry(path: path, value: value)
    let out = finish(row, &entry)
    errors += entry.notes.map { note in
        ValidationError(path + (note.key.map { [.key($0)] } ?? []),
                        out == nil ? .dropped : .noted, note.text)
    }
    return out
}

extension ConfigSchema.Field {
    /// Answers whether the value was used. Only a refusal that `validate` cannot see
    /// is added to `errors`.
    func take(
        _ value: Toml.Value, into root: inout Root,
        at path: [Toml.PathSegment], _ errors: inout [ValidationError]
    ) -> Bool {
        if !shape.rejected, shape.mismatch(value) == nil, apply(&root, value) { return true }
        var known: [ValidationError] = []
        shape.validate(value, at: path, &known)
        if known.isEmpty { errors.append(shape.refusal(of: value, at: path)) }
        return false
    }
}

extension Toml.Value {
    /// `[[x]]` rows, or the same rows written inline (`x = [{ … }, { … }]`), which
    /// the emitted schema cannot tell apart.
    var asRows: [[String: Toml.Value]]? {
        switch self {
        case .arrayOfTables(let rows): return rows.map(\.fields)
        case .array(let items):
            let rows = items.compactMap(\.asTable)
            return rows.count == items.count ? rows : nil
        default: return nil
        }
    }
}

private extension [String: Toml.Value] {
    func value(at path: [String]) -> Toml.Value? {
        path.reduce(.table(self)) { $0?.asTable?[$1] }
    }
}
