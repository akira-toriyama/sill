// The display restoration seams (t-q6ay, sill side):
//
//   1. `ListItem.isDimmed` / `dimmed(_:)` — a STANDING fade (facet's hidden
//      windows) that keeps everything `isDisabled` would take down: the row
//      stays selectable, liftable, hoverable, and out of the pure projection.
//   2. header KIND glyph — a section header now draws its `ListItem.image`
//      (facet: funnel = matched / tray = holding); the header branch used to
//      drop the image on the floor while the `.row` branch drew it.
//   3. `showsTitleTooltips` — hover tips carrying the full title +
//      secondary/sub-line, the read-the-whole-title affordance for a list
//      whose horizontal content scroll is off.
//
// Logic drives the internal rules directly (@testable); the render half
// rasterises via `NSHostingView` + `cacheDisplay` like FreezeSeamRenderTests.
// String ids on purpose (t-8xqf).
//
// (CI-only: XCTest needs a full Xcode.)
import XCTest
import TestSupport
import SwiftUI
import AppKit
import ListCore
@testable import Palette
@testable import PaletteKit
@testable import ThemeKit
@testable import ThemeKitUI

@MainActor
final class ThemedListDisplaySeamsTests: XCTestCase {

    private let theme = resolve(Theme.dracula.spec)

    // MARK: 1 — isDimmed

    func testDimmedDefaultsOffAndCopyMethodSetsIt() {
        let plain = ListItem<String>(id: "x", primary: "x")
        XCTAssertFalse(plain.isDimmed)
        XCTAssertTrue(plain.dimmed().isDimmed)
        XCTAssertFalse(plain.dimmed().dimmed(false).isDimmed)
        // A statement ABOUT the row — the pure cores must never see it.
        XCTAssertEqual(plain.dimmed().asRow, plain.asRow)
    }

    func testDimmedKeepsTheRowLiftableAndLaidOutHeight() {
        let m = ListMetrics.forDensity(.comfortable)
        let row = ListItem<String>(id: "x", primary: "x")
        XCTAssertEqual(row.dimmed().laidOutHeight(m), row.laidOutHeight(m))

        var style = ThemedListStyle()
        style.draggable = true
        let v = ThemedListView<String>(items: [row.dimmed()], style: style, palette: theme)
        XCTAssertTrue(v.isDragSource(row.dimmed()),
                      "a dimmed row must stay a drag source — that is the whole point vs isDisabled")
    }

    func testDimmedFadesTheRowButKeepsTheSelectionVisible() {
        func shot(_ items: [ListItem<String>], selection: Set<String> = []) -> Raster {
            var style = ThemedListStyle()
            style.selectionMode = .single
            return raster(ThemedListView<String>(items: items, style: style, palette: theme,
                                                 preview: ListPreview(selection: selection)))
        }
        let items = [ListItem<String>(id: "a", primary: "First"),
                     ListItem<String>(id: "b", primary: "Second")]
        let dimmedItems = items.map { $0.id == "b" ? $0.dimmed() : $0 }

        XCTAssertGreaterThan(shot(dimmedItems).visibleDifference(from: shot(items)).count, 0,
                             "the dim must change the drawn row")
        // Selected + dimmed still shows the selection wash: it must differ from
        // the same dimmed list with NOTHING selected.
        XCTAssertGreaterThan(shot(dimmedItems, selection: ["b"]).visibleDifference(from: shot(dimmedItems)).count, 0,
                             "a dimmed row's selection must remain visible")
    }

    // MARK: 2 — header glyph

    private func header(_ image: NSImage?, emphasized: Bool = false) -> [ListItem<String>] {
        var h = ListItem<String>(id: "H", image: image, primary: "Matched",
                                 kind: .sectionHeader(subtitle: "2 windows"))
        h.isEmphasized = emphasized
        return [h, ListItem<String>(id: "r", primary: "row")]
    }

    private func shot(_ items: [ListItem<String>]) -> Raster {
        raster(ThemedListView<String>(items: items, style: ThemedListStyle(), palette: theme,
                                      preview: ListPreview()))
    }

    func testHeaderDrawsItsGlyph() {
        let glyph = phosphorImage("funnel", pt: 14)
        XCTAssertNotNil(glyph)
        let d = shot(header(glyph)).visibleDifference(from: shot(header(nil)))
        XCTAssertGreaterThan(d.count, 0, "a header with an image must draw it — it used to be dropped")
    }

    func testEmphasizedHeaderGlyphRidesTheAccent() {
        let glyph = phosphorImage("funnel", pt: 14)
        let d = shot(header(glyph, emphasized: true))
            .visibleDifference(from: shot(header(nil, emphasized: true)), matching: theme.primary)
        XCTAssertGreaterThan(d.count, 0)
        XCTAssertTrue(d.hitsColor, "an emphasized header's glyph must tint `primary` with the title")
    }

    // MARK: 3 — showsTitleTooltips

    private func rowFor(_ item: ListItem<String>, tooltips: Bool) -> ThemedListRow<String> {
        var style = ThemedListStyle()
        style.showsTitleTooltips = tooltips
        return ThemedListRow(item: item, metrics: .forDensity(.comfortable), style: style,
                             palette: theme, isSelected: false, isHighlighted: false)
    }

    func testHelpTextOffByDefault() {
        let item = ListItem<String>(id: "a", primary: "Title", secondary: "sub")
        XCTAssertNil(rowFor(item, tooltips: false).helpText)
    }

    func testHelpTextJoinsTitleAndSecondary() {
        let full = ListItem<String>(id: "a", primary: "Safari", secondary: "GitHub — PRs")
        XCTAssertEqual(rowFor(full, tooltips: true).helpText, "Safari — GitHub — PRs")
        let bare = ListItem<String>(id: "b", primary: "Notes")
        XCTAssertEqual(rowFor(bare, tooltips: true).helpText, "Notes")
        let header = ListItem<String>(id: "H", primary: "Workspace A",
                                      kind: .sectionHeader(subtitle: "3 windows"))
        XCTAssertEqual(rowFor(header, tooltips: true).helpText, "Workspace A — 3 windows")
        let sep = ListItem<String>(id: "s", primary: "", kind: .separator)
        XCTAssertNil(rowFor(sep, tooltips: true).helpText)
    }

    // MARK: raster helpers (comparators mirror ThemedListRestoreSeamsTests)

    private let width: CGFloat = 320
    private let height: CGFloat = 200

    private func raster<V: View>(_ view: V) -> Raster {
        drawn(rasterizeHosted(view, width: width, height: height))
    }
}
