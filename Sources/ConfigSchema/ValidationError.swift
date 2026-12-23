// ValidationError — one thing wrong with a config file, as `Spec.validate` and
// `Spec.decode` report it. An app shows `message`; one that has error kinds of its
// own maps them from `rule`.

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
    /// One line for the user, opening with `pathString`.
    public let message: String

    /// `text` is the message without its path.
    init(_ path: [Toml.PathSegment], _ rule: Rule, _ text: String) {
        self.path = path
        self.rule = rule
        let place = Self.render(path)
        message = place.isEmpty ? text : "\(place): \(text)"
    }

    /// `bindings[0].input`.
    public var pathString: String { Self.render(path) }

    private static func render(_ path: [Toml.PathSegment]) -> String {
        path.reduce(into: "") { out, segment in
            if case .key = segment, !out.isEmpty { out += "." }
            out += segment.description
        }
    }
}
