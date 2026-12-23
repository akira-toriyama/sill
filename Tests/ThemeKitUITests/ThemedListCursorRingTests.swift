// The keyboard cursor ring is drawn wherever the cursor can BE — the guard on
// the regression where a `.row`-only ring made the cursor invisible on section
// headers: it seeds on the first row (a header whenever the list has sections),
// a section jump parks on an empty group's header, and arrows walk through
// headers — so the cursor vanished mid-walk while Enter still acted on the
// invisible row (facet #448).
//
// These cases rasterise and compare, because "the ring is drawn" is a claim
// about pixels and XCTest proves logic, not SwiftUI render. Hosted in an
// `NSHostingView` — `ImageRenderer` draws nothing inside this widget's
// `ScrollView`/`LazyVStack` (measured in #175).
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
final class ThemedListCursorRingTests: XCTestCase {

    private let theme = resolve(Theme.dracula.spec)
    private let width: CGFloat = 300
    private let height: CGFloat = 260

    /// header(0) + three rows + a separator + a row — every cursor-stop kind.
    private var items: [ListItem<Int>] {
        [ListItem(id: 0, primary: "section", kind: .sectionHeader(subtitle: nil)),
         ListItem(id: 1, primary: "row one"),
         ListItem(id: 2, primary: "row two"),
         ListItem(id: 3, primary: "row three"),
         ListItem(id: 4, primary: "", kind: .separator),
         ListItem(id: 5, primary: "row four")]
    }

    private func render(highlight: Int?) -> Raster {
        var style = ThemedListStyle()
        style.highlightStyle = .outline
        let view = ThemedListView<Int>(items: items,
                                       highlight: .constant(highlight),
                                       style: style,
                                       palette: theme)
        return drawn(rasterizeHosted(view, width: width, height: height))
    }

    /// How many pixels differ between the two rasters on scanline `y` (points).
    private func differing(_ a: Raster,
                           _ b: Raster,
                           atPointRow y: CGFloat) -> Int {
        let scale = max(1, a.w / Int(width))
        let row = Int(y) * scale
        var n = 0
        for x in 0..<a.w {
            let i = (row * a.w + x) * 4
            if a.px[i] != b.px[i] || a.px[i+1] != b.px[i+1]
                || a.px[i+2] != b.px[i+2] || a.px[i+3] != b.px[i+3] { n += 1 }
        }
        return n
    }

    func testCursorRingIsVisibleOnASectionHeader() {
        let m = ListMetrics.forDensity(.comfortable)
        let plain = render(highlight: nil)
        let onHeader = render(highlight: 0)
        XCTAssertTrue(differing(plain, onHeader, atPointRow: m.header1 / 2) > 0,
                      "parking the cursor on a section header must draw the ring — "
                      + "an invisible cursor mid-walk is the shipped regression")
    }

    func testCursorRingStillDrawsOnAPlainRow() {
        let m = ListMetrics.forDensity(.comfortable)
        let plain = render(highlight: nil)
        let onRow = render(highlight: 1)
        XCTAssertTrue(differing(plain, onRow, atPointRow: m.header1 + m.singleRow / 2) > 0,
                      "widening the ring to headers must not lose it on rows")
    }
}
