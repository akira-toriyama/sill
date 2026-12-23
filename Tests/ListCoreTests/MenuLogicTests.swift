import XCTest
@testable import ListCore

final class MenuLogicTests: XCTestCase {
    func testArrows() {
        XCTAssertEqual(menuKeyIntent(keyCode: 125), .moveDown)
        XCTAssertEqual(menuKeyIntent(keyCode: 126), .moveUp)
        XCTAssertEqual(menuKeyIntent(keyCode: 124), .openSubmenu)
        XCTAssertEqual(menuKeyIntent(keyCode: 123), .closeLevel)
    }
    func testActivateKeys() {
        for k: UInt16 in [36, 76, 49] { XCTAssertEqual(menuKeyIntent(keyCode: k), .activate) }
    }
    func testEscTabDefault() {
        XCTAssertEqual(menuKeyIntent(keyCode: 53), .escapeLevel)
        XCTAssertEqual(menuKeyIntent(keyCode: 48), .dismissTab)
        XCTAssertEqual(menuKeyIntent(keyCode: 99), .passThrough)
    }

    // MARK: - Horizontal (menu-bar) orientation — the axes flip

    func testHorizontalArrowsFlipAxes() {
        // ←→ move ALONG the bar (prev/next); ↓ opens the child BELOW.
        XCTAssertEqual(menuKeyIntent(keyCode: 124, orientation: .horizontal), .moveDown, "→ = next item")
        XCTAssertEqual(menuKeyIntent(keyCode: 123, orientation: .horizontal), .moveUp,   "← = prev item")
        XCTAssertEqual(menuKeyIntent(keyCode: 125, orientation: .horizontal), .openSubmenu, "↓ opens below")
    }
    func testHorizontalUpIsInert() {
        // ↑ has no meaning on a top bar (no parent level) → passes through (IME/host safe).
        XCTAssertEqual(menuKeyIntent(keyCode: 126, orientation: .horizontal), .passThrough)
    }
    func testHorizontalActivateEscTabUnchanged() {
        for k: UInt16 in [36, 76, 49] { XCTAssertEqual(menuKeyIntent(keyCode: k, orientation: .horizontal), .activate) }
        XCTAssertEqual(menuKeyIntent(keyCode: 53, orientation: .horizontal), .escapeLevel)
        XCTAssertEqual(menuKeyIntent(keyCode: 48, orientation: .horizontal), .dismissTab)
        XCTAssertEqual(menuKeyIntent(keyCode: 99, orientation: .horizontal), .passThrough)
    }
    func testVerticalOrientationMatchesDefault() {
        for k: UInt16 in [125, 126, 124, 123, 36, 76, 49, 53, 48, 99] {
            XCTAssertEqual(menuKeyIntent(keyCode: k), menuKeyIntent(keyCode: k, orientation: .vertical),
                           "the no-arg overload is exactly the .vertical mapping")
        }
    }

    // MARK: - A menu that owns the keyboard

    func testLettersMoveInAMenuThatOwnsTheKeyboard() {
        XCTAssertEqual(menuOwnedKeyIntent(keyCode: 38, characters: "j"), .moveDown)
        XCTAssertEqual(menuOwnedKeyIntent(keyCode: 40, characters: "k"), .moveUp)
        XCTAssertEqual(menuOwnedKeyIntent(keyCode: 38, characters: "J"), .moveDown, "Shift or Caps Lock")
        XCTAssertEqual(menuOwnedKeyIntent(keyCode: 45, characters: "n", control: true), .moveDown)
        XCTAssertEqual(menuOwnedKeyIntent(keyCode: 35, characters: "p", control: true), .moveUp)
        XCTAssertEqual(menuOwnedKeyIntent(keyCode: 45, characters: "n"), .passThrough, "n alone")
        XCTAssertEqual(menuOwnedKeyIntent(keyCode: 38, characters: "j", command: true), .passThrough, "a ⌘-chord")
        XCTAssertEqual(menuOwnedKeyIntent(keyCode: 38, characters: nil), .passThrough)
    }

    func testAMenuThatOwnsTheKeyboardKeepsTheOtherIntentsExceptTab() {
        for k: UInt16 in [125, 126, 124, 123, 36, 76, 49, 53, 99] {
            XCTAssertEqual(menuOwnedKeyIntent(keyCode: k, characters: nil), menuKeyIntent(keyCode: k))
            XCTAssertEqual(menuOwnedKeyIntent(keyCode: k, characters: nil, orientation: .horizontal),
                           menuKeyIntent(keyCode: k, orientation: .horizontal))
        }
        XCTAssertEqual(menuOwnedKeyIntent(keyCode: 48, characters: "\t"), .passThrough, "Tab does not close it")
        XCTAssertEqual(menuOwnedKeyIntent(keyCode: 38, characters: "j", orientation: .horizontal), .passThrough,
                       "down means nothing along a bar")
    }

    // MARK: - Type to filter

    func testPrintableCharactersTypeIntoTheFilter() {
        XCTAssertEqual(menuFilterKey(keyCode: 0, characters: "a"), .insert("a"))
        XCTAssertEqual(menuFilterKey(keyCode: 0, characters: "A"), .insert("A"), "Shift keeps its case")
        XCTAssertEqual(menuFilterKey(keyCode: 38, characters: "j"), .insert("j"), "j is text, not a move")
        XCTAssertEqual(menuFilterKey(keyCode: 40, characters: "k"), .insert("k"), "k is text, not a move")
        XCTAssertEqual(menuFilterKey(keyCode: 49, characters: " "), .insert(" "), "Space is text, not an activation")
    }

    func testTheMenusOwnKeysKeepTheirIntentWhileFiltering() {
        XCTAssertEqual(menuFilterKey(keyCode: 125, characters: "\u{F701}"), .menu(.moveDown))
        XCTAssertEqual(menuFilterKey(keyCode: 126, characters: "\u{F700}"), .menu(.moveUp))
        XCTAssertEqual(menuFilterKey(keyCode: 45, characters: "n", control: true), .menu(.moveDown))
        XCTAssertEqual(menuFilterKey(keyCode: 35, characters: "p", control: true), .menu(.moveUp))
        XCTAssertEqual(menuFilterKey(keyCode: 36, characters: "\r"), .menu(.activate))
        XCTAssertEqual(menuFilterKey(keyCode: 76, characters: "\u{3}"), .menu(.activate))
        XCTAssertEqual(menuFilterKey(keyCode: 53, characters: "\u{1B}"), .menu(.escapeLevel))
        XCTAssertEqual(menuFilterKey(keyCode: 51, characters: "\u{7F}"), .deleteBackward)
    }

    func testKeysThatAreNotTextDoNotType() {
        XCTAssertEqual(menuFilterKey(keyCode: 0, characters: "a", command: true), .menu(.passThrough), "a ⌘-chord")
        XCTAssertEqual(menuFilterKey(keyCode: 0, characters: "a", control: true), .menu(.passThrough), "a ⌃-chord")
        XCTAssertEqual(menuFilterKey(keyCode: 48, characters: "\t"), .menu(.passThrough), "Tab")
        XCTAssertEqual(menuFilterKey(keyCode: 122, characters: "\u{F704}"), .menu(.passThrough), "F1")
        XCTAssertEqual(menuFilterKey(keyCode: 0, characters: nil), .menu(.passThrough))
        XCTAssertEqual(menuFilterKey(keyCode: 0, characters: ""), .menu(.passThrough), "a dead key")
    }

    /// `# x` is a header, `-` a separator, anything else an item.
    private func filtered(_ rows: [String], _ query: String) -> [String] {
        menuFilter(rows, query: query,
                   role: { $0 == "-" ? .separator : $0.hasPrefix("# ") ? .header : .item },
                   label: { $0 })
    }

    func testFilterMatchesASubstringIgnoringCaseAndOuterSpaces() {
        XCTAssertEqual(filtered(["Tile", "Stack", "Float"], "TA"), ["Stack"])
        XCTAssertEqual(filtered(["Tile", "Stack", "Float"], " l "), ["Tile", "Float"])
        XCTAssertEqual(filtered(["Tile", "Stack"], ""), ["Tile", "Stack"])
        XCTAssertEqual(filtered(["Tile", "Stack"], "  "), ["Tile", "Stack"], "spaces alone filter nothing")
        XCTAssertEqual(filtered(["Tile", "Stack"], "x"), [])
    }

    func testAHeaderStaysOnlyWithAMatchUnderIt() {
        let rows = ["# Layout", "Tile", "Float", "# Window", "Close", "Rename"]
        XCTAssertEqual(filtered(rows, "lo"), ["# Layout", "Float", "# Window", "Close"])
        XCTAssertEqual(filtered(rows, "ren"), ["# Window", "Rename"])
        XCTAssertEqual(filtered(rows, "layout"), [], "a header is not itself a match")
    }

    func testASeparatorStaysOnlyBetweenShownGroups() {
        let rows = ["Open", "-", "Copy", "-", "Close"]
        XCTAssertEqual(filtered(rows, "o"), ["Open", "-", "Copy", "-", "Close"])
        XCTAssertEqual(filtered(rows, "op"), ["Open", "-", "Copy"], "none trails")
        XCTAssertEqual(filtered(rows, "c"), ["Copy", "-", "Close"], "none leads")
        XCTAssertEqual(filtered(["Open", "-", "Paste", "-", "Close"], "o"), ["Open", "-", "Close"], "none doubles")
    }

    func testASeparatorEndsTheGroupOfTheHeaderAboveIt() {
        XCTAssertEqual(filtered(["# Layout", "Tile", "-", "Close"], "close"), ["Close"])
        XCTAssertEqual(filtered(["Open", "-", "# Layout", "Float"], "o"), ["Open", "-", "# Layout", "Float"])
    }
}
