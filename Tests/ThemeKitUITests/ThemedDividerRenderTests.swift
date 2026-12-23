// ThemedDividerView (SwiftUI-native) — REAL RENDER tests, not logic tests.
//
// The widget no longer produces an AppKit view to reach into, so the
// PaletteEnvironmentTests idiom (host, force layout, read the produced NSView)
// has no seam here. The equivalent evidence for a native view is the drawn
// side itself: rasterise through `ImageRenderer` and read pixels back —
// where the rule landed, that the variants inset it, and that the theming
// tiers pick the palette the pixels were actually painted with.
//
// The tier cases sample the LABEL GAP, not the rule: a derived `border` is
// neutral@0.10 (white on every dark theme — indistinguishable across themes),
// while the gap fills with the theme's opaque `background`, which does differ.
//
// (CI-only: XCTest needs a full Xcode.)
import XCTest
import SwiftUI
import AppKit
import TestSupport
@testable import Palette
@testable import PaletteKit
@testable import ThemeKitUI

private extension Raster {
    /// Max alpha over a short vertical band around `y` — the rule is 1–2
    /// device pixels thin and its exact row depends on the display scale
    /// the renderer hands the view, so probe a band, not a single row.
    func maxAlpha(x: Int, yBand y: Int, half: Int = 2) -> Double {
        (max(0, y - half)...min(h - 1, y + half)).map { at(x, $0).a }.max() ?? 0
    }
}

@MainActor
final class ThemedDividerRenderTests: XCTestCase {

    private let dracula = resolve(Theme.dracula.spec)
    private let gruvbox = resolve(Theme.gruvbox.spec)
    private let cobalt  = resolve(Theme.cobalt2.spec)

    override func setUp() {
        super.setUp()
        // Tier 3 — a known process default, so "fell through to pal" is
        // distinguishable from "picked up the wrong theme".
        setPalette(cobalt)
    }

    /// The divider fixes its own thin axis and the frame centres it, so the
    /// rule lands at the image centre.
    private func render<V: View>(_ view: V, width: CGFloat, height: CGFloat) -> Raster {
        TestSupport.render(view.frame(width: width, height: height))
    }

    // MARK: - geometry: the rule is where the AppKit widget put it

    func testHorizontalRuleSitsAtTheVerticalCentre() {
        let r = render(ThemedDividerView(palette: dracula), width: 320, height: 40)
        let midY = r.h / 2, midX = r.w / 2
        XCTAssertGreaterThan(r.maxAlpha(x: midX, yBand: midY), 0.05,
                             "a fullWidth rule paints the centre band")
        XCTAssertGreaterThan(r.maxAlpha(x: 2, yBand: midY), 0.05, "…flush to the leading edge")
        XCTAssertGreaterThan(r.maxAlpha(x: r.w - 3, yBand: midY), 0.05, "…and the trailing edge")
        XCTAssertEqual(r.maxAlpha(x: midX, yBand: midY - 8), 0, "nothing above the rule")
        XCTAssertEqual(r.maxAlpha(x: midX, yBand: midY + 8), 0, "nothing below the rule")
    }

    func testInsetVariantStartsAtTheGutter() {
        let r = render(ThemedDividerView(palette: dracula, variant: .inset),
                       width: 320, height: 40)
        let midY = r.h / 2
        XCTAssertEqual(r.maxAlpha(x: dpx(10), yBand: midY), 0,
                       "inside the 72 pt gutter the rule is absent")
        XCTAssertGreaterThan(r.maxAlpha(x: dpx(200), yBand: midY), 0.05,
                             "past the gutter the rule is present")
        XCTAssertGreaterThan(r.maxAlpha(x: r.w - 3, yBand: midY), 0.05,
                             "inset is leading-only")
    }

    func testMiddleVariantInsetsBothEnds() {
        let r = render(ThemedDividerView(palette: dracula, variant: .middle),
                       width: 320, height: 40)
        let midY = r.h / 2
        XCTAssertEqual(r.maxAlpha(x: dpx(8), yBand: midY), 0, "16 pt leading margin")
        XCTAssertEqual(r.maxAlpha(x: r.w - 1 - dpx(8), yBand: midY), 0, "16 pt trailing margin")
        XCTAssertGreaterThan(r.maxAlpha(x: r.w / 2, yBand: midY), 0.05, "rule between the margins")
    }

    func testVerticalRuleFillsTheHeight() {
        let r = render(ThemedDividerView(palette: dracula, orientation: .vertical),
                       width: 40, height: 120)
        let midX = r.w / 2
        for y in [2, r.h / 2, r.h - 3] {
            let band = (max(0, midX - 2)...min(r.w - 1, midX + 2)).map { r.at($0, y).a }.max() ?? 0
            XCTAssertGreaterThan(band, 0.05, "vertical rule paints the centre column at y=\(y)")
        }
        XCTAssertEqual(r.at(midX - 8, r.h / 2).a, 0, "nothing left of the rule")
        XCTAssertEqual(r.at(midX + 8, r.h / 2).a, 0, "nothing right of the rule")
    }

    func testRulePaintsTheBorderRoleOverTheSurface() {
        // Composite the divider over the theme background and check the rule
        // pixel equals background blended with border@alpha — i.e. the rule is
        // painted with the canonical `border` role, not some invented colour.
        let bg = dracula.background!
        let r = render(ZStack { Color(nsColor: bg); ThemedDividerView(palette: dracula) },
                       width: 320, height: 40)
        let midY = r.h / 2, midX = r.w / 2
        // The rule row: the band pixel that differs most from the background.
        let b = sRGB(bg)
        let ruleY = (midY - 2...midY + 2).max { a, c in
            let pa = r.at(midX, a), pc = r.at(midX, c)
            return abs(pa.r - b.r) + abs(pa.g - b.g) + abs(pa.b - b.b)
                 < abs(pc.r - b.r) + abs(pc.g - b.g) + abs(pc.b - b.b)
        }!
        assertHue(r.at(midX, ruleY), is: blend(dracula.border, on: bg), "rule = border role over the surface")
    }

    // MARK: - the label gap (and the theming tiers, read through it)

    /// Sample inside the gap but clear of the glyph: label "x" is ~6 pt wide,
    /// the gap runs to half-width + 11 pt (pad 10 + the +2 measure margin), so
    /// +8 pt from centre is surface fill in every catalog font.
    private func gapProbe(_ r: Raster) -> RGBA {
        r.at(r.w / 2 + dpx(8), r.h / 2)
    }

    func testLabelCutsAGapFilledWithTheSurface() {
        let red = NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)
        let r = render(ThemedDividerView(palette: dracula, label: "x", surface: red),
                       width: 320, height: 40)
        assertHue(gapProbe(r), is: red, "explicit surface fills the gap")
        XCTAssertGreaterThan(r.maxAlpha(x: dpx(40), yBand: r.h / 2), 0.05,
                             "the rule still runs outside the gap")
    }

    func testGapDefaultsToTheThemeBackground() {
        let r = render(ThemedDividerView(palette: dracula, label: "x"), width: 320, height: 40)
        assertHue(gapProbe(r), is: dracula.background!, "no surface ⇒ palette.background")
    }

    // The three theming tiers — the PaletteEnvironmentTests contract, read off
    // the actually-painted gap because there is no AppKit view to ask.

    func testFallsBackToTheProcessDefault() {
        let r = render(ThemedDividerView(label: "x"), width: 320, height: 40)
        assertHue(gapProbe(r), is: cobalt.background!,
                    "no explicit argument and no ancestor theme ⇒ pal")
    }

    func testAmbientThemeBeatsTheProcessDefault() {
        let r = render(ThemedDividerView(label: "x").sillTheme(dracula), width: 320, height: 40)
        assertHue(gapProbe(r), is: dracula.background!, "ambient .sillTheme wins over pal")
    }

    func testExplicitArgumentBeatsTheAmbientTheme() {
        let r = render(ThemedDividerView(palette: gruvbox, label: "x").sillTheme(dracula),
                       width: 320, height: 40)
        assertHue(gapProbe(r), is: gruvbox.background!, "explicit palette wins over ambient")
    }
}
