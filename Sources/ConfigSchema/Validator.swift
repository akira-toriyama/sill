// Validator — what is wrong with a file, by the declaration alone.
//
// Two agreements hold it in place:
//
//   • with the editor: both walk one `TableShape`, so an unknown top-level table
//     or a key above the first header is an error in both.
//   • with `decode`: a value reported as the wrong type is one `decode` did not
//     use, because both ask `FieldShape.mismatch`, and a name that `decode` accepts
//     is never reported, because both ask `matchName`. The editor is stricter
//     there: JSON Schema cannot ignore case, so it still marks `"Neon"`. A report
//     that says what is used instead says what `decode` does, and is silent where
//     the app does the reading.

import Foundation
import Toml

public extension ConfigSchema.Spec {
    /// Everything wrong with `Toml.parse`'s tree, in a stable order. An empty list
    /// means the file is valid.
    func validate(_ tree: [String: Toml.Value]) -> [ValidationError] {
        var errors: [ValidationError] = []
        table.shape.validate(tree, at: [], &errors)
        return errors
    }
}

private extension TableShape {
    func validate(
        _ table: [String: Toml.Value], at path: [Toml.PathSegment],
        _ errors: inout [ValidationError]
    ) {
        let names = self.names
        for name in table.keys.sorted() where !names.contains(name) {
            if let value = table[name] { validate(undeclared: name, value, at: path, &errors) }
        }
        for name in required where table[name] == nil {
            errors.append(ValidationError(
                path, .requiredMissing(key: name), "required key '\(name)' is missing"))
        }
        for field in fields {
            if let value = table[field.key] {
                field.validate(value, at: path + [.key(field.key)], &errors)
            }
        }
        for rule in rules {
            if let (kind, text) = rule.violation(in: table) {
                errors.append(ValidationError(path, kind, text))
            }
        }
        for name in children.keys.sorted() {
            guard let value = table[name], let child = children[name] else { continue }
            let here = path + [.key(name)]
            switch child {
            case .table(let shape): shape.validate(value, at: here, &errors)
            case .rows(let rows): rows.validate(value, named: name, at: here, &errors)
            }
        }
        if let open, open.nonEmpty, table.keys.allSatisfy(names.contains) {
            errors.append(ValidationError(
                path, .empty(key: path.last?.description ?? ""), "must have at least one entry"))
        }
    }

    func validate(
        _ value: Toml.Value, at path: [Toml.PathSegment], _ errors: inout [ValidationError]
    ) {
        guard let table = value.asTable else {
            errors.append(.typeMismatch(at: path, expected: "table"))
            return
        }
        validate(table, at: path, &errors)
    }

    func validate(
        undeclared name: String, _ value: Toml.Value, at path: [Toml.PathSegment],
        _ errors: inout [ValidationError]
    ) {
        let here = path + [.key(name)]
        guard let open else {
            let what = value.asTable != nil || value.asArrayOfTables != nil ? "table" : "key"
            errors.append(ValidationError(
                here, .unknownKey(key: name), "unknown \(what) '\(name)'"))
            return
        }
        let names = open.unquotedNames(value, name)
        guard names.isEmpty else {
            errors += names.map { .unquoted($0, at: path) }
            return
        }
        guard open.admits(name) else {
            errors.append(ValidationError(
                here, .unknownKey(key: name),
                "'\(name)' does not match the required pattern '\(open.keyPattern ?? "")'"))
            return
        }
        switch open.entry {
        case .table(let shape): shape.validate(value, at: here, &errors)
        case .field(let field): field.validate(value, at: here, &errors)
        }
    }
}

private extension OpenShape {
    /// The names written without the quotes they need, each as its parts: TOML reads
    /// `[behavior.com.google.Chrome]` as three tables inside `behavior`, and `name` is
    /// `com`. Empty when `value` can be an entry of its own.
    func unquotedNames(_ value: Toml.Value, _ name: String) -> [[String]] {
        // A name with a dot in it was quoted, so what is unknown inside it is a typo.
        guard case .table(let shape) = entry, shape.open == nil, !name.contains(".")
        else { return [] }
        let known = shape.names
        func names(_ value: Toml.Value, _ parts: [String]) -> [[String]] {
            guard let table = value.asTable, !table.isEmpty,
                  table.allSatisfy({ $1.asTable != nil && !known.contains($0) })
            else { return [parts] }
            return table.sorted { $0.key < $1.key }.flatMap { names($1, parts + [$0]) }
        }
        let found = names(value, [name])
        return found.allSatisfy { $0.count > 1 && admits($0.joined(separator: ".")) } ? found : []
    }
}

private extension RowsShape {
    func validate(
        _ value: Toml.Value, named name: String, at path: [Toml.PathSegment],
        _ errors: inout [ValidationError]
    ) {
        guard let rows = value.asRows else {
            errors.append(.typeMismatch(at: path, expected: "array of tables"))
            return
        }
        if nonEmpty && rows.isEmpty {
            errors.append(ValidationError(
                path, .empty(key: name), "must have at least one entry"))
        }
        for (index, fields) in rows.enumerated() {
            row.validate(fields, at: path + [.index(index)], &errors)
        }
    }
}

extension FieldShape {
    /// What the file should have held, when `value` is of another type; nil when it
    /// is of this one, in range or not.
    func mismatch(_ value: Toml.Value) -> String? {
        switch kind {
        case .scalar(.string): return value.asString == nil ? "string" : nil
        case .scalar(.integer): return value.asInt == nil ? "integer" : nil
        case .scalar(.boolean): return value.asBool == nil ? "boolean" : nil
        case .scalar(.number):
            guard let number = value.asDouble else { return "number" }
            // An `inf` past a bound is out of range like any other number. Without
            // that bound, or for a `nan`, the range check would pass it.
            let isUsable = number.isFinite
                || (number == .infinity && max != nil) || (number == -.infinity && min != nil)
            return isUsable ? nil : "finite number"
        case .stringArray: return value.asArray == nil ? "array of strings" : nil
        case .stringOrStringArray:
            return value.asString == nil && value.asArray == nil
                ? "string or array of strings" : nil
        case .constTrue: return value.asBool == nil ? "boolean (true)" : nil
        }
    }

    func validate(
        _ value: Toml.Value, at path: [Toml.PathSegment], _ errors: inout [ValidationError]
    ) {
        if rejected {
            errors.append(ValidationError(path, .rejectedKey(key: key), doc ?? "is not accepted"))
            return
        }
        if let expected = mismatch(value) {
            errors.append(.typeMismatch(at: path, expected: expected, unused(at: path)))
            return
        }
        switch kind {
        case .scalar(.string):
            validate(name: value.asString ?? "", in: domain, at: path, &errors)
        case .scalar(.integer), .scalar(.number):
            validate(number: value.asDouble ?? 0, at: path, &errors)
        case .scalar(.boolean):
            break
        case .stringArray(let domain):
            validate(list: value, domain, at: path, &errors)
        case .stringOrStringArray:
            validate(list: value, nil, at: path, &errors)
        case .constTrue where value.asBool == false:
            errors.append(ValidationError(
                path, .notInEnum(key: path.lastKey, value: "false", allowed: ["true"]),
                "only `true` is meaningful"))
        case .constTrue:
            break
        }
    }

    private func validate(
        list value: Toml.Value, _ domain: [String]?, at path: [Toml.PathSegment],
        _ errors: inout [ValidationError]
    ) {
        for (index, element) in (value.asArray ?? []).enumerated() {
            let here = path + [.index(index)]
            if let name = element.asString {
                validate(name: name, in: domain, at: here, &errors)
            } else {
                errors.append(.typeMismatch(at: here, expected: "string", unused(at: here)))
            }
        }
    }

    /// How a report ends when `decode` acts as if the value at `path` were not there.
    /// A required key and an Optional property have no default, and nor does one
    /// element of a list.
    private func unused(at path: [Toml.PathSegment]) -> String {
        if isReadByApp { return "" }
        if case .key? = path.last, def != nil { return ", so the default is used" }
        return ", so it is ignored"
    }

    private func validate(
        name: String, in domain: [String]?, at path: [Toml.PathSegment],
        _ errors: inout [ValidationError]
    ) {
        guard let domain, matchName(name, in: domain) == nil else { return }
        errors.append(ValidationError(
            path, .notInEnum(key: path.lastKey, value: name, allowed: domain),
            hint?(name).map { "'\(name)' is not accepted: \($0)" }
                ?? "'\(name)' not in [\(domain.joined(separator: ", "))]"))
    }

    /// The report of a value that is right by the declaration, and that the app's
    /// own conversion refused.
    func refusal(of value: Toml.Value, at path: [Toml.PathSegment]) -> ValidationError {
        let shown = value.asString.map { "'\($0)'" } ?? value.asDouble.map(trim) ?? "the value"
        let hint = value.asString.flatMap { self.hint?($0) }.map { ": \($0)" } ?? ""
        return ValidationError(
            path, .refused(key: path.lastKey), "\(shown) is not accepted\(hint)")
    }

    private func validate(
        number: Double, at path: [Toml.PathSegment], _ errors: inout [ValidationError]
    ) {
        func report(_ bound: String, _ limit: Double, _ used: String) {
            let detail = "must be \(bound) \(trim(limit)) (got \(trim(number)))"
            errors.append(ValidationError(
                path, .outOfRange(key: path.lastKey, detail: detail),
                detail + (clamps ? used : "")))
        }
        if let above, number <= above {
            report(">", above, unused(at: path))
        } else if let min, number < min {
            report("≥", min, ", so \(trim(min)) is used")
        }
        if let max, number > max { report("≤", max, ", so \(trim(max)) is used") }
    }

    /// `20`, not `20.0`. `exactly` because the number is the user's: `Int(1e300)`
    /// traps.
    private func trim(_ number: Double) -> String {
        Int(exactly: number).map(String.init) ?? String(number)
    }
}

extension ConfigSchema.CrossFieldRule {
    func holds(in table: [String: Toml.Value]) -> Bool { violation(in: table) == nil }

    fileprivate func violation(
        in table: [String: Toml.Value]
    ) -> (ValidationError.Rule, String)? {
        func list(_ keys: [String]) -> String { "[\(keys.joined(separator: ", "))]" }
        switch self {
        case .anyOfRequired(let keys):
            guard keys.allSatisfy({ table[$0] == nil }) else { return nil }
            return (.anyOfRequired(keys: keys), "at least one of \(list(keys)) is required")
        case .oneOfRequired(let keys):
            let count = keys.filter { table[$0] != nil }.count
            guard count != 1 else { return nil }
            return (.oneOfRequired(keys: keys, presentCount: count),
                    "exactly one of \(list(keys)) is required (found \(count))")
        case .forbidsTogether(let keys):
            let written = keys.filter { table[$0] != nil }
            guard written.count > 1 else { return nil }
            return (.forbidsTogether(keys: keys), "\(list(written)) cannot be set together")
        case .dependency(let key, let needs):
            guard table[key] != nil, table[needs] == nil else { return nil }
            return (.dependency(key: key, needs: needs), "'\(key)' requires '\(needs)'")
        }
    }
}

private extension ValidationError {
    static func typeMismatch(
        at path: [Toml.PathSegment], expected: String, _ used: String = ""
    ) -> Self {
        Self(path, .typeMismatch(key: path.lastKey, expected: expected),
             "expected \(expected)\(used)")
    }

    /// The table `parts` stands for one entry of the open map at `path`.
    static func unquoted(_ parts: [String], at path: [Toml.PathSegment]) -> Self {
        let path = path + parts.map { .key($0) }
        let above = path.dropLast(parts.count).compactMap { segment -> String? in
            guard case .key(let key) = segment else { return nil }
            let isBare = key.range(of: "^[A-Za-z0-9_-]+$", options: .regularExpression) != nil
            return isBare ? key : Toml.encode(.string(key))
        }
        let name = Toml.encode(.string(parts.joined(separator: ".")))
        return Self(path, .unknownKey(key: path.lastKey),
                    "unknown table '\(path.lastKey)'. Quote a name that has dots: "
                        + "`[\((above + [name]).joined(separator: "."))]`")
    }
}

private extension [Toml.PathSegment] {
    /// The key the user wrote: `close` for `synonyms.close[1]`.
    var lastKey: String {
        for case .key(let key) in reversed() { return key }
        return ""
    }
}
