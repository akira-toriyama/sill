// ThemedFABView (SwiftUI-native) — REAL RENDER tests, not logic tests.
//
// The widget no longer produces an AppKit view to reach into (ThemedFAB's
// probe tests stay on the AppKit widget), so the evidence for the native view
// is the drawn side itself: rasterise through `ImageRenderer` and read pixels
// back — the fixed circular geometry, the role colours each state paints
// (role fill, `onPrimary`/`onSecondary` glyph ink, the `contrastInk`
// stateOverlay wash, `disabledFill`/`disabledInk`), the dp8→dp12 elevation
// shadow, the primary focus ring, and the theming tiers. Every case renders a
// STILL state (the `preview…` overrides), so no clock runs and a frame is
// deterministic. The shadow and the focus ring draw OUTSIDE the control's
// bounds, so those cases render inside a padded frame to keep the overdraw
// in the raster.
//
// (CI-only: XCTest needs a full Xcode.)
import XCTest
import SwiftUI
import AppKit
import TestSupport
@testable import Palette
@testable import PaletteKit
@testable import ThemeKit
@testable import ThemeKitUI

@MainActor
final class ThemedFABRenderTests: XCTestCase {

    private let dracula = resolve(Theme.dracula.spec)
    private let gruvbox = resolve(Theme.gruvbox.spec)
    private let cobalt  = resolve(Theme.cobalt2.spec)

    override func setUp() {
        super.setUp()
        // Tier 3 — a known process default, so "fell through to pal" is
        // distinguishable from "picked up the wrong theme".
        setPalette(cobalt)
    }

    /// A fill probe clear of the icon: centre-x, 6 pt from the top — inside a
    /// large (Ø 56) circle (22 pt from centre < r 28) but above the 28 pt icon
    /// block (which spans 14…42 pt).
    private func fillProbe(_ r: Raster) -> RGBA {
        r.at(dpx(28), dpx(6))
    }

    func testCircularIsItsFixedSquare() {
        let large = render(ThemedFABView(palette: dracula))
        XCTAssertEqual(large.w, dpx(56), "large circular = Ø 56")
        XCTAssertEqual(large.h, dpx(56))
        XCTAssertEqual(render(ThemedFABView(palette: dracula, size: .small)).w, dpx(40),
                       "small circular = Ø 40")
    }

    func testExtendedIsAPillOfTheSizeHeight() {
        let r = render(ThemedFABView(palette: dracula, variant: .extended, label: "Create"))
        XCTAssertEqual(r.h, dpx(48), "large extended height = 48")
        XCTAssertGreaterThan(r.w, dpx(48), "icon + label extend the pill past its min width")
        let bare = render(ThemedFABView(palette: dracula, variant: .extended, label: ""))
        XCTAssertLessThan(bare.w, r.w, "the label extends the intrinsic width")
    }

    func testPrimaryRolePaintsPrimaryFillAndOnPrimaryGlyph() {
        let r = render(ThemedFABView(palette: dracula))
        assertHue(fillProbe(r), is: dracula.primary, "the circular fill is the primary role")
        assertHue(r.at(dpx(28), dpx(28)), is: dracula.onPrimary(),
                  "the plus glyph crosses the centre in onPrimary ink")
    }

    func testSecondaryRolePaintsSecondaryFillAndOnSecondaryGlyph() {
        let r = render(ThemedFABView(palette: dracula, role: .secondary))
        assertHue(fillProbe(r), is: dracula.secondary, "the secondary role fill")
        assertHue(r.at(dpx(28), dpx(28)), is: dracula.onSecondary(),
                  "…with the onSecondary contrast ink")
    }

    func testDisabledPaintsDisabledFillAndIgnoresHover() {
        let r = render(ThemedFABView(palette: dracula, enabled: false, previewHovered: true))
        assertHue(fillProbe(r), is: dracula.disabledFill,
                  "a disabled FAB fills disabledFill — the role accent must drop out")
        assertHue(r.at(dpx(28), dpx(28)), is: dracula.disabledInk,
                  "…and the glyph greys to disabledInk")
    }

    /// The environment side of the family enabled rule: `enabled` is the
    /// argument ∧ `@Environment(\.isEnabled)`, so an ancestor `.disabled(true)`
    /// paints the SAME disabled pixels as `enabled: false` (stock-control parity).
    func testAncestorDisabledPaintsTheDisabledState() {
        let fab = { [self] (enabled: Bool) in
            ThemedFABView(palette: dracula, enabled: enabled)
        }
        let r = render(fab(true).disabled(true))
        assertHue(fillProbe(r), is: dracula.disabledFill,
                  "an ancestor .disabled(true) drops the role fill")
        XCTAssertEqual(r.px, render(fab(false)).px,
                       "…matching enabled: false byte-for-byte")
    }

    // MARK: - interaction states (forced via the preview overrides)

    func testHoverWashesContrastInkOverTheRoleFill() {
        let e = dracula.stateOverlay(.hover, on: .contrastInk(on: dracula.primary))
        let r = render(ThemedFABView(palette: dracula, previewHovered: true))
        assertHue(fillProbe(r), is: blend(e, on: dracula.primary),
                  "the hover wash is contrastInk-on-primary at the hover alpha")
    }

    func testPressedIsTheStrongerWash() {
        let e = dracula.stateOverlay(.pressed, on: .contrastInk(on: dracula.primary))
        let r = render(ThemedFABView(palette: dracula, previewPressed: true))
        assertHue(fillProbe(r), is: blend(e, on: dracula.primary),
                  "the pressed wash is the stronger tier on the same base")
    }

    // MARK: - elevation (the shadow draws OUTSIDE bounds ⇒ padded renders)

    func testRestingElevationCastsAShadowAndDisabledIsFlat() {
        let pad: CGFloat = 20
        let rest = render(ThemedFABView(palette: dracula).padding(pad))
        // dp8: blur 8, dy +3 — just below the capsule bottom (y = pad + 56) the
        // shadow must read. Probe 4 pt below the rim, past the edge AA.
        XCTAssertGreaterThan(rest.at(dpx(pad + 28), dpx(pad + 60)).a, 0.05,
                             "a resting FAB floats on the dp8 shadow")
        let disabled = render(ThemedFABView(palette: dracula, enabled: false).padding(pad))
        XCTAssertEqual(disabled.at(dpx(pad + 28), dpx(pad + 60)).a, 0, accuracy: 0.02,
                       "a disabled FAB sits flat — no shadow")
    }

    func testPressDeepensTheElevation() {
        let pad: CGFloat = 20
        // dp12 reaches farther down than dp8 (blur 12 > 8, dy 7 > 3): probe
        // 12 pt below the rim, where the dp8 tail has effectively faded.
        let below = dpx(20 + 56 + 12)
        let rest = render(ThemedFABView(palette: dracula).padding(pad))
        let pressed = render(ThemedFABView(palette: dracula, previewPressed: true).padding(pad))
        XCTAssertGreaterThan(pressed.at(dpx(20 + 28), below).a,
                             rest.at(dpx(20 + 28), below).a + 0.02,
                             "pressing deepens dp8 → dp12")
    }

    // MARK: - focus (ring only, no wash — unlike the checkbox)

    func testFocusStrokesThePrimaryRingOutsideThePill() {
        let pad: CGFloat = 20
        let r = render(ThemedFABView(palette: dracula, previewFocused: true).padding(pad))
        // Ring path = the capsule inset by −2, stroke 2 centred on it ⇒ the
        // stroke spans 1…3 pt outside the rim; probe its middle at centre-x.
        assertHue(r.at(dpx(pad + 28), dpx(pad - 2)), is: dracula.primary,
                  "the focus ring strokes the primary role")
        assertHue(fillProbe(render(ThemedFABView(palette: dracula, previewFocused: true))),
                  is: dracula.primary,
                  "focus paints NO wash — the fill stays the bare role colour")
    }

    // MARK: - the three theming tiers, read off the painted fill

    func testFallsBackToTheProcessDefault() {
        assertHue(fillProbe(render(ThemedFABView())), is: cobalt.primary,
                  "no explicit argument and no ancestor theme ⇒ pal")
    }

    func testAmbientThemeBeatsTheProcessDefault() {
        assertHue(fillProbe(render(ThemedFABView().sillTheme(dracula))), is: dracula.primary,
                  "ambient .sillTheme wins over pal")
    }

    func testExplicitArgumentBeatsTheAmbientTheme() {
        assertHue(fillProbe(render(ThemedFABView(palette: gruvbox).sillTheme(dracula))),
                  is: gruvbox.primary,
                  "explicit palette wins over ambient")
    }
}
