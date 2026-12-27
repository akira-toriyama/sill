// Redefinitions — the names a file defines twice.
//
// TOML does not allow them, and `Toml.parse` does not check: a later value replaces
// the earlier one, and two tables are read as one. `Toml.Annotated.typedTree()` has
// the same rules, but it stops at the first name and does not say where it is.
//
// A name defined twice inside one inline table (`{ a = 1, a = 2 }`, or
// `{ a = 1, a.b = 2 }`) is not found. The document holds the text of such a value,
// not its keys.

import Toml

extension Toml.Annotated {
    /// One report for each place that defines a name again, in the order of the file.
    func redefinitions() -> [ValidationError] {
        let top = Definition(.header, line: 0)
        var errors: [ValidationError] = []
        var line = 1

        func pass(_ text: String) { line += text.unicodeScalars.count { $0 == "\n" } }
        func place(_ raw: String, after leading: String) -> Toml.SourceSpan {
            pass(leading)
            defer { pass(raw) }
            let indentation = raw.unicodeScalars.prefix { $0 == " " || $0 == "\t" }
            return Toml.SourceSpan(line: line, column: indentation.count + 1)
        }
        func add(_ body: Body, to table: Definition, at path: [Toml.PathSegment]) {
            for entry in body.entries {
                let span = place(entry.raw, after: entry.leading)
                let kind = entry.valueText.hasPrefix("{") ? Definition.Kind.inlineTable : .value
                _ = table.define(entry.key, as: kind, at: path, span, &errors)
            }
            pass(body.trailing)
        }

        pass(leading)
        add(root, to: top, at: [])
        for block in blocks {
            let span = place(block.headerRaw, after: block.leading)
            let kind = block.kind == .table ? Definition.Kind.header : .rows
            let (table, path) = top.define(block.path, as: kind, at: [], span, &errors)
            add(block.body, to: table, at: path)
        }
        return errors
    }
}

/// What one name stands for so far.
private final class Definition {
    enum Kind {
        case value, inlineTable
        /// A table that only a deeper header made: `a` in `[a.b]`.
        case implicit
        /// A table that a dotted key made: `a` in `a.b = 1`.
        case dotted
        case header
        /// `[[a]]`. The last row is the one that is open.
        case rows

        var isTable: Bool { self != .value }

        /// Whether TOML lets a name of this kind be `later` as well.
        func allows(_ later: Kind) -> Bool {
            switch (self, later) {
            case (.implicit, .implicit), (.implicit, .dotted), (.implicit, .header),
                 (.dotted, .implicit), (.dotted, .dotted),
                 (.header, .implicit), (.rows, .implicit), (.rows, .rows): true
            default: false
            }
        }
    }

    private var kind: Kind
    private var line: Int
    private var names: [String: Definition] = [:]
    private var lastRow = 0

    init(_ kind: Kind, line: Int) {
        self.kind = kind
        self.line = line
    }

    /// Define `keys`, one inside the other, in this table at `path`. Answers what the
    /// last one stands for, and its path with the rows on the way.
    func define(
        _ keys: [String], as kind: Kind, at path: [Toml.PathSegment],
        _ span: Toml.SourceSpan, _ errors: inout [ValidationError]
    ) -> (Definition, [Toml.PathSegment]) {
        let isHeader = kind == .header || kind == .rows
        var here = self
        var path = path
        // `b.c = 1` can go into a table it may not touch and find a `c` there. That is
        // one mistake, and the inner name says what became of the value.
        var error: ValidationError?
        for (index, key) in keys.enumerated() {
            path.append(.key(key))
            let isLast = index == keys.count - 1
            let kind = isLast ? kind : isHeader ? .implicit : .dotted
            here = here.define(key, as: kind, at: path, span, &error)
            if here.kind == .rows { path.append(.index(here.lastRow)) }
        }
        if let error { errors.append(error) }
        return (here, path)
    }

    private func define(
        _ key: String, as later: Kind, at path: [Toml.PathSegment],
        _ span: Toml.SourceSpan, _ error: inout ValidationError?
    ) -> Definition {
        guard let known = names[key] else {
            let new = Definition(later, line: span.line)
            names[key] = new
            return new
        }
        if known.kind.allows(later) {
            if later == .rows {
                known.lastRow += 1
                known.names = [:]
                known.line = span.line
            } else if known.kind == .implicit, later != .implicit {
                known.kind = later
                known.line = span.line
            }
            return known
        }
        let isAdded = known.kind.isTable && [.implicit, .dotted, .header].contains(later)
        error = ValidationError(
            path, .dropped,
            "defined again, which TOML does not allow: "
                + "this \(isAdded ? "adds to" : "replaces") the one on line \(known.line)")
        error?.span = span
        if isAdded { return known }
        let new = Definition(later, line: span.line)
        names[key] = new
        return new
    }
}
