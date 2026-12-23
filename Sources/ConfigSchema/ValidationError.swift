// ValidationError — one thing wrong with a config file, as `Spec.validate`,
// `Spec.decode` and `ConfigFile` report it. An app shows `message(in:)`; one that
// has error kinds of its own maps them from `rule`.

import Foundation
import Toml

public struct ValidationError: Sendable, Equatable {

    public enum Rule: Sendable, Equatable {
        /// Nothing declares this key or table.
        case unknownKey(key: String)
        /// A declared `rejected` key.
        case rejectedKey(key: String)
        case requiredMissing(key: String)
        /// The value is of another type, and was not used.
        case typeMismatch(key: String, expected: String)
        case notInEnum(key: String, value: String, allowed: [String])
        case outOfRange(key: String, detail: String)
        /// The value fits the declaration, but the app's `parse:` or `apply` refused
        /// it. It was not used.
        case refused(key: String)
        case anyOfRequired(keys: [String])
        case oneOfRequired(keys: [String], presentCount: Int)
        case forbidsTogether(keys: [String])
        case dependency(key: String, needs: String)
        /// Rows or an open map declared `nonEmpty`, written with no entry.
        case empty(key: String)
        /// The app's `finish` refused the entry, or another one took its name. It
        /// is not in the decoded config.
        case dropped
        /// The app's `finish` kept the entry and has something to say about it.
        case noted
    }

    /// Where, from the root of the file: the keys of `Toml.SpannedTree`'s spans.
    public let path: [Toml.PathSegment]
    public let rule: Rule
    /// The line and column to look at: the key for a name that should not be there,
    /// the value for one that cannot be used, the header for a table or a row.
    /// `ConfigFile` fills it in. It stays nil for something missing at the top level,
    /// which has no place in the file, and for an error read from a bare tree.
    public internal(set) var span: Toml.SourceSpan?
    /// The message without its place.
    let text: String

    init(_ path: [Toml.PathSegment], _ rule: Rule, _ text: String) {
        self.path = path
        self.rule = rule
        self.text = text
    }

    /// One line for the user, opening with `pathString`:
    /// `options.scale: must be ≤ 1 (got 3)`.
    public var message: String { path.isEmpty ? text : "\(pathString): \(text)" }

    /// `message` with the place in `file`, when it is known:
    /// `options.scale (config.toml:7:9): must be ≤ 1 (got 3)`.
    public func message(in file: String) -> String {
        span.map { "\(pathString) (\($0.place(in: file))): \(text)" } ?? message
    }

    /// `bindings[0].input`.
    public var pathString: String {
        path.reduce(into: "") { out, segment in
            if case .key = segment, !out.isEmpty { out += "." }
            out += segment.description
        }
    }
}

// MARK: - Places

extension Toml.SourceSpan {
    /// `config.toml:7:9`, the form editors and terminals turn into a link.
    func place(in file: String) -> String {
        "\(file):\(line)" + (column.map { ":\($0)" } ?? "")
    }

    func isBefore(_ other: Self) -> Bool {
        (line, column ?? 0) < (other.line, other.column ?? 0)
    }
}

extension Toml.SpannedTree {
    /// Where to look for `error`. The index holds assignments and headers, so the
    /// rest is found through them.
    func span(of error: ValidationError) -> Toml.SourceSpan? {
        guard !error.path.isEmpty else { return nil }
        let isAboutTheName = switch error.rule {
        case .unknownKey, .rejectedKey: true
        default: false
        }
        if let span = span(at: error.path, ofKey: isAboutTheName) { return span }
        // `[a.b]` or `a.b = 1` alone makes a table `a` that no line opens, and
        // `[[a]]` makes a list of them: the first line inside is where it starts.
        let inside = entrySpans.filter { $0.key.starts(with: error.path) }.map(\.value.key)
            + headerSpans.filter { $0.key.starts(with: error.path) }.map(\.value)
        if let first = inside.min(by: { $0.isBefore($1) }) { return first }
        // An element of a list, or a key of an inline table: the assignment that
        // holds it.
        for length in (1..<error.path.count).reversed() {
            let holder = Array(error.path.prefix(length))
            if let span = span(at: holder, ofKey: false) { return span }
        }
        return nil
    }

    /// `k = 5` and a later `[k]` both leave a span. The tree holds the later one.
    private func span(at path: [Toml.PathSegment], ofKey: Bool) -> Toml.SourceSpan? {
        let entry = entrySpans[path].map { ofKey ? $0.key : $0.value }
        return [entry, headerSpans[path]].compactMap { $0 }.max { $0.isBefore($1) }
    }
}
