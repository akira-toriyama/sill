import Toml
import XCTest
@testable import ConfigSchema

final class RedefinitionsTests: XCTestCase {

    /// `typedTree()` has TOML's rules and is held to the official toml-test corpus.
    /// Every document of up to four of these lines is read by both.
    func testItFindsWhatTheStrictReaderRefuses() throws {
        let lines = ["[a]", "[[a]]", "[a.b]", "[[a.b]]", "[a.b.c]", "[b]",
                     "a = 1", "a = {}", "b = 1", "b.c = 1", "a.b.c = 1"]
        var documents = 0, refused = 0
        func visit(_ document: [String]) throws {
            for line in lines {
                let document = document + [line]
                let parsed = try Toml.Annotated(parsing: document.joined(separator: "\n"))
                let isRefused = (try? parsed.typedTree()) == nil
                let found = parsed.redefinitions()
                documents += 1
                refused += isRefused ? 1 : 0
                XCTAssertEqual(found.compactMap(\.span?.line), isRefused ? [document.count] : [],
                               "\(document)")
                if !isRefused, document.count < 4 { try visit(document) }
            }
        }
        try visit([])
        XCTAssertGreaterThan(refused, 100)
        XCTAssertGreaterThan(documents - refused, 100)
    }

    /// The report says what the tree the app reads has done.
    func testWhatIsReplacedAndWhatIsAdded() throws {
        func check(_ toml: String, _ what: String, _ tree: [String: Toml.Value], line: UInt = #line) throws {
            XCTAssertEqual(try Toml.Annotated(parsing: toml).redefinitions().map(\.message),
                           ["a: defined again, which TOML does not allow: this \(what)"], line: line)
            var read = try Toml.parse(toml)
            if let rows = read["a"]?.asArrayOfTables {
                read["a"] = .array(rows.map { .table($0.fields) })
            }
            XCTAssertEqual(read, tree, line: line)
        }
        let both: [String: Toml.Value] = ["a": .table(["x": .int(1), "y": .int(2)])]
        let last: [String: Toml.Value] = ["a": .table(["y": .int(2)])]
        try check("[a]\nx = 1\n[a]\ny = 2", "adds to the one on line 1", both)
        try check("a.x = 1\n[a]\ny = 2", "adds to the one on line 1", both)
        try check("a = { x = 1 }\n[a]\ny = 2", "adds to the one on line 1", both)
        try check("a = { x = 1 }\na.y = 2", "adds to the one on line 1", both)
        try check("[[a]]\n[[a]]\nx = 1\n[a]\ny = 2", "adds to the one on line 2",
                  ["a": .array([.table([:]), both["a"]!])])
        try check("a = 1\n[a]\ny = 2", "replaces the one on line 1", last)
        try check("a = 1\na.y = 2", "replaces the one on line 1", last)
        try check("a.x = 1\na = { y = 2 }", "replaces the one on line 1", last)
        try check("a = [{ x = 1 }]\n[[a]]\ny = 2", "replaces the one on line 1", ["a": .array([last["a"]!])])
        try check("[a]\nx = 1\n[[a]]\ny = 2", "replaces the one on line 1", ["a": .array([last["a"]!])])
    }

    /// Each place names the one before it, across comments, long arrays and CRLF.
    func testEveryPlaceIsReported() throws {
        let toml = "# top\r\n\r\na = [\r\n  1, # one\r\n]\r\n\ta = 2\r\n# end\r\n[b]\r\n\r\n  [b]\r\n\"a\" = 1\r\na = 3"
        let found = try Toml.Annotated(parsing: toml).redefinitions()
        XCTAssertEqual(found.map { $0.message(in: "f") }, [
            "a (f:6:2): defined again, which TOML does not allow: this replaces the one on line 3",
            "b (f:10:3): defined again, which TOML does not allow: this adds to the one on line 8",
            "b.a (f:12:1): defined again, which TOML does not allow: this replaces the one on line 11",
        ])
        XCTAssertTrue(found.allSatisfy { $0.rule == .dropped })
    }
}
