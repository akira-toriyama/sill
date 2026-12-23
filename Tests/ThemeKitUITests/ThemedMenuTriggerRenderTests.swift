// ThemedMenuTriggerView (SwiftUI-native) — REAL RENDER tests.
//
// The controller behind the trigger (`ThemedMenu`) keeps its own coverage in
// `ThemedMenuTests`; these cases prove the TRIGGER side of the 2026-08-02
// migration: the view produces NO AppKit control (the button is
// `ThemedButtonView`), it lays the shared `PopupAnchorNSView` under itself for
// `present(from:)`, and it draws the outlined trigger chrome through the three
// theming tiers. Rasterised via `NSHostingView` + `cacheDisplay`, NOT
// `ImageRenderer`: ImageRenderer paints an NSViewRepresentable (here the
// invisible anchor proxy in `.background`) as an OPAQUE placeholder graphic,
// which bleeds through the outlined button's clear fill (measured 2026-08-02) —
// any proxy-bearing view must raster through a real hosting view.
//
// (CI-only: XCTest needs a full Xcode.)
import XCTest
import SwiftUI
import AppKit
import TestSupport
@testable import Palette
@testable import PaletteKit
@testable import ThemeKitUI

@MainActor
final class ThemedMenuTriggerRenderTests: XCTestCase {

    private let dracula = resolve(Theme.dracula.spec)
    private let gruvbox = resolve(Theme.gruvbox.spec)
    private let cobalt  = resolve(Theme.cobalt2.spec)

    override func setUp() {
        super.setUp()
        setPalette(cobalt)
    }

    private let items: [ThemedMenu.MenuItem] = [
        ThemedMenu.MenuItem("New Window", shortcut: "⌘N"),
        ThemedMenu.MenuItem("Open…"),
    ]

    // MARK: - raster helpers (hosting + cacheDisplay — see header; 1x scale,
    // an offscreen view has no window to inherit a backing scale from)

    private func render<V: View>(_ view: V) -> Raster {
        let h = NSHostingView(rootView: view.fixedSize())
        h.frame = NSRect(x: 0, y: 0, width: 400, height: 100)
        h.layoutSubtreeIfNeeded()
        let fit = h.fittingSize
        h.frame = NSRect(origin: .zero, size: fit)
        h.layoutSubtreeIfNeeded()
        return drawn(rasterize(h))
    }

    /// The outlined resting stroke: strokeBorder puts the 1 pt stroke fully
    /// inside the edge — at 1x that is the top pixel row, at centre-x.
    private func edge(_ r: Raster) -> RGBA {
        r.at(r.w / 2, 0)
    }

    // MARK: - native-ness + the anchor plumbing

    private func firstSubview<T: NSView>(_ v: NSView, of type: T.Type) -> T? {
        if let x = v as? T { return x }
        for s in v.subviews { if let x = firstSubview(s, of: type) { return x } }
        return nil
    }

    func testTriggerIsSwiftUINativeWithAnAnchorUnderneath() {
        let h = NSHostingView(rootView:
            ThemedMenuTriggerView(palette: dracula, items: items).fixedSize())
        h.frame = NSRect(x: 0, y: 0, width: 240, height: 80)
        h.layoutSubtreeIfNeeded()
        _ = h.fittingSize
        h.layoutSubtreeIfNeeded()

        XCTAssertNil(firstSubview(h, of: NSControl.self),
                     "the trigger is ThemedButtonView (SwiftUI), not an AppKit control")
        guard let anchor = firstSubview(h, of: PopupAnchorNSView.self) else {
            XCTFail("no PopupAnchorNSView under the trigger"); return
        }
        XCTAssertGreaterThan(anchor.frame.width, 60,
                             "the anchor is coextensive with the trigger, not zero-sized")
        XCTAssertGreaterThan(anchor.frame.height, 20,
                             "…in both axes (present(from:) placement + click exemption need it)")
        XCTAssertNil(anchor.hitTest(NSPoint(x: anchor.frame.midX, y: anchor.frame.midY)),
                     "the anchor never intercepts the trigger's clicks")
    }

    // MARK: - the drawn trigger (outlined chrome, three theming tiers)

    func testTriggerDrawsTheOutlinedStroke() {
        let r = render(ThemedMenuTriggerView(palette: dracula, items: items))
        assertHue(edge(r), is: dracula.primary,
                  "the trigger rests as an outlined primary button")
    }

    func testFallsBackToTheProcessDefault() {
        assertHue(edge(render(ThemedMenuTriggerView(items: items))),
                  is: cobalt.primary, "no explicit argument and no ancestor theme ⇒ pal")
    }

    func testAmbientThemeBeatsTheProcessDefault() {
        assertHue(edge(render(ThemedMenuTriggerView(items: items).sillTheme(dracula))),
                  is: dracula.primary, "ambient .sillTheme wins over pal")
    }

    func testExplicitArgumentBeatsTheAmbientTheme() {
        assertHue(edge(render(ThemedMenuTriggerView(palette: gruvbox, items: items)
                                .sillTheme(dracula))),
                  is: gruvbox.primary, "explicit palette wins over ambient")
    }
}
