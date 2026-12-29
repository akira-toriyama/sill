// What a pinned section header has behind it, so that it hides the rows that scroll
// under it (projects t-jjss).
//
// On an opaque surface that is the surface, and a picture shows it. Over a blur it is the
// window's backdrop, whose material only the window server draws: there these cases hold
// that the backdrop is behind the header. That it hides the rows and has no seam with the
// window's ground was measured in pictures of the window server (projects t-jjss).
//
// (CI-only: XCTest needs a full Xcode.)
import XCTest
import TestSupport
import SwiftUI
import AppKit
import ListCore
import Palette
import PaletteKit
@testable import ThemeKitUI

@MainActor
final class ThemedListPinnedHeaderTests: XCTestCase {

    private let theme = resolve(Theme.dracula.spec)
    private let width: CGFloat = 300
    private let height: CGFloat = 200

    private var items: [ListItem<Int>] {
        (0 ..< 40).map { i in
            i % 20 == 0 ? ListItem(id: i, primary: "Section \(i)", kind: .sectionHeader())
                        : ListItem(id: i, primary: "Row \(i)")
        }
    }

    private func style(surface: NSColor?) -> ThemedListStyle {
        var style = ThemedListStyle()
        style.density = .compact
        style.surfaceColor = surface
        return style
    }

    /// The frames of the backdrop materials in a list of `palette`, from the top down, in the
    /// list's viewport. At `scrollY` 60 the first header is pinned over rows.
    private func backdrops(_ palette: ResolvedPalette, surface: NSColor? = nil, scrollY: CGFloat = 60) -> [CGRect] {
        let style = style(surface: surface)
        let window = OffscreenWindow(ThemedListView(items: items, style: style, palette: palette,
                                                    preview: ListPreview(scrollY: scrollY)),
                                     width: width, height: height)
        defer { window.close() }
        window.settle()
        var found: [CGRect] = []
        func walk(_ view: NSView) {
            if view is BackdropMaterialNSView {
                let frame = view.convert(view.bounds, to: window.view)
                found.append(CGRect(x: frame.minX, y: window.view.isFlipped ? frame.minY : height - frame.maxY,
                                    width: frame.width, height: frame.height))
            }
            view.subviews.forEach(walk)
        }
        walk(window.view)
        return found.sorted { $0.minY < $1.minY }
    }

    func testAHeaderOverABlurHasTheWindowsBackdropBehindIt() {
        let header = items[0].laidOutHeight(style(surface: nil).metrics)
        let pinned = CGRect(x: 0, y: 0, width: width, height: header)
        let glass = theme.with(background: .some(nil), vibrancyMaterial: .some(.menu))
        XCTAssertEqual(backdrops(glass), [pinned], "a see-through list over a blur")
        let tinted = theme.with(backgroundAlpha: .some(0.6), vibrancyMaterial: .some(.hudWindow))
        XCTAssertEqual(backdrops(tinted, surface: .clear), [pinned],
                       "a list with a clear surface of its own, over a tinted blur")
    }

    /// A material that reached past the viewport would change the blur of the whole window
    /// near that edge (`headerBackdrop`).
    func testTheBackdropOfAHeaderThatIsCutEndsWithTheViewport() {
        let glass = theme.with(background: .some(nil), vibrancyMaterial: .some(.menu))
        let metrics = style(surface: nil).metrics
        let header = items[0].laidOutHeight(metrics), cut: CGFloat = 8
        let second = items[..<20].reduce(0) { $0 + $1.laidOutHeight(metrics) }     // its place in the content
        func band(_ y: CGFloat, _ height: CGFloat) -> CGRect { CGRect(x: 0, y: y, width: width, height: height) }
        XCTAssertEqual(backdrops(glass, scrollY: second - header + cut),
                       [band(0, header - cut), band(header - cut, header)],
                       "the second header pushes the first one out at the top")
        XCTAssertEqual(backdrops(glass, scrollY: second - height + header - cut),
                       [band(0, header), band(height - header + cut, header - cut)],
                       "the second header comes in at the bottom")
    }

    /// An opaque surface is its own cover, and without a material there is no backdrop
    /// that would hide a row: the header stays as see-through as the list.
    func testNoOtherHeaderHasOne() {
        XCTAssertEqual(backdrops(theme), [], "an opaque list")
        XCTAssertEqual(backdrops(theme.with(vibrancyMaterial: .some(.menu))), [],
                       "an opaque list of a palette that has a material")
        XCTAssertEqual(backdrops(theme, surface: .clear), [], "a see-through list without a material")
        // The backdrop of a palette that fills its ground is that fill, with no material in it.
        XCTAssertEqual(backdrops(theme.with(vibrancyMaterial: .some(.hudWindow)), surface: .clear), [],
                       "a see-through list of a palette whose ground is opaque")
    }
}
