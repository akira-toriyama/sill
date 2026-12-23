// Emit — a Draft-07 JSON Schema of the spec, for the editor (taplo).
//
// The text is the same on every run (sorted keys), so an app commits the file
// and a test compares it with the spec.
//
// Two vendor keys: `x-taplo` is taplo's own (hover text for each enum value, the
// keys to fill into a new table). `x-constraints` carries `Table.constraints`.

import Foundation

public extension ConfigSchema.Spec {
    func jsonSchema() -> String {
        var schema = emit(table.shape)
        schema["$schema"] = "http://json-schema.org/draft-07/schema#"
        schema["title"] = title
        schema["$comment"] = comment
        guard let data = try? JSONSerialization.data(
            withJSONObject: schema,
            options: [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes])
        else { return "{}\n" }
        return String(decoding: data, as: UTF8.self) + "\n"
    }
}

private func emit(_ table: TableShape) -> [String: Any] {
    var out: [String: Any] = ["type": "object", "additionalProperties": false]
    out["description"] = table.doc.nonEmpty

    if let open = table.open {
        let entry: [String: Any]
        switch open.entry {
        case .table(let shape): entry = emit(shape)
        case .field(let shape): entry = emit(shape)
        }
        if let pattern = open.keyPattern {
            out["patternProperties"] = [pattern: entry]
        } else {
            out["additionalProperties"] = entry
        }
        if open.nonEmpty { out["minProperties"] = 1 }
    }

    var properties: [String: Any] = [:]
    // A rejected key is left out, so `additionalProperties` keeps refusing it.
    for field in table.fields where !field.rejected { properties[field.key] = emit(field) }
    for (name, child) in table.children {
        switch child {
        case .table(let shape):
            properties[name] = emit(shape)
        case .rows(let rows):
            var array: [String: Any] = ["type": "array", "items": emit(rows.row)]
            array["description"] = rows.doc.nonEmpty
            if rows.nonEmpty { array["minItems"] = 1 }
            properties[name] = array
        }
    }
    if !properties.isEmpty { out["properties"] = properties }
    if !table.required.isEmpty { out["required"] = table.required }

    var dependencies: [String: [String]] = [:]
    var clauses: [[String: Any]] = []
    for rule in table.rules {
        switch rule {
        case .anyOfRequired(let keys):
            clauses.append(["anyOf": keys.map { ["required": [$0]] }])
        case .oneOfRequired(let keys):
            clauses.append(["oneOf": keys.map { ["required": [$0]] }])
        case .forbidsTogether(let keys):
            // One clause for each pair: `not: {required: [a, b, c]}` would still
            // allow any two of the three.
            for (index, key) in keys.enumerated() {
                clauses += keys.dropFirst(index + 1).map { ["not": ["required": [key, $0]]] }
            }
        case .dependency(let key, let needs):
            dependencies[key, default: []].append(needs)
        }
    }
    if !dependencies.isEmpty { out["dependencies"] = dependencies }
    if !clauses.isEmpty { out["allOf"] = clauses }

    if !table.initKeys.isEmpty { out["x-taplo"] = ["initKeys": table.initKeys] }
    if !table.constraints.isEmpty { out["x-constraints"] = table.constraints }
    return out
}

private func emit(_ field: FieldShape) -> [String: Any] {
    var out: [String: Any] = [:]
    switch field.kind {
    case .scalar(let scalar):
        switch scalar {
        case .string:  out["type"] = "string"
        case .integer: out["type"] = "integer"
        case .number:  out["type"] = "number"
        case .boolean: out["type"] = "boolean"
        }
        out["enum"] = field.domain
        out["minimum"] = field.min
        out["maximum"] = field.max
        out["exclusiveMinimum"] = field.above
        if let docs = field.enumDocs {
            // The list is matched to `enum` by position, so a skipped value is null.
            out["x-taplo"] = ["docs": ["enumValues": docs.map { $0 ?? NSNull() as Any }]]
        }
    case .stringArray(let domain):
        var items: [String: Any] = ["type": "string"]
        items["enum"] = domain
        out["type"] = "array"
        out["items"] = items
    case .stringOrStringArray:
        out["oneOf"] = [["type": "string"],
                        ["type": "array", "items": ["type": "string"]]] as [[String: Any]]
    case .constTrue:
        out["const"] = true
    }
    switch field.def {
    case .string(let value)?:      out["default"] = value
    case .int(let value)?:         out["default"] = value
    case .number(let value)?:      out["default"] = value
    case .bool(let value)?:        out["default"] = value
    case .stringArray(let value)?: out["default"] = value
    case nil:                      break
    }
    out["description"] = field.doc.nonEmpty
    return out
}

private extension String? {
    var nonEmpty: String? { flatMap { $0.isEmpty ? nil : $0 } }
}
