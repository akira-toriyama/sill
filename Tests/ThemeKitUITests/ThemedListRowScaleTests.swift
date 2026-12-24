// The list's row scale (`ThemedListStyle.rowScale`): one factor that sizes the
// row's type, height, icons and gaps together, and the same factor in the
// measuring that a host sizes its window by.
import XCTest
import TestSupport
import SwiftUI
import AppKit
import Palette
import PaletteKit
import ThemeKit
@testable import ThemeKitUI

@MainActor
final class ThemedListRowScaleTests: XCTestCase {

    private let theme = resolve(Theme.dracula.spec)

    private func style(_ scale: CGFloat, _ density: Density = .compact) -> ThemedListStyle {
        var s = ThemedListStyle()
        s.density = density
        s.rowScale = scale
        return s
    }

    /// wand's tome: 26 pt rows at a 13 pt title, for title sizes from 11 to 32 pt.
    func testRowHeightsFollowTheTitleSize() {
        for (pt, height) in [(11.0, 22.0), (13, 26), (17, 34), (24, 48), (32, 64)] {
            let m = style(pt / TypeRole.body.token.pt).metrics
            XCTAssertEqual(m.singleRow, height, "\(pt) pt")
            XCTAssertEqual(m.font(.body, in: theme).pointSize, pt, accuracy: 1e-9)
        }
    }

    func testScaleOneIsTheDensityTable() {
        for density in [Density.comfortable, .compact] {
            let table = Mirror(reflecting: ListMetrics.forDensity(density)).children.map { "\($0)" }
            XCTAssertEqual(Mirror(reflecting: style(1, density).metrics).children.map { "\($0)" }, table)
        }
        XCTAssertEqual(ThemedListStyle().rowScale, 1)
    }

    /// A size left out of `forDensity(_:scale:)` would stay behind at the density's.
    func testEverySizeButTheStrokesScales() {
        let one = Mirror(reflecting: style(1).metrics).children
        let two = Mirror(reflecting: style(2).metrics).children
        for (a, b) in zip(one, two) where a.label != "types" {
            guard let x = a.value as? CGFloat, let y = b.value as? CGFloat, let name = a.label else {
                XCTFail("not a size: \(a)"); continue
            }
            XCTAssertEqual(y, ["accentBar", "roundedHInset", "roundedRadius"].contains(name) ? x : 2 * x, name)
        }
    }

    func testSizesAreWholePoints() {
        for size in Mirror(reflecting: style(17.0 / 13).metrics).children
            where !["scale", "headerTracking", "types"].contains(size.label) {
            let v = size.value as? CGFloat ?? .nan
            XCTAssertEqual(v, v.rounded(), size.label ?? "")
        }
    }

    // MARK: - Drawn

    private let items: [ListItem<String>] = [
        ListItem(id: "a", image: phosphorImage("compass", pt: 32), primary: "Rename the section",
                 secondary: "a second line", badges: [Badge("new", role: .primary)], trailing: .shortcut("⌘R")),
        ListItem(id: "b", image: phosphorImage("note", pt: 32), primary: "Notes", trailing: .chevron),
    ]

    private func shot(_ s: ThemedListStyle, width: CGFloat, height: CGFloat) -> Raster {
        let r = rasterizeHosted(ThemedListView(items: items, style: s, palette: theme, preview: ListPreview()),
                                width: width, height: height)
        XCTAssertGreaterThan(r.w, 0, "the hosted view produced no bitmap")
        return r
    }

    /// The rows' own background, so what differs from it is ink.
    private func inkBox(_ r: Raster, scale: CGFloat) -> CGRect {
        var box = CGRect.null
        for y in 0 ..< r.h {
            for x in 0 ..< r.w {
                let i = (y * r.w + x) * 4
                if (0 ..< 3).contains(where: { abs(Int(r.px[i + $0]) - Int(r.px[$0])) > 40 }) {
                    box = box.union(CGRect(x: x, y: y, width: 1, height: 1))
                }
            }
        }
        return box.applying(CGAffineTransform(scaleX: 1 / scale, y: 1 / scale))
    }

    /// Twice the scale draws the same rows at twice the size: the ink's box doubles.
    func testTheDrawnRowsGrowAsOnePiece() {
        let h = ListItem.contentHeight(of: items, collapsed: [], metrics: style(1).metrics)
        let one = shot(style(1), width: 300, height: h)
        let two = shot(style(2), width: 600, height: 2 * h)
        let px = CGFloat(one.w) / 300
        let a = inkBox(one, scale: px), b = inkBox(two, scale: px)
        XCTAssertGreaterThan(a.width, 200)
        XCTAssertEqual(b.minX, 2 * a.minX, accuracy: 3)
        XCTAssertEqual(b.maxX, 2 * a.maxX, accuracy: 3)
        XCTAssertEqual(b.minY, 2 * a.minY, accuracy: 3)
        XCTAssertEqual(b.maxY, 2 * a.maxY, accuracy: 3)
    }

    // MARK: - Measured

    /// At its fitting width a scaled row still shows its title whole: the measurer
    /// uses the type and the gaps that the row draws with.
    func testFittingWidthFollowsTheScale() {
        let c = ListController<String>()
        c.items = items
        var widths: [CGFloat] = []
        for scale in [1, 17.0 / 13, 2] as [CGFloat] {
            c.style = style(scale)
            XCTAssertEqual(c.contentHeight(), ListItem.contentHeight(of: items, collapsed: [], metrics: c.style.metrics))
            let fitting = c.fittingWidth(palette: theme)
            widths.append(fitting)
            // The title ends in an ellipsis when it is cut. Its left part must be the
            // one that a wide row draws.
            let m = c.style.metrics
            let title = ceil(("Rename the section" as NSString).size(withAttributes: [.font: m.font(.body, in: theme)]).width)
            let exact = shot(c.style, width: fitting, height: m.twoLineRow)
            let roomy = shot(c.style, width: fitting + 100, height: m.twoLineRow)
            let px = CGFloat(exact.w) / fitting
            let upTo = Int((m.textXOrigin + title) * px)
            let same = (0 ..< exact.h).allSatisfy { y in
                exact.px[(y * exact.w * 4)...].prefix(upTo * 4).elementsEqual(roomy.px[(y * roomy.w * 4)...].prefix(upTo * 4))
            }
            XCTAssertTrue(same, "the title is cut at scale \(scale)")
        }
        XCTAssertEqual(widths[2], 2 * widths[0], accuracy: 8)
        XCTAssertGreaterThan(widths[1], widths[0])
    }
}
