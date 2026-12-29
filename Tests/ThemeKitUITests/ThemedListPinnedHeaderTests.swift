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

    /// The frames of the backdrop materials in a list of `palette` that is scrolled so
    /// that its first header is pinned over rows: in the list's viewport, y down.
    private func backdrops(_ palette: ResolvedPalette, surface: NSColor? = nil) -> [CGRect] {
        let style = style(surface: surface)
        let window = OffscreenWindow(ThemedListView(items: items, style: style, palette: palette,
                                                    preview: ListPreview(scrollY: 60)),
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
        return found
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
