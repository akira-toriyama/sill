// FieldBuilders — the typed constructors of `ConfigSchema.Field`. Each fixes a
// key's `kind` and its conversion in one call, so a key cannot be declared an
// integer and read as a string.
//
// Every builder follows the same rules:
//
//   • A number outside `min`/`max` is CLAMPED to the nearer bound.
//   • A value the key cannot hold (wrong type, outside the domain, refused by
//     `parse`, not a finite number) is IGNORED: the property keeps the value
//     the app seeded `Root` with, exactly as if the key were absent. In a list,
//     only the element is dropped.
//   • Nothing is logged. `Spec.validate` reports the same corrections from the
//     same field, and an app that logs those errors would say everything twice.
//     It cannot see a `parse` refusal, a top-level key, or a number `V` cannot hold.
//   • Names match their domain with case and surrounding spaces ignored, and
//     the domain's own spelling is what gets written. `validate` and taplo
//     compare exactly, so `"Neon"` works and is still reported.
//
// A plain property takes `default:`, the value the schema shows. An Optional
// property takes none: there, unset is a state of its own.
//
// The vocabularies sill owns need no builders of their own, and this module does
// not import `Palette`: `enumeration` covers `EffectIntensity`, `enumerations`
// covers `LinePet`, `domain:` takes `canonicalEffectNames` or
// `canonicalThemeNames`, and `parse:` takes `parseColorToken`.

import Foundation
import Toml

public extension ConfigSchema.Field {

    static func bool(
        _ key: String, _ path: WritableKeyPath<Root, Bool>,
        default def: Bool, doc: String? = nil
    ) -> Self {
        .init(key: key, kind: .scalar(.boolean),
              apply: assign(path) { $0.asBool },
              def: .bool(def), doc: doc)
    }

    static func bool(
        _ key: String, _ path: WritableKeyPath<Root, Bool?>, doc: String? = nil
    ) -> Self {
        .init(key: key, kind: .scalar(.boolean),
              apply: assignOptional(path) { $0.asBool }, doc: doc)
    }

    /// A whole number. `V` is any numeric property type, so a `CGFloat` in the
    /// app takes an integer key without this module knowing about `CGFloat`.
    /// A fractional TOML number is a wrong type here, not a value to round.
    static func int<V: Numeric>(
        _ key: String, _ path: WritableKeyPath<Root, V>,
        min lo: Int? = nil, max hi: Int? = nil,
        default def: Int, doc: String? = nil
    ) -> Self {
        .init(key: key, kind: .scalar(.integer),
              apply: assign(path) { readInt($0, lo, hi) },
              def: .int(def), min: lo.map(Double.init), max: hi.map(Double.init), doc: doc)
    }

    static func int<V: Numeric>(
        _ key: String, _ path: WritableKeyPath<Root, V?>,
        min lo: Int? = nil, max hi: Int? = nil, doc: String? = nil
    ) -> Self {
        .init(key: key, kind: .scalar(.integer),
              apply: assignOptional(path) { readInt($0, lo, hi) },
              min: lo.map(Double.init), max: hi.map(Double.init), doc: doc)
    }

    /// A number, whole or fractional in the file (`width = 2` and `width = 1.5`).
    static func number<V: BinaryFloatingPoint>(
        _ key: String, _ path: WritableKeyPath<Root, V>,
        min lo: Double? = nil, max hi: Double? = nil,
        default def: Double, doc: String? = nil
    ) -> Self {
        .init(key: key, kind: .scalar(.number),
              apply: assign(path) { readNumber($0, lo, hi) },
              def: .number(def), min: lo, max: hi, doc: doc)
    }

    static func number<V: BinaryFloatingPoint>(
        _ key: String, _ path: WritableKeyPath<Root, V?>,
        min lo: Double? = nil, max hi: Double? = nil, doc: String? = nil
    ) -> Self {
        .init(key: key, kind: .scalar(.number),
              apply: assignOptional(path) { readNumber($0, lo, hi) },
              min: lo, max: hi, doc: doc)
    }

    /// Text, written verbatim, or one of `domain`'s names when there is one.
    static func string(
        _ key: String, _ path: WritableKeyPath<Root, String>,
        domain: [String]? = nil, enumDocs: [String?]? = nil,
        default def: String, doc: String? = nil
    ) -> Self {
        .init(key: key, kind: .scalar(.string),
              apply: assign(path) { $0.asString.flatMap { readName($0, domain) } },
              domain: domain, enumDocs: enumDocs, def: .string(def), doc: doc)
    }

    static func string(
        _ key: String, _ path: WritableKeyPath<Root, String?>,
        domain: [String]? = nil, enumDocs: [String?]? = nil, doc: String? = nil
    ) -> Self {
        .init(key: key, kind: .scalar(.string),
              apply: assignOptional(path) { $0.asString.flatMap { readName($0, domain) } },
              domain: domain, enumDocs: enumDocs, doc: doc)
    }

    /// Text the app reads with a grammar of its own. `parse` gets the raw text
    /// and answers nil to refuse it. A `domain` only describes the key here;
    /// `parse` is what decides. Give a refusable key a `domain` when its values
    /// can be listed, because nothing else reports the refusal.
    static func string<V>(
        _ key: String, _ path: WritableKeyPath<Root, V>,
        domain: [String]? = nil, enumDocs: [String?]? = nil,
        default def: String, doc: String? = nil,
        parse: @escaping (String) -> V?
    ) -> Self {
        .init(key: key, kind: .scalar(.string),
              apply: assign(path) { $0.asString.flatMap(parse) },
              domain: domain, enumDocs: enumDocs, def: .string(def), doc: doc)
    }

    /// Needed beside the overload above, not a convenience: with an Optional
    /// property, `V` there would itself be Optional and a refusal would write
    /// nil over the seed. Passing `default:` for such a property still can.
    static func string<V>(
        _ key: String, _ path: WritableKeyPath<Root, V?>,
        domain: [String]? = nil, enumDocs: [String?]? = nil, doc: String? = nil,
        parse: @escaping (String) -> V?
    ) -> Self {
        .init(key: key, kind: .scalar(.string),
              apply: assignOptional(path) { $0.asString.flatMap(parse) },
              domain: domain, enumDocs: enumDocs, doc: doc)
    }

    /// A list of text. `domain` applies to each element.
    static func strings(
        _ key: String, _ path: WritableKeyPath<Root, [String]>,
        domain: [String]? = nil, default def: [String], doc: String? = nil
    ) -> Self {
        .init(key: key, kind: .stringArray(item: domain),
              apply: assign(path) { $0.asStringArray?.compactMap { readName($0, domain) } },
              def: .stringArray(def), doc: doc)
    }

    static func strings(
        _ key: String, _ path: WritableKeyPath<Root, [String]?>,
        domain: [String]? = nil, doc: String? = nil
    ) -> Self {
        .init(key: key, kind: .stringArray(item: domain),
              apply: assignOptional(path) { $0.asStringArray?.compactMap { readName($0, domain) } },
              doc: doc)
    }

    /// One case of `E`. The domain is every case's `rawValue`, in declaration
    /// order, which is the order `enumDocs` is aligned to.
    static func enumeration<E: RawRepresentable & CaseIterable>(
        _ key: String, _ path: WritableKeyPath<Root, E>,
        enumDocs: [String?]? = nil, default def: E, doc: String? = nil
    ) -> Self where E.RawValue == String {
        .init(key: key, kind: .scalar(.string),
              apply: assign(path) { $0.asString.flatMap(readCase) },
              domain: E.allCases.map(\.rawValue), enumDocs: enumDocs,
              def: .string(def.rawValue), doc: doc)
    }

    static func enumeration<E: RawRepresentable & CaseIterable>(
        _ key: String, _ path: WritableKeyPath<Root, E?>,
        enumDocs: [String?]? = nil, doc: String? = nil
    ) -> Self where E.RawValue == String {
        .init(key: key, kind: .scalar(.string),
              apply: assignOptional(path) { $0.asString.flatMap(readCase) },
              domain: E.allCases.map(\.rawValue), enumDocs: enumDocs, doc: doc)
    }

    /// A list of `E`'s cases, in the order the file gives them.
    static func enumerations<E: RawRepresentable & CaseIterable>(
        _ key: String, _ path: WritableKeyPath<Root, [E]>,
        default def: [E], doc: String? = nil
    ) -> Self where E.RawValue == String {
        .init(key: key, kind: .stringArray(item: E.allCases.map(\.rawValue)),
              apply: assign(path) { $0.asStringArray?.compactMap(readCase) },
              def: .stringArray(def.map(\.rawValue)), doc: doc)
    }

    /// A key the schema describes and `decode` never writes: the app reads it
    /// itself, or it belongs to a section kind that `decode` skips.
    static func schemaOnly(
        _ key: String, _ kind: ConfigSchema.Kind = .scalar(.string),
        domain: [String]? = nil, enumDocs: [String?]? = nil,
        min lo: Double? = nil, max hi: Double? = nil,
        default def: ConfigSchema.DefaultValue? = nil, doc: String? = nil
    ) -> Self {
        .init(key: key, kind: kind, apply: { _, _ in },
              domain: domain, enumDocs: enumDocs, def: def, min: lo, max: hi, doc: doc)
    }
}

// MARK: - Reading

private extension ConfigSchema.Field {
    static func assign<V>(
        _ path: WritableKeyPath<Root, V>, _ read: @escaping (Toml.Value) -> V?
    ) -> (inout Root, Toml.Value) -> Void {
        { root, value in if let v = read(value) { root[keyPath: path] = v } }
    }

    static func assignOptional<V>(
        _ path: WritableKeyPath<Root, V?>, _ read: @escaping (Toml.Value) -> V?
    ) -> (inout Root, Toml.Value) -> Void {
        { root, value in if let v = read(value) { root[keyPath: path] = v } }
    }
}

private func clamp<T: Comparable>(_ v: T, _ lo: T?, _ hi: T?) -> T {
    if let hi, v > hi { return hi }
    if let lo, v < lo { return lo }
    return v
}

private func readInt<V: Numeric>(_ value: Toml.Value, _ lo: Int?, _ hi: Int?) -> V? {
    value.asInt.flatMap { V(exactly: clamp($0, lo, hi)) }
}

/// TOML has `inf` and `nan`. An `inf` past a bound clamps like any other number;
/// whatever is still not finite afterwards has no bound to fall back on.
private func readNumber<V: BinaryFloatingPoint>(
    _ value: Toml.Value, _ lo: Double?, _ hi: Double?
) -> V? {
    guard let d = value.asDouble else { return nil }
    let clamped = clamp(d, lo, hi)
    return V(clamped).isFinite ? V(clamped) : nil
}

private func readName(_ raw: String, _ domain: [String]?) -> String? {
    guard let domain else { return raw }
    let name = raw.trimmingCharacters(in: .whitespaces).lowercased()
    return domain.first { $0.lowercased() == name }
}

private func readCase<E: RawRepresentable & CaseIterable>(_ raw: String) -> E?
where E.RawValue == String {
    readName(raw, E.allCases.map(\.rawValue)).flatMap(E.init(rawValue:))
}
