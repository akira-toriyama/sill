// ConfigFile — an app's `config.toml` on disk: read once, decoded and checked by one
// `Spec`, with the schema for the editor written beside it. What an app does with the
// answer, at start, after a change and in `config --validate`: docs/config-schema.md.
//
// A file that is not TOML is refused as a whole. Using the lines that can be read
// would run the app on a config nobody wrote, and which keys were lost would depend
// on where the typo is.
//
// A file that defines a name twice is not TOML either, but it is used, and the name is
// reported (Redefinitions.swift). Every value in it can be read, and refusing it would
// take all their settings from the users whose app runs on such a file.
//
// Nothing is logged here. What the app writes to its log, and in which words it says
// what it did about a refused file, is the app's.

import Foundation
import Toml

public struct ConfigFile<Root> {
    public let path: String
    /// What the app runs on when the file says nothing.
    public let seed: Root
    public let spec: ConfigSchema.Spec<Root>

    /// - Parameter path: a leading `~` is expanded.
    public init(_ path: String, seed: Root, spec: ConfigSchema.Spec<Root>) {
        self.path = (path as NSString).expandingTildeInPath
        self.seed = seed
        self.spec = spec
    }

    public func load() -> ConfigLoad<Root> {
        let data: Data
        do {
            data = try Data(contentsOf: URL(fileURLWithPath: path))
        } catch CocoaError.fileReadNoSuchFile {
            return ConfigLoad(path: path, status: .missing, root: seed)
        } catch {
            return ConfigLoad(path: path, status: .unreadable(error.localizedDescription), root: nil)
        }
        guard let text = String(data: data, encoding: .utf8) else {
            return ConfigLoad(path: path, status: .unreadable("It is not UTF-8 text."), root: nil)
        }
        return load(text: text)
    }

    /// `load()` for text that is not on disk, as if the file held it.
    public func load(text: String) -> ConfigLoad<Root> {
        let tree: Toml.SpannedTree
        var errors: [ValidationError]
        do {
            tree = try Toml.parseWithSpans(text)
            errors = try Toml.Annotated(parsing: text).redefinitions()
        } catch {
            let error = error as? Toml.ParseError
                ?? Toml.ParseError(line: 1, message: error.localizedDescription)
            return ConfigLoad(path: path, status: .malformed(error), root: nil)
        }
        var root = seed
        errors += (spec.validate(tree.tree) + spec.decode(tree.tree, into: &root)).map {
            var error = $0
            error.span = tree.span(of: error)
            return error
        }
        // What is missing at the top level has no place, and comes first.
        let nowhere = Toml.SourceSpan(line: 0)
        errors.sort { ($0.span ?? nowhere).isBefore($1.span ?? nowhere) }
        return ConfigLoad(path: path, status: .read, root: root, tree: tree, errors: errors)
    }

    // MARK: - The schema beside it

    /// `config.schema.json` beside `config.toml`, where the directive
    /// `#:schema ./config.schema.json` in the user's file finds it.
    public var schemaPath: String {
        (path as NSString).deletingPathExtension + ".schema.json"
    }

    /// Write the schema at `schemaPath`, and the directory when there is none.
    /// Answers whether it wrote: a file that already says the same is left alone.
    ///
    /// Only completion in the editor depends on it, so an app logs a failure and goes
    /// on.
    @discardableResult
    public func installSchema() throws -> Bool {
        let schema = spec.jsonSchema()
        if (try? String(contentsOfFile: schemaPath, encoding: .utf8)) == schema { return false }
        try FileManager.default.createDirectory(
            atPath: (schemaPath as NSString).deletingLastPathComponent,
            withIntermediateDirectories: true)
        try schema.write(toFile: schemaPath, atomically: true, encoding: .utf8)
        return true
    }
}

/// What one `ConfigFile.load` found.
public struct ConfigLoad<Root> {
    public enum Status: Sendable, Equatable {
        /// There is no file. That is a valid config, with every key at its seed.
        case missing
        /// Something is there that cannot be read, and this is why.
        case unreadable(String)
        case malformed(Toml.ParseError)
        case read
    }

    public let path: String
    public let status: Status
    /// The decoded config, or the seed when there is no file. Nil when the file is
    /// unreadable or malformed: nothing in it is used.
    public let root: Root?
    /// The file as it was parsed, for what the app reads itself. Empty unless
    /// `status` is `.read`.
    public let tree: Toml.SpannedTree
    /// The names defined twice, and what `validate` and `decode` reported, in the
    /// order of the file.
    public let errors: [ValidationError]

    init(
        path: String, status: Status, root: Root?,
        tree: Toml.SpannedTree = Toml.SpannedTree(), errors: [ValidationError] = []
    ) {
        self.path = path
        self.status = status
        self.root = root
        self.tree = tree
        self.errors = errors
    }

    /// Whether the app runs on all the file says. What `finish` only `noted` does not
    /// count against it.
    public var isValid: Bool { root != nil && errors.allSatisfy { $0.rule == .noted } }

    /// One line for each thing the user should know, a missing file included.
    public var messages: [String] {
        let name = (path as NSString).lastPathComponent
        switch status {
        case .missing: return ["no file at \(path): every setting has its default"]
        case .unreadable(let reason): return ["cannot read \(path): \(reason)"]
        case .malformed(let error):
            let place = Toml.SourceSpan(line: error.line).place(in: name)
            return ["not valid TOML (\(place)), so nothing in it is used: \(error.message)"]
        case .read: return errors.map { $0.message(in: name) }
        }
    }
}

extension ConfigLoad: Sendable where Root: Sendable {}
