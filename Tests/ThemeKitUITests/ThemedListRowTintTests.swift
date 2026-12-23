// `ListItem.tintsContent`, `ThemedListStyle.showsCheckColumn` and `ringsHighlightFill`:
// what they draw, read back from the pixels.
import XCTest
import TestSupport
import SwiftUI
import AppKit
import ListCore
import Palette
import PaletteKit
import ThemeKit
@testable import ThemeKitUI

@MainActor
final class ThemedListRowTintTests: XCTestCase {

    private let theme = resolve(Theme.dracula.spec)
    private let width: CGFloat = 240
    private typealias Raster = (px: [UInt8], w: Int, h: Int)

    private func shot(_ row: ListItem<String>, highlighted: Bool = false,
                      _ configure: (inout ThemedListStyle) -> Void = { _ in }) -> Raster {
        var style = ThemedListStyle()
        configure(&style)
        let r = rasterizeHosted(ThemedListView(items: [row], style: style, palette: theme,
                                               preview: ListPreview(highlight: highlighted ? row.id : nil)),
                                width: width, height: 30)
        XCTAssertGreaterThan(r.w, 0, "the hosted view produced no bitmap")
        return (r.px, r.w, r.h)
    }

    private func channels(_ color: NSColor) -> [Int] {
        let c = color.usingColorSpace(.sRGB)!
        return [c.redComponent, c.greenComponent, c.blueComponent].map { Int(($0 * 255).rounded()) }
    }

    /// How many pixels between two x's are drawn in `color`: more than half of the way
    /// to it from the background, because a thin stroke has no pixel to itself.
    private func inked(_ color: NSColor, in r: Raster, x: Range<CGFloat>) -> Int {
        let s = CGFloat(r.w) / width, from = channels(theme.background!), to = channels(color)
        var n = 0
        for y in 0 ..< r.h {
            for px in Int(x.lowerBound * s) ..< Int(x.upperBound * s) {
                let at = (0 ..< 3).map { Int(r.px[(y * r.w + px) * 4 + $0]) }
                let dot = (0 ..< 3).reduce(0) { $0 + (at[$1] - from[$1]) * (to[$1] - from[$1]) }
                let whole = (0 ..< 3).reduce(0) { $0 + (to[$1] - from[$1]) * (to[$1] - from[$1]) }
                let t = Double(dot) / Double(whole)
                let onTheWay = (0 ..< 3).allSatisfy {
                    abs(Double(at[$0] - from[$0]) - t * Double(to[$0] - from[$0])) < 12
                }
                if t > 0.5, onTheWay { n += 1 }
            }
        }
        return n
    }

    /// How many pixels between two x's are `color`.
    private func count(_ color: NSColor, in r: Raster, x: Range<CGFloat>) -> Int {
        let s = CGFloat(r.w) / width
        let want = channels(color)
        var n = 0
        for y in 0 ..< r.h {
            for px in Int(x.lowerBound * s) ..< Int(x.upperBound * s) {
                let i = (y * r.w + px) * 4
                if (0 ..< 3).allSatisfy({ abs(Int(r.px[i + $0]) - want[$0]) <= 3 }) { n += 1 }
            }
        }
        return n
    }

    /// `color` at `alpha` over the list's background.
    private func washed(_ color: NSColor, _ alpha: CGFloat) -> NSColor {
        theme.background!.usingColorSpace(.sRGB)!.blended(withFraction: alpha, of: color.usingColorSpace(.sRGB)!)!
    }

    private func row(_ tint: ListTint, checked: Bool = false, disabled: Bool = false) -> ListItem<String> {
        ListItem(id: "r", image: phosphorImage("stack", pt: 15), primary: "Stack it", tint: tint,
                 isDisabled: disabled, axChecked: checked)
    }

    // The image column is 10…30 and the text starts at 38; the bar is 0…3.
    private let bar: Range<CGFloat> = 0 ..< 3, image: Range<CGFloat> = 10 ..< 30, text: Range<CGFloat> = 38 ..< 120

    func testATintColoursTheBarOrTheContent() {
        let plain = shot(row(.secondary))
        XCTAssertGreaterThan(count(theme.secondary, in: plain, x: bar), 0)
        XCTAssertEqual(inked(theme.secondary, in: plain, x: image) + inked(theme.secondary, in: plain, x: text), 0)

        let tinted = shot(row(.secondary).tintingContent())
        XCTAssertEqual(count(theme.secondary, in: tinted, x: bar), 0, "no bar")
        XCTAssertGreaterThan(inked(theme.secondary, in: tinted, x: image), 0, "the image")
        XCTAssertGreaterThan(inked(theme.secondary, in: tinted, x: text), 0, "the title")
    }

    func testWithoutATintTheContentKeepsItsColours() {
        XCTAssertEqual(shot(row(.none).tintingContent()).px, shot(row(.none)).px)
    }

    func testADisabledRowLooksDisabledInAnyTint() {
        let r = shot(row(.error, disabled: true).tintingContent())
        XCTAssertEqual(inked(theme.error, in: r, x: 0 ..< width), 0)
    }

    func testTheHighlightTakesTheTint() {
        let lit = row(.error).tintingContent()
        let clear: Range<CGFloat> = 150 ..< 220                         // right of the text
        XCTAssertGreaterThan(count(theme.error, in: shot(lit, highlighted: true) { $0.selectionInk = .solidAccent },
                                   x: clear), 1000, "solid")
        let wash = shot(lit, highlighted: true) { $0.selectionInk = .wash }
        XCTAssertGreaterThan(count(washed(theme.error, 0.16), in: wash, x: clear), 1000, "a 16% wash")
        XCTAssertEqual(count(theme.error, in: wash, x: clear), 0, "no ring unless asked")
        let ringed = shot(lit, highlighted: true) {
            $0.selectionInk = .wash; $0.roundedSelection = true; $0.ringsHighlightFill = true
        }
        XCTAssertGreaterThan(count(theme.error, in: ringed, x: clear), 100, "the ring")
        XCTAssertGreaterThan(count(washed(theme.error, 0.16), in: ringed, x: clear), 1000, "around the wash")
    }

    func testAHeaderTakesTheTint() {
        let header = ListItem(id: "h", primary: "LAYOUT", tint: .secondary, kind: .sectionHeader())
        XCTAssertEqual(inked(theme.secondary, in: shot(header), x: 0 ..< width), 0)
        XCTAssertGreaterThan(inked(theme.secondary, in: shot(header.tintingContent()), x: 0 ..< width), 0)
    }

    func testTheCheckColumnMovesTheRowOverAndMarksCheckedRows() {
        func columned(_ item: ListItem<String>) -> Raster { shot(item) { $0.showsCheckColumn = true } }
        let checked = columned(row(.none, checked: true)), unchecked = columned(row(.none))
        let mark: Range<CGFloat> = 10 ..< 28
        XCTAssertGreaterThan(inked(theme.primary, in: checked, x: mark), 0)
        XCTAssertEqual(inked(theme.primary, in: unchecked, x: mark), 0)
        XCTAssertGreaterThan(inked(theme.primary, in: columned(row(.error, checked: true).tintingContent()), x: mark), 0,
                             "the mark keeps the theme's primary")
        // Everything after the column is the row without one, 18 pt to the right.
        let bare = shot(row(.none)), s = CGFloat(bare.w) / width
        let shift = Int(18 * s) * 4, stride = bare.w * 4, n = Int(100 * s) * 4, x0 = Int(10 * s) * 4
        for y in 0 ..< bare.h {
            let a = y * stride + x0
            XCTAssertEqual(Array(bare.px[a ..< a + n]), Array(unchecked.px[a + shift ..< a + shift + n]), "line \(y)")
        }
    }

    func testTheMeasuredWidthCountsTheCheckColumnAndTheHeavierTitle() {
        let c = ListController<String>()
        // A title long enough for the weight to show past the rounding.
        let items = [ListItem(id: "r", primary: "A title that is heavier when it is the current one")]
        let bare = c.fittingWidth(of: items, maxWidth: 999, palette: theme)
        c.style.showsCheckColumn = true
        XCTAssertEqual(c.fittingWidth(of: items, maxWidth: 999, palette: theme), bare + 18)
        // A monospaced font is as wide in any weight.
        var spec = Theme.dracula.spec
        spec.font = .system
        let proportional = resolve(spec)
        XCTAssertGreaterThan(c.fittingWidth(of: items.map { $0.emphasized() }, maxWidth: 999, palette: proportional),
                             c.fittingWidth(of: items, maxWidth: 999, palette: proportional))
    }
}
