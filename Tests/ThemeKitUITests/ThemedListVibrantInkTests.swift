// `ThemedListStyle.usesVibrantInks`: the greys of a list are added to what is behind it.
// A flat ground stands for the blur, which only the window server draws. Every row is drawn
// on its own by `ImageRenderer`, which blends as the screen does; a picture of an
// `NSHostingView` does not blend.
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
final class ThemedListVibrantInkTests: XCTestCase {

    private let system = resolve(Theme.system.spec)
    private let solid = "██████"
    private let mark: NSImage = {
        let image = NSImage(size: NSSize(width: 16, height: 16), flipped: false) { $0.fill(); return true }
        image.isTemplate = true
        return image
    }()

    /// The row on a ground of `white`.
    private func picture(of item: ListItem<String>, on white: Double, vibrant: Bool = true, dark: Bool = true,
                         lit: Bool = false, opaque: Bool = false, palette: ResolvedPalette? = nil) -> Raster {
        var style = ThemedListStyle()
        style.density = .compact
        style.selectionInk = .solidAccent
        style.usesVibrantInks = vibrant
        let row = ThemedListRow(item: item, metrics: style.metrics, style: style, palette: palette ?? system,
                                isSelected: false, isHighlighted: lit, surfaceOpaque: opaque)
        return renderOn(grey(white), row.frame(width: 200).environment(\.colorScheme, dark ? .dark : .light))
    }

    /// The same at a point, from the row's top left.
    private func pixel(_ x: CGFloat, _ y: CGFloat, of item: ListItem<String>, on white: Double,
                       vibrant: Bool = true, dark: Bool = true, lit: Bool = false, opaque: Bool = false,
                       palette: ResolvedPalette? = nil) -> RGBA {
        picture(of: item, on: white, vibrant: vibrant, dark: dark, lit: lit, opaque: opaque, palette: palette)
            .at(dpx(x), dpx(y))
    }

    private func grey(_ white: Double) -> NSColor { NSColor(srgbRed: white, green: white, blue: white, alpha: 1) }

    /// `name` in `color`'s appearance, over `white` or added to it.
    private func system(_ color: NSColor, _ name: NSAppearance.Name) -> (white: Double, alpha: Double) {
        var c = sRGB(.black)
        NSAppearance(named: name)!.performAsCurrentDrawingAppearance { c = sRGB(color) }
        return (c.r, c.a)
    }

    private func assertWhite(_ got: RGBA, _ want: Double, _ msg: String, tolerance: Double = 0.02,
                             file: StaticString = #filePath, line: UInt = #line) {
        for c in [got.r, got.g, got.b] { XCTAssertEqual(c, want, accuracy: tolerance, msg, file: file, line: line) }
    }

    private var twoLines: ListItem<String> {
        ListItem(id: "a", image: mark, primary: solid, secondary: solid, trailing: .custom(mark))
    }

    /// The second line keeps its distance from a ground of any brightness, as a label of
    /// macOS does.
    func testTheSecondLineIsAddedToTheGround() {
        let light = system(.secondaryLabelColor, .vibrantDark)
        XCTAssertEqual(light.alpha, 1)
        for ground in [0.1, 0.25, 0.42] {
            assertWhite(pixel(50, 29, of: twoLines, on: ground), ground + light.white, "over \(ground)")
        }
        let shade = system(.secondaryLabelColor, .vibrantLight)
        for ground in [0.7, 0.9] {
            assertWhite(pixel(50, 29, of: twoLines, on: ground, dark: false), ground - (1 - shade.white),
                        "light, over \(ground)")
        }
    }

    /// The title is laid over the ground, in the vibrant appearance's own `labelColor`.
    func testTheTitleIsLaidOver() {
        let label = system(.labelColor, .vibrantDark)
        assertWhite(pixel(50, 12, of: twoLines, on: 0.25), 0.25 * (1 - label.alpha) + label.alpha, "title")
    }

    func testEveryGreyIsAdded() {
        let ground = 0.25
        let second = system(.secondaryLabelColor, .vibrantDark).white
        let off = ListItem(id: "d", primary: solid, isDisabled: true)
        assertWhite(pixel(50, 13, of: off, on: ground), ground + second, "a disabled row")
        let own = HexColor(0x202020)
        assertWhite(pixel(50, 13, of: off.disabled(ink: own), on: ground), ground + 32.0 / 255, "in an ink of its own")
        let header = ListItem(id: "h", primary: solid, kind: .sectionHeader())
        assertWhite(pixel(30, 12, of: header, on: ground), ground + second, "a section title")
        let rule = system(system.border, .vibrantDark)
        let separator = picture(of: ListItem(id: "s", primary: "", kind: .separator), on: ground)
        assertWhite(separator.mostDistinct(from: grey(ground), x: 100...110, y: 0...8),
                    ground + rule.white * rule.alpha, "a separator")
        let inked = twoLines.inkingImages(leading: own, trailing: own)
        assertWhite(pixel(20, 20, of: inked, on: ground), ground + 32.0 / 255, "an icon with an ink")
        assertWhite(pixel(200 - 17, 20, of: inked, on: ground), ground + 32.0 / 255, "a mark with an ink")
    }

    /// On the accent fill only an ink of an image's own is added, and to the fill.
    func testTheAccentFill() {
        let fill = HexColor(0x204060)
        let row = twoLines.accented(fill, ink: HexColor(0xFFFFFF)).inkingImages(leading: HexColor(0x202020))
        let want = blend(.white.withAlphaComponent(0.65), on: NSColor(fill))
        assertHue(pixel(50, 29, of: row, on: 0.25, lit: true), is: want, "the second line")
        assertHue(pixel(20, 20, of: row, on: 0.25, lit: true), is: NSColor(HexColor(0x406080)), "the icon")
    }

    // MARK: - The whole list

    /// For each layer of `view` that is added to what is behind it: whether a layer above
    /// it has a mask. The window server draws what is under a mask as one picture first, and
    /// `ImageRenderer` and `CARenderer` do not show that.
    private func masksOverAddedLayers<V: View>(_ view: V) -> [Bool] {
        let window = NSWindow(contentRect: NSRect(x: -5000, y: -5000, width: 250, height: 120),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .darkAqua)
        let host = NSHostingView(rootView: view)
        window.contentView = host
        window.orderBack(nil)
        defer { window.orderOut(nil) }
        var found: [Bool] = []
        func look(_ layer: CALayer, masked: Bool) {
            // The backdrop has layers of its own that blend.
            if layer.delegate is NSVisualEffectView { return }
            let masked = masked || layer.mask != nil
            if layer.compositingFilter as? String == "plusL" { found.append(masked) }
            for sub in layer.sublayers ?? [] { look(sub, masked: masked) }
        }
        XCTAssertTrue(reaches {
            host.layoutSubtreeIfNeeded()
            found = []
            host.layer.map { look($0, masked: false) }
            return !found.isEmpty
        }, "a layer that is added")
        return found
    }

    private var list: some View {
        var style = ThemedListStyle()
        style.density = .compact
        style.usesVibrantInks = true
        style.draggable = true
        return ThemedListView(items: [twoLines, ListItem(id: "d", primary: solid, isDisabled: true)],
                              highlight: .constant(nil), style: style, palette: system)
    }

    func testNothingInTheListCutsItOffFromTheBlur() {
        let shape = RoundedRectangle(cornerRadius: 8)
        XCTAssertEqual(masksOverAddedLayers(list.themedBackdrop(system, in: shape)), [false, false])
        XCTAssertEqual(masksOverAddedLayers(list.clipped().padding(2).themedBackdrop(system, in: shape)), [false, false])
    }

    /// The corners of the clip are wider than the room beside the list.
    func testAMaskAroundTheListCutsItOff() {
        let shape = RoundedRectangle(cornerRadius: 8)
        XCTAssertEqual(masksOverAddedLayers(list.clipped().padding(2).clipShape(shape).themedBackdrop(system, in: shape)),
                       [true, true])
    }

    /// Without a blur to add to, the switch changes nothing: a surface of the list's own, and a
    /// theme without a material.
    func testOnlyOverABlur() {
        for opaque in [false, true] {
            let theme = opaque ? system : system.with(vibrancyMaterial: .some(nil))
            for (x, y) in [(50, 12), (50, 29), (20, 20)] as [(CGFloat, CGFloat)] {
                let on = pixel(x, y, of: twoLines, on: 0.42, opaque: opaque, palette: theme)
                let off = pixel(x, y, of: twoLines, on: 0.42, vibrant: false, opaque: opaque, palette: theme)
                XCTAssertTrue(on == off, "\(on) and \(off) at \(x), \(y), opaque \(opaque)")
            }
        }
        let on = pixel(50, 29, of: twoLines, on: 0.42), off = pixel(50, 29, of: twoLines, on: 0.42, vibrant: false)
        XCTAssertGreaterThan(on.r, off.r + 0.1)
    }
}
