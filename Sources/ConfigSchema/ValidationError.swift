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
        ///
        /// Also a name the file defines twice, which only `ConfigFile` finds. The
        /// report is at the later place, and what is written there is used: a value
        /// in place of the earlier one, a table together with it.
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
    /// `options.scale: must be ≤ 1 (got 3), so 1 is used`.
    public var message: String { path.isEmpty ? text : "\(pathString): \(text)" }

    /// `message` with the place in `file`, when it is known:
    /// `options.scale (config.toml:7:9): must be ≤ 1 (got 3), so 1 is used`.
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
        // An element of a list, or a key of an inline table: the assignment that
        // holds it.
        let around = error.path.indices.compactMap { entrySpans[Array(error.path[..<$0])]?.value }
        if let last = around.max(by: { $0.isBefore($1) }) { return last }
        for length in (1..<error.path.count).reversed() {
            let holder = Array(error.path.prefix(length))
            if let span = span(at: holder, ofKey: false) { return span }
        }
        return nil
    }

    /// A name defined twice leaves a span for each place. The tree holds what the
    /// later one says: `k = 5` is gone after `[k]` or `[k.x]`, and `k.x = 1` after
    /// `k = 5`.
    private func span(at path: [Toml.PathSegment], ofKey: Bool) -> Toml.SourceSpan? {
        let entry = entrySpans[path]
        func isLeft(_ span: Toml.SourceSpan) -> Bool { entry?.key.isBefore(span) ?? true }
        // `[a.b]` or `a.b = 1` alone makes a table `a` that no line opens, and
        // `[[a]]` makes a list of them: the first line inside is where it starts.
        let inside = entrySpans.filter { $0.key.starts(with: path) }.map(\.value.key)
            + headerSpans.filter { $0.key.starts(with: path) }.map(\.value)
        let opened = headerSpans[path].flatMap { isLeft($0) ? $0 : nil }
            ?? inside.filter(isLeft).min { $0.isBefore($1) }
        guard let own = opened ?? entry.map({ ofKey ? $0.key : $0.value }) else { return nil }
        let above = path.indices.dropFirst().compactMap { entrySpans[Array(path[..<$0])]?.value }
        return above.first { own.isBefore($0) } ?? own
    }
}
