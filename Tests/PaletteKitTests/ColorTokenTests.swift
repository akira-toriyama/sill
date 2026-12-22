// `NSColor.parseToken` — the color names are the macOS system colors
// themselves, and every other token gets `parseColorToken`'s answer.

import XCTest
import AppKit
import Palette
import PaletteKit

final class ColorTokenTests: XCTestCase {

    private let hues: [(name: String, color: NSColor)] = [
        ("blue", .systemBlue), ("red", .systemRed), ("green", .systemGreen),
        ("orange", .systemOrange), ("purple", .systemPurple), ("pink", .systemPink),
        ("yellow", .systemYellow), ("teal", .systemTeal), ("indigo", .systemIndigo),
        ("brown", .systemBrown), ("gray", .systemGray), ("grey", .systemGray),
    ]

    func testHueNamesAreTheSystemColors() {
        for (name, color) in hues {
            XCTAssertEqual(NSColor.parseToken(name), color, name)
            XCTAssertEqual(NSColor.parseToken("system" + name), color, "system" + name)
            // `.catalog` is the dynamic color; a resolved copy would be
            // `.componentBased` and stop following the appearance.
            XCTAssertEqual(NSColor.parseToken(name)?.type, .catalog, name)
        }
    }

    func testWhiteBlackAndAccent() {
        XCTAssertEqual(NSColor.parseToken("white"), .white)
        XCTAssertEqual(NSColor.parseToken("black"), .black)
        XCTAssertEqual(NSColor.parseToken("accent"), .controlAccentColor)
        XCTAssertEqual(NSColor.parseToken("system"), .controlAccentColor)
    }

    func testNamesIgnoreCaseAndSurroundingSpaces() {
        XCTAssertEqual(NSColor.parseToken("  systemRed "), .systemRed)
        XCTAssertEqual(NSColor.parseToken("BLUE"), .systemBlue)
    }

    func testOtherTokensMatchParseColorToken() throws {
        for token in ["#9ECE6A", "9ECE6A", "#abc", "#11223344", " #FF0000 ", "cyan", "magenta"] {
            let hex = try XCTUnwrap(parseColorToken(token), token)
            XCTAssertEqual(NSColor.parseToken(token), NSColor(hex), token)
        }
    }

    func testRejectsWhatParseColorTokenRejects() {
        for token in ["", "notacolor", "#12", "#xyzxyz", "primary", "systemcyan"] {
            XCTAssertNil(parseColorToken(token), token)
            XCTAssertNil(NSColor.parseToken(token), token)
        }
    }
}
