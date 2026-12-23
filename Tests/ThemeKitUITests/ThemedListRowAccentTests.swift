// A row's own accent (`ListItem.accent`): it takes the place of the theme's
// `primary` on that row alone, and never colours the list's drop affordances.
import XCTest
import TestSupport
import SwiftUI
import AppKit
import ListCore
import Palette
import PaletteKit
@testable import ThemeKitUI

@MainActor
final class ThemedListRowAccentTests: XCTestCase {

    private let theme = resolve(Theme.dracula.spec)
    private let ink = HexColor(0x00C853)
    private let width: CGFloat = 240

    private func rows(_ change: (ListItem<String>) -> ListItem<String> = { $0 }) -> [ListItem<String>] {
        ["a", "b", "c"].map { id in
            let row = ListItem(id: id, primary: "Row \(id)")
            return id == "b" ? change(row) : row
        }
    }

    private func shot(_ items: [ListItem<String>], ink selectionInk: SelectionInk = .solidAccent,
                      in palette: ResolvedPalette? = nil, preview: ListPreview<String>) -> (px: [UInt8], w: Int, h: Int) {
        var style = ThemedListStyle()
        style.selectionInk = selectionInk
        style.draggable = true
        let r = rasterizeHosted(ThemedListView(items: items, style: style, palette: palette ?? theme, preview: preview),
                                width: width, height: 90)
        XCTAssertGreaterThan(r.w, 0, "the hosted view produced no bitmap")
        return r
    }

    /// The colour at a point of the list, as 0…255 channels.
    private func color(_ r: (px: [UInt8], w: Int, h: Int), x: CGFloat, y: CGFloat) -> [Int] {
        let s = CGFloat(r.w) / width
        let i = (Int(y * s) * r.w + Int(x * s)) * 4
        return (0 ..< 3).map { Int(r.px[i + $0]) }
    }

    private func assertNear(_ got: [Int], _ want: NSColor, _ message: String, line: UInt = #line) {
        let c = want.usingColorSpace(.sRGB)!
        let channels = [c.redComponent, c.greenComponent, c.blueComponent].map { Int(($0 * 255).rounded()) }
        for (g, w) in zip(got, channels) {
            XCTAssertEqual(g, w, accuracy: 3, "\(message): \(got) is not \(channels)", line: line)
        }
    }

    // The middle of a 30 pt row, right of its text.
    private let clear: CGFloat = 200

    func testTheHighlightedRowFillsInItsAccent() {
        let on = ListPreview<String>(highlight: "b")
        assertNear(color(shot(rows { $0.accented(self.ink) }, preview: on), x: clear, y: 45), NSColor(ink), "accent")
        assertNear(color(shot(rows(), preview: on), x: clear, y: 45), theme.primary, "no accent")
        assertNear(color(shot(rows { $0.accented(nil) }, preview: on), x: clear, y: 45), theme.primary, "nil")
    }

    /// The ink on the fill is picked against the accent, not against the theme's
    /// primary: black on a light accent, white on a dark one.
    func testTheInkOnTheFillContrastsWithTheAccent() {
        for (accent, dark) in [(HexColor(0xFFF176), true), (HexColor(0x1A237E), false)] {
            let r = shot(rows { $0.accented(accent) }, preview: ListPreview(highlight: "b"))
            let s = CGFloat(r.w) / width
            var extreme = dark ? 255 : 0
            for y in Int(32 * s) ..< Int(58 * s) {
                for x in Int(44 * s) ..< Int(100 * s) {
                    let green = Int(r.px[(y * r.w + x) * 4 + 1])
                    extreme = dark ? min(extreme, green) : max(extreme, green)
                }
            }
            XCTAssertTrue(dark ? extreme < 60 : extreme > 200, "\(accent): text ink reaches \(extreme)")
        }
    }

    /// Under `.wash` the fill is the accent at the theme's own wash strength: the row
    /// is drawn as in a theme that has the accent for its `primary`.
    func testTheWashTakesTheAccent() {
        let on = ListPreview<String>(selection: ["b"])
        let accented = theme.with(primary: NSColor(ink),
                                  selection: NSColor(ink).withAlphaComponent(theme.selection.alphaComponent))
        let r = shot(rows { $0.accented(self.ink) }, ink: .wash, preview: on)
        XCTAssertEqual(r.px, shot(rows(), ink: .wash, in: accented, preview: on).px)
        XCTAssertNotEqual(r.px, shot(rows(), ink: .wash, preview: on).px)
        assertNear(color(r, x: 1.5, y: 45), NSColor(ink), "accent bar")
    }

    func testAnotherRowKeepsTheThemesPrimary() {
        let r = shot(rows { $0.accented(self.ink) }, preview: ListPreview(highlight: "a"))
        assertNear(color(r, x: clear, y: 15), theme.primary, "row a")
        assertNear(color(r, x: clear, y: 45), theme.background!, "row b, not highlighted")
    }

    /// Nothing on a resting row reads `primary`, so an accent alone draws nothing.
    func testAnAccentAtRestDrawsNothing() {
        XCTAssertEqual(shot(rows { $0.accented(self.ink) }, preview: ListPreview()).px,
                       shot(rows(), preview: ListPreview()).px)
    }

    func testTheDropRingStaysInTheThemesPrimary() {
        let onto = ListPreview<String>(dropTarget: DropTarget(placement: .onto(id: "b")))
        XCTAssertEqual(shot(rows { $0.accented(self.ink) }, preview: onto).px, shot(rows(), preview: onto).px)
        XCTAssertNotEqual(shot(rows(), preview: onto).px, shot(rows(), preview: ListPreview()).px)
    }
}
