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
//     It cannot see a `parse` refusal or a number `V` cannot hold: `Spec.decode`
//     reports those.
//   • Names match their domain with case and surrounding spaces ignored, and
//     the domain's own spelling is what gets written. Taplo compares exactly, so
//     the editor marks a `"Neon"` that works.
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
              def: .int(def), min: lo.map(Double.init), max: hi.map(Double.init), doc: doc).clamping()
    }

    static func int<V: Numeric>(
        _ key: String, _ path: WritableKeyPath<Root, V?>,
        min lo: Int? = nil, max hi: Int? = nil, doc: String? = nil
    ) -> Self {
        .init(key: key, kind: .scalar(.integer),
              apply: assignOptional(path) { readInt($0, lo, hi) },
              min: lo.map(Double.init), max: hi.map(Double.init), doc: doc).clamping()
    }

    /// A number, whole or fractional in the file (`width = 2` and `width = 1.5`).
    /// `above` is an exclusive lower bound. No number is the nearest one to it, so a
    /// value at or under it is ignored, not clamped.
    static func number<V: BinaryFloatingPoint>(
        _ key: String, _ path: WritableKeyPath<Root, V>,
        min lo: Double? = nil, max hi: Double? = nil, above: Double? = nil,
        default def: Double, doc: String? = nil
    ) -> Self {
        .init(key: key, kind: .scalar(.number),
              apply: assign(path) { readNumber($0, lo, hi, above) },
              def: .number(def), min: lo, max: hi, above: above, doc: doc).clamping()
    }

    static func number<V: BinaryFloatingPoint>(
        _ key: String, _ path: WritableKeyPath<Root, V?>,
        min lo: Double? = nil, max hi: Double? = nil, above: Double? = nil,
        doc: String? = nil
    ) -> Self {
        .init(key: key, kind: .scalar(.number),
              apply: assignOptional(path) { readNumber($0, lo, hi, above) },
              min: lo, max: hi, above: above, doc: doc).clamping()
    }

    /// Text, written verbatim, or one of `domain`'s names when there is one.
    static func string(
        _ key: String, _ path: WritableKeyPath<Root, String>,
        domain: [String]? = nil, enumDocs: [String?]? = nil,
        default def: String, doc: String? = nil
    ) -> Self {
        .init(key: key, kind: .scalar(.string),
              apply: assign(path) { $0.asString.flatMap { matchName($0, in: domain) } },
              domain: domain, enumDocs: enumDocs, def: .string(def), doc: doc)
    }

    static func string(
        _ key: String, _ path: WritableKeyPath<Root, String?>,
        domain: [String]? = nil, enumDocs: [String?]? = nil, doc: String? = nil
    ) -> Self {
        .init(key: key, kind: .scalar(.string),
              apply: assignOptional(path) { $0.asString.flatMap { matchName($0, in: domain) } },
              domain: domain, enumDocs: enumDocs, doc: doc)
    }

    /// Text the app reads with a grammar of its own. `parse` gets the raw text
    /// and answers nil to refuse it. A `domain` only describes the key here;
    /// `parse` is what decides. A refusal says no more than "not accepted", so tell
    /// the user what to write with `domain` or `hint(_:)`.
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
              apply: assign(path) { $0.asStringArray?.compactMap { matchName($0, in: domain) } },
              def: .stringArray(def), doc: doc)
    }

    static func strings(
        _ key: String, _ path: WritableKeyPath<Root, [String]?>,
        domain: [String]? = nil, doc: String? = nil
    ) -> Self {
        .init(key: key, kind: .stringArray(item: domain),
              apply: assignOptional(path) { $0.asStringArray?.compactMap { matchName($0, in: domain) } },
              doc: doc)
    }

    /// A list of text that may be written as one bare string.
    static func stringOrStrings(
        _ key: String, _ path: WritableKeyPath<Root, [String]>, doc: String? = nil
    ) -> Self {
        .init(key: key, kind: .stringOrStringArray,
              apply: assign(path) { value in value.asString.map { [$0] } ?? value.asStringArray },
              doc: doc)
    }

    /// A key that only ever says `true`. A `false` is reported and ignored.
    static func flag(
        _ key: String, _ path: WritableKeyPath<Root, Bool>, doc: String? = nil
    ) -> Self {
        .init(key: key, kind: .constTrue,
              apply: assign(path) { $0.asBool == true ? true : nil }, doc: doc)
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

    /// A key the app reads itself: the schema describes it, `validate` checks it and
    /// `decode` writes nothing. It can still be `required()`.
    static func schemaOnly(
        _ key: String, _ kind: ConfigSchema.Kind = .scalar(.string),
        domain: [String]? = nil, enumDocs: [String?]? = nil,
        min lo: Double? = nil, max hi: Double? = nil, above: Double? = nil,
        default def: ConfigSchema.DefaultValue? = nil, doc: String? = nil
    ) -> Self {
        var field = Self(key: key, kind: kind, apply: { _, _ in true },
                         domain: domain, enumDocs: enumDocs, def: def,
                         min: lo, max: hi, above: above, doc: doc)
        field.shape.isReadByApp = true
        return field
    }

    /// A key, a table or rows that no longer work, or never did: `validate` answers
    /// with `reason` instead of "unknown key". The reason tells the user what to
    /// write.
    static func rejected(_ key: String, _ reason: String) -> Self {
        var field = Self(key: key, kind: .scalar(.string), apply: { _, _ in false }, doc: reason)
        field.shape.rejected = true
        return field
    }
}

// MARK: - Reading

private extension ConfigSchema.Field {
    func clamping() -> Self {
        var field = self
        field.shape.clamps = true
        return field
    }

    static func assign<V>(
        _ path: WritableKeyPath<Root, V>, _ read: @escaping (Toml.Value) -> V?
    ) -> (inout Root, Toml.Value) -> Bool {
        { root, value in
            guard let v = read(value) else { return false }
            root[keyPath: path] = v
            return true
        }
    }

    static func assignOptional<V>(
        _ path: WritableKeyPath<Root, V?>, _ read: @escaping (Toml.Value) -> V?
    ) -> (inout Root, Toml.Value) -> Bool {
        { root, value in
            guard let v = read(value) else { return false }
            root[keyPath: path] = v
            return true
        }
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
    _ value: Toml.Value, _ lo: Double?, _ hi: Double?, _ above: Double?
) -> V? {
    guard let d = value.asDouble, above.map({ d > $0 }) ?? true else { return nil }
    let clamped = clamp(d, lo, hi)
    return V(clamped).isFinite ? V(clamped) : nil
}

/// `domain`'s own spelling of `raw`. The builders and `validate` share it, so a
/// name that works is not reported.
func matchName(_ raw: String, in domain: [String]?) -> String? {
    guard let domain else { return raw }
    let name = raw.trimmingCharacters(in: .whitespaces).lowercased()
    return domain.first { $0.lowercased() == name }
}

private func readCase<E: RawRepresentable & CaseIterable>(_ raw: String) -> E?
where E.RawValue == String {
    matchName(raw, in: E.allCases.map(\.rawValue)).flatMap(E.init(rawValue:))
}
