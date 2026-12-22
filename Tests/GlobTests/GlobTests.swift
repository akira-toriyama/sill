import XCTest
import Glob

/// The first three groups are the examples of the apps' own glob tests, so an
/// app that adopts `globMatch` can delete its copy together with them.
final class GlobTests: XCTestCase {

    // MARK: halo — GlobMatchTests, ConfigDecodeTests

    func testExactIsAnchoredAndCaseInsensitive() {
        XCTAssertTrue(globMatch("com.apple.Finder", pattern: "com.apple.finder"))
        XCTAssertFalse(globMatch("com.apple.finder.helper", pattern: "com.apple.finder"))
        XCTAssertFalse(globMatch("com.apple.finder", pattern: "apple.finder"))
    }

    func testStarAndQuestionMark() {
        XCTAssertTrue(globMatch("com.google.Chrome", pattern: "*chrome*"))
        XCTAssertFalse(globMatch("com.apple.Safari", pattern: "*chrome*"))
        XCTAssertTrue(globMatch("com.apple.finder", pattern: "com.apple.?inder"))
        XCTAssertFalse(globMatch("com.apple.fiinder", pattern: "com.apple.?inder"))
        XCTAssertTrue(globMatch("", pattern: "*"))
    }

    func testRegexMetacharactersAreLiteral() {
        XCTAssertFalse(globMatch("comXappleXfinder", pattern: "com.apple.finder"))
        XCTAssertTrue(globMatch("A+B(C)", pattern: "a+b(c)"))
        XCTAssertFalse(globMatch("aab", pattern: "a+b"))
    }

    // MARK: chord — MatcherTests, InputSourceMatchingTests, ModifierTransitionsTests

    func testEmptyPatternMatchesOnlyEmptyText() {
        XCTAssertTrue(globMatch("", pattern: ""))
        XCTAssertFalse(globMatch("x", pattern: ""))
    }

    func testBareStarMatchesAnything() {
        XCTAssertTrue(globMatch("com.apple.Safari", pattern: "*"))
    }

    func testQuestionMarkIsExactlyOneCharacter() {
        XCTAssertTrue(globMatch("ab", pattern: "?b"))
        XCTAssertFalse(globMatch("b", pattern: "?b"))
        XCTAssertFalse(globMatch("abb", pattern: "?b"))
    }

    func testSeveralStars() {
        XCTAssertTrue(globMatch("com.google.Chrome", pattern: "*goog*chrome*"))
        XCTAssertTrue(globMatch("com.google.Chrome", pattern: "*.*.*"))
        XCTAssertFalse(globMatch("com.google.Chrome", pattern: "*xyz*"))
    }

    func testCaseOfTheTextIsIgnored() {
        XCTAssertTrue(globMatch("Com.Apple.Safari", pattern: "*safari*"))
    }

    func testTrailingStar() {
        XCTAssertTrue(globMatch("com.foo.bar", pattern: "com.foo.*"))
        XCTAssertTrue(globMatch("com.apple.inputmethod.Kotoeri.Japanese",
                                pattern: "com.apple.inputmethod.Kotoeri.*"))
        XCTAssertFalse(globMatch("com.apple.keylayout.US",
                                 pattern: "com.apple.inputmethod.Kotoeri.*"))
    }

    /// A matcher that retries every `*` never finishes this one.
    func testManyStarsStayFast() {
        let text = String(repeating: "a", count: 80)
        let pattern = String(repeating: "a*", count: 40) + "b"
        let start = Date()
        XCTAssertFalse(globMatch(text, pattern: pattern))
        XCTAssertLessThan(Date().timeIntervalSince(start), 1)
    }

    // MARK: wand — MatcherTests

    func testWildcardsInABundleID() {
        XCTAssertTrue(globMatch("com.google.chrome", pattern: "*chrome*"))
        XCTAssertTrue(globMatch("com.apple.safari", pattern: "com.apple.?afari"))
        XCTAssertFalse(globMatch("com.google.chrome", pattern: "com.apple.safari"))
    }

    func testStarBetweenLiterals() {
        XCTAssertTrue(globMatch("anything", pattern: "*"))
        XCTAssertFalse(globMatch("", pattern: "?"))
        XCTAssertTrue(globMatch("axxxb", pattern: "a*b"))
        XCTAssertTrue(globMatch("ab", pattern: "a*b"))
        XCTAssertFalse(globMatch("axx", pattern: "a*b"))
    }

    // MARK: sill

    func testCaseOfThePatternIsIgnored() {
        XCTAssertTrue(globMatch("com.apple.safari", pattern: "*SAFARI"))
    }

    /// Emacs titles a window `*scratch*`.
    func testStarInTheTextDoesNotUseUpTheWildcard() {
        XCTAssertTrue(globMatch("*scratch*", pattern: "*"))
        XCTAssertTrue(globMatch("*scratch* - emacs", pattern: "*emacs"))
        XCTAssertTrue(globMatch("a*b", pattern: "a*b"))
    }

    func testStarCrossesALineBreak() {
        XCTAssertTrue(globMatch("one\ntwo", pattern: "one*two"))
    }

    func testQuestionMarkTakesAWholeEmoji() {
        XCTAssertTrue(globMatch("👨‍👩‍👧 family", pattern: "? family"))
    }
}
