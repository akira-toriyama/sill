// A list that has to match a look the kit does not have (wand's tome): sizes and type
// in the place of the density's, the inks on a row's fill and on a disabled row, and
// what a drag draws. Each one is off by default, and the default draws what the
// density, the palette and the kit's own drag affordances always drew.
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
final class ThemedListOwnLookTests: XCTestCase {

    private let theme = resolve(Theme.dracula.spec)
    private let width: CGFloat = 300

    private func style(_ configure: (inout ThemedListStyle) -> Void = { _ in }) -> ThemedListStyle {
        var s = ThemedListStyle()
        s.density = .compact
        s.selectionMode = .none
        s.selectionInk = .solidAccent
        s.roundedSelection = true
        configure(&s)
        return s
    }

    private func shot(_ items: [ListItem<String>], _ s: ThemedListStyle,
                      _ preview: ListPreview<String> = ListPreview(), height: CGFloat = 200) -> Raster {
        drawn(rasterizeHosted(ThemedListView(items: items, style: s, palette: theme, preview: preview),
                              width: width, height: height))
    }

    /// The colour at a point of the list.
    private func color(_ r: Raster, _ x: CGFloat, _ y: CGFloat) -> RGBA {
        let s = CGFloat(r.w) / width
        return r.at(Int(x * s), Int(y * s))
    }

    /// The box, in points, of what `r` draws in `area` on the list's background.
    private func ink(_ r: Raster, in area: CGRect) -> CGRect {
        let s = CGFloat(r.w) / width, ground = sRGB(theme.background!)
        var box = CGRect.null
        for y in Int(area.minY * s) ..< Int(area.maxY * s) {
            for x in Int(area.minX * s) ..< Int(area.maxX * s) {
                let c = r.at(x, y)
                if abs(c.r - ground.r) + abs(c.g - ground.g) + abs(c.b - ground.b) > 0.2 {
                    box = box.union(CGRect(x: CGFloat(x) / s, y: CGFloat(y) / s, width: 1 / s, height: 1 / s))
                }
            }
        }
        return box
    }

    /// Text that fills its line, so that a pixel in it has the ink's own colour.
    private let solid = "██████"

    private var everyKind: [ListItem<String>] {
        [ListItem(id: "h", primary: "Section", kind: .sectionHeader()),
         ListItem(id: "a", image: phosphorImage("compass", pt: 32), primary: "Title", secondary: "second line",
                  badges: [Badge("new", role: .primary)], trailing: .shortcut("⌘R")),
         ListItem(id: "m", primary: "Path", secondary: "~/mono", secondaryMono: true, trailing: .chevron),
         ListItem(id: "s", primary: "", kind: .separator),
         ListItem(id: "d", primary: "Off", secondary: "why", isDisabled: true),
         ListItem(id: "h2", primary: "Two", kind: .sectionHeader(subtitle: "lines", collapsed: false))]
    }

    // MARK: - The default

    /// Saying each default out loud draws the same bytes as saying nothing.
    func testTheDefaultsAreWhatTheKitDraws() {
        let sizes: [WritableKeyPath<ListMetrics, CGFloat>] = [
            \.singleRow, \.twoLineRow, \.header1, \.header2, \.headerInset, \.headerTracking,
            \.leadingInset, \.trailingInset, \.imageBox, \.iconGlyph, \.gapImageToText, \.lineGap,
            \.accentBar, \.roundedHInset, \.roundedRadius, \.badgeHeight, \.badgeHPad, \.badgeSymbolPt,
            \.badgeGap, \.badgeMaxText, \.checkColumn, \.checkPt, \.chevronPt, \.shortcutHeight,
            \.shortcutHPad, \.clusterGap, \.budgetMargin, \.separatorBand, \.indentStep, \.disclosurePt,
            \.disclosureGap,
        ]
        let plain = style { $0.draggable = true }
        let said = style { s in
            s.draggable = true
            s.sizes = Dictionary(uniqueKeysWithValues: sizes.map { ($0, plain.metrics[keyPath: $0]) })
            s.types = Dictionary(uniqueKeysWithValues: TypeRole.allCases.map { ($0, $0.token) })
            s.accentSecondaryStrength = 0.65
            s.highlightsDragGhost = false
            s.tiltsDragGhost = true
            s.insertionLineInset = nil
            s.insertionLineStaysInPointedRow = false
            s.dragGhostInset = 12
            s.dragGhostScale = 1
            s.dragGhostOpacity = 1
            s.holdsDragGhostWhereGrabbed = false
            s.liftedRowOpacity = nil
            s.usesVibrantInks = false
        }
        let inked = everyKind.map { $0.isDisabled ? $0.disabled(ink: nil) : $0.accented(nil, ink: nil) }
        for preview in [ListPreview(highlight: "a"), ListPreview(highlight: "m"),
                        ListPreview(dragSource: "a", dropTarget: DropTarget(placement: .between(beforeID: "d")))] {
            XCTAssertEqual(shot(inked, said, preview).px, shot(everyKind, plain, preview).px)
        }
    }

    // MARK: - Sizes and type

    /// `rowScale` leaves a size of the style's own alone, and scales the rest.
    func testASizeIsTheOneDrawnAtEveryRowScale() {
        for scale in [1, 2] as [CGFloat] {
            let s = style { $0.rowScale = scale; $0.sizes = [\.twoLineRow: 38, \.header1: 22] }
            XCTAssertEqual(s.metrics.twoLineRow, 38)
            XCTAssertEqual(s.metrics.header1, 22)
            XCTAssertEqual(s.metrics.singleRow, 26 * scale)
            let two = [ListItem(id: "h", primary: "Section", kind: .sectionHeader()),
                       ListItem(id: "a", primary: "Title", secondary: "second line")]
            XCTAssertEqual(ListItem.contentHeight(of: two, collapsed: [], metrics: s.metrics), 60)
            let r = shot(two, s, ListPreview(highlight: "a"))
            for (y, lit) in [(20, false), (23, true), (59, true), (61, false)] as [(CGFloat, Bool)] {
                assertHue(color(r, 280, y), is: lit ? theme.primary : theme.background!, "at y \(y), scale \(scale)")
            }
        }
    }

    /// With its height, inset, spacing and type given, a header is the same picture at
    /// every `rowScale`.
    func testAHeaderCanKeepItsLookAtEveryRowScale() {
        let header = [ListItem(id: "h", primary: "Section", kind: .sectionHeader())]
        func own(_ scale: CGFloat) -> ThemedListStyle {
            style {
                $0.rowScale = scale
                $0.sizes = [\.header1: 22, \.headerInset: 13, \.headerTracking: 0]
                $0.types = [.sectionHeader: TypeToken(10, .semibold)]
            }
        }
        let r = shot(header, own(1))
        XCTAssertEqual(shot(header, own(2)).px, r.px)
        let area = CGRect(x: 0, y: 0, width: 290, height: 21)
        let text = ink(r, in: area), kit = ink(shot(header, style()), in: area)
        XCTAssertEqual(text.minX, kit.minX + 3, accuracy: 0.6, "the inset")
        XCTAssertEqual(text.midY, 11, accuracy: 1, "in the middle of 22 pt")
        let want = NSAttributedString(string: "SECTION", attributes: [.font: theme.uiFont(10, .semibold)]).size()
        XCTAssertEqual(text.width, want.width, accuracy: 2, "10 pt, no letter spacing")
        XCTAssertGreaterThan(kit.width, text.width + 4)
    }

    /// 13 pt of text in 22 pt start at 4.5 pt, which a 1x screen cannot show: the title is
    /// where it is in 21 pt, not where it is in 23.
    func testAHeaderTitleBetweenTwoPixelsStandsOnTheUpperOne() {
        func top(_ height: CGFloat) -> CGFloat {
            let s = style { $0.sizes = [\.header1: height]; $0.types = [.sectionHeader: TypeToken(10, .semibold)] }
            let list = ThemedListView(items: [ListItem(id: "h", primary: "HHH", kind: .sectionHeader())], style: s,
                                      palette: theme.with(font: .system), preview: ListPreview())
            let host = NSHostingView(rootView: list.frame(width: width, height: 60).environment(\.displayScale, 1))
            host.frame = CGRect(x: 0, y: 0, width: width, height: 60)
            host.layoutSubtreeIfNeeded()
            let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(width), pixelsHigh: 60,
                                       bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                       colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
            host.cacheDisplay(in: host.bounds, to: rep)
            return ink(drawn(Raster(rep.cgImage)), in: CGRect(x: 0, y: 0, width: 200, height: height - 1)).minY
        }
        XCTAssertEqual(top(22), top(21))
        XCTAssertEqual(top(22), top(23) - 1)
    }

    func testATypeOfItsOwnIsNotScaled() {
        let m = style { $0.rowScale = 2; $0.types = [.secondaryBody: TypeToken(11, .regular)] }.metrics
        XCTAssertEqual(m.font(.secondaryBody, in: theme), theme.uiFont(11, .regular))
        XCTAssertEqual(m.monoSecondaryFont, .monospacedSystemFont(ofSize: 11, weight: .regular))
        XCTAssertEqual(m.font(.body, in: theme), theme.uiFont(26, .regular), "another role still scales")
        XCTAssertEqual(m.font(.secondaryBody, weight: .semibold, in: theme), theme.uiFont(11, .semibold))
    }

    /// A popup sizes itself with the header inset and the type that the rows draw with.
    func testFittingWidthReadsTheSizesAndTheTypes() {
        let c = ListController<String>()
        func fitting(_ item: ListItem<String>, _ s: ThemedListStyle) -> CGFloat {
            c.items = [item]; c.style = s
            return c.fittingWidth(palette: theme)
        }
        let header = ListItem(id: "h", primary: "Section", kind: .sectionHeader())
        XCTAssertEqual(fitting(header, style { $0.sizes = [\.headerInset: 40] }), fitting(header, style()) + 30)
        let row = ListItem(id: "a", primary: "a", secondary: "a much longer second line")
        XCTAssertGreaterThan(fitting(row, style { $0.types = [.secondaryBody: TypeToken(22, .regular)] }),
                             fitting(row, style()) + 50)
    }

    func testTheTwoLinesHangFromTheTopWhenTheStyleSaysWhere() {
        let row = [ListItem(id: "a", primary: solid, secondary: solid)]
        let area = CGRect(x: 40, y: 0, width: 200, height: 60)
        func top(_ sizes: [WritableKeyPath<ListMetrics, CGFloat>: CGFloat]) -> CGFloat {
            ink(shot(row, style { $0.sizes = [\.twoLineRow: 60].merging(sizes) { $1 } }), in: area).minY
        }
        XCTAssertEqual(top([\.twoLineTop: 10]), top([\.twoLineTop: 4]) + 6, accuracy: 0.6)
        XCTAssertGreaterThan(top([:]), top([\.twoLineTop: 4]) + 6, "the kit's rows keep the lines in the middle")
        // A row of one line has nothing to hang.
        let one = [ListItem(id: "a", primary: "Title")]
        XCTAssertEqual(shot(one, style { $0.sizes = [\.twoLineTop: 4] }).px, shot(one, style()).px)
    }

    func testTheCornersOfTheFill() {
        let row = [ListItem(id: "a", primary: "Title")]
        let corner = { (s: ThemedListStyle) in self.color(self.shot(row, s, ListPreview(highlight: "a")), 3.5, 0.5) }
        assertHue(corner(style { $0.sizes = [\.roundedRadius: 0] }), is: theme.primary, "square")
        assertHue(corner(style()), is: theme.background!, "the kit's 6 pt")
    }

    // MARK: - Inks

    /// The kit puts black on this accent; the row asks for white.
    func testTheInkOnTheFillIsTheRowsOwn() {
        let orange = HexColor(0xFF6000), white = HexColor(0xFFFFFF)
        XCTAssertEqual(theme.bestContrast(on: NSColor(orange)), .black)
        let plain = ListItem(id: "a", primary: solid, secondary: solid)
        let on = ListPreview<String>(highlight: "a")
        func lines(_ item: ListItem<String>, _ s: ThemedListStyle) -> (title: RGBA, second: RGBA) {
            let r = shot([item], s, on)
            return (color(r, 50, 12), color(r, 50, 28))
        }
        let ruled = lines(plain.accented(orange), style())
        assertHue(ruled.title, is: .black, "the kit's title")
        assertHue(ruled.second, is: blend(.black.withAlphaComponent(0.65), on: NSColor(orange)), "the kit's second line",
                  tolerance: 0.1)       // dark text is drawn a little lighter than its alpha
        let own = lines(plain.accented(orange, ink: white), style { $0.accentSecondaryStrength = 0.85 })
        assertHue(own.title, is: .white, "title")
        assertHue(own.second, is: blend(.white.withAlphaComponent(0.85), on: NSColor(orange)), "second line",
                  tolerance: 0.06)      // 0.88 for 0.85 on macOS 27
        // Without an accent of its own the row fills in the theme's.
        assertHue(lines(plain.accented(nil, ink: white), style()).title, is: .white, "on the theme's primary")
        XCTAssertEqual(theme.bestContrast(on: theme.primary), .black)
    }

    func testTheInkShowsOnlyOnTheFill() {
        let row = ListItem(id: "a", primary: "Title", secondary: "second line")
        XCTAssertEqual(shot([row.accented(nil, ink: HexColor(0xB05050))], style()).px, shot([row], style()).px)
    }

    func testADisabledRowTakesAnInkOfItsOwn() {
        let quiet = HexColor(0x808000)
        let row = ListItem(id: "a", primary: solid, secondary: solid).disabled(ink: quiet)
        XCTAssertTrue(row.isDisabled)
        let r = shot([row, ListItem(id: "b", primary: solid, isDisabled: true)], style())
        assertHue(color(r, 50, 12), is: NSColor(quiet), "title")
        assertHue(color(r, 50, 28), is: NSColor(quiet), "second line")
        assertHue(color(r, 50, 53), is: theme.disabledInk, "another disabled row keeps the theme's")
    }

    /// An icon and a mark at the end keep their inks on the accent fill; a coloured image
    /// has none to take.
    func testTheImagesTakeInksOfTheirOwn() throws {
        let square = NSImage(size: NSSize(width: 16, height: 16), flipped: false) { $0.fill(); return true }
        let template = square.copy() as! NSImage
        template.isTemplate = true
        let blue = HexColor(0x3060FF), green = HexColor(0x30C040)
        func inks(_ image: NSImage, on lit: Bool) -> (leading: RGBA, trailing: RGBA) {
            let row = ListItem(id: "a", image: image, primary: "", trailing: .custom(image))
                .inkingImages(leading: blue, trailing: green)
            let r = shot([row], style(), ListPreview(highlight: lit ? "a" : nil))
            return (color(r, 20, 13), color(r, width - 17, 13))
        }
        for lit in [false, true] {
            assertHue(inks(template, on: lit).leading, is: NSColor(blue), "leading, lit \(lit)")
            assertHue(inks(template, on: lit).trailing, is: NSColor(green), "trailing, lit \(lit)")
            assertHue(inks(square, on: lit).leading, is: .black, "a black image, lit \(lit)")
        }
        let header = ListItem(id: "h", image: template, primary: "", kind: .sectionHeader()).inkingImages(leading: blue)
        assertHue(color(shot([header], style()), 20, 12), is: NSColor(blue), "the glyph of a header")
    }

    func testADisabledHeaderTakesAnInkOfItsOwn() {
        let quiet = HexColor(0x808000)
        func title(_ item: ListItem<String>) -> RGBA { color(shot([item], style()), 40, 12) }
        let header = ListItem(id: "h", primary: solid, kind: .sectionHeader())
        assertHue(title(header.disabled(ink: quiet)), is: NSColor(quiet), "own")
        assertHue(title(header.disabled(ink: nil)), is: theme.muted, "the kit's")
        assertHue(title(header.accented(quiet)), is: theme.muted, "an accent is for an emphasized header")
    }

    // MARK: - Drag

    private let three = ["a", "b", "c", "d", "e"].map { ListItem(id: $0, primary: "Row \($0)") }

    /// The insertion line above the third row, at 1 pt below its top.
    func testTheInsertionLineRunsFromEdgeToEdge() {
        let aim = ListPreview<String>(dropTarget: DropTarget(placement: .between(beforeID: "c")))
        let y: CGFloat = 26 * 2 + 1
        let own = shot(three, style { $0.insertionLineInset = 7 }, aim), kit = shot(three, style(), aim)
        for x in [9, 20, 150, 291] as [CGFloat] {
            assertHue(color(own, x, y), is: theme.primary, "at x \(x)")
        }
        for x in [5, 295] as [CGFloat] {
            assertHue(color(own, x, y), is: theme.background!, "at x \(x)")
        }
        assertHue(color(kit, 20, y), is: theme.background!, "the kit's starts at the text")
        assertHue(color(kit, 295, y), is: theme.primary, "the kit's runs to the edge")
    }

    /// The colour of the insertion line with an ink for each row, above the row at `y`.
    private func lineInks(_ list: ThemedListView<String>) -> ThemedListView<String> {
        let inks = ["a": 0xB05050, "b": 0x50A060, "c": 0x5060B0, "e": 0xB0A050] as [String: UInt32]
        return list.insertionLineInk { inks[$0].map { HexColor($0) } }
    }

    func testTheInsertionLineTakesTheInkOfTheRowItIsAt() {
        func line(before id: String?, _ y: CGFloat) -> RGBA {
            let list = ThemedListView(items: three, style: style { $0.insertionLineInset = 7 }, palette: theme,
                                      preview: ListPreview(dropTarget: DropTarget(placement: .between(beforeID: id))))
            return color(drawn(rasterizeHosted(lineInks(list), width: width, height: 200)), 150, y)
        }
        assertHue(line(before: "c", 53), is: NSColor(HexColor(0x5060B0)), "the row below the line")
        assertHue(line(before: "d", 79), is: theme.primary, "a row without an ink")
        assertHue(line(before: nil, 129), is: NSColor(HexColor(0xB0A050)), "the last row, at the end")
    }

    /// A pointer in the lower half of a row aims at the gap below it: the line has the ink
    /// of the row that the pointer is on, not of the next one.
    func testTheInsertionLineTakesTheInkOfTheRowUnderThePointer() {
        let list = ThemedListView(items: three, style: style { $0.insertionLineInset = 7; $0.draggable = true },
                                  palette: theme)
        let window = OffscreenWindow(lineInks(list), width: width, height: 200)
        defer { window.close() }
        window.press(CGPoint(x: 150, y: 120))
        window.drag(to: CGPoint(x: 150, y: 100))
        for (y, line, ink, row) in [(49, 53, 0x50A060, "b, its lower half"), (55, 53, 0x5060B0, "c, its upper half")]
            as [(CGFloat, CGFloat, UInt32, String)] {
            // The lifted row goes to the right with the pointer, and the start of the line
            // comes out of its shadow.
            window.drag(to: CGPoint(x: 280, y: y))
            window.settle()
            assertHue(color(window.picture, 12, line), is: NSColor(HexColor(ink)), row)
        }
    }

    /// The card stands half a row plus 22 pt below the top of the row it lifted.
    func testTheGhostCanBeTheHighlightedRow() {
        let lift = ListPreview<String>(dragSource: "a")
        let y: CGFloat = 13 + 22
        assertHue(color(shot(three, style { $0.highlightsDragGhost = true }, lift), 250, y), is: theme.primary, "own")
        assertHue(color(shot(three, style(), lift), 250, y), is: theme.background!, "the kit's card")
    }

    /// The shadow is the card's: the text on it casts none on the fill.
    func testTheTextOfTheHighlightedGhostCastsNoShadow() {
        let row = [ListItem(id: "a", primary: solid)]
        let lifted = shot(row, style { $0.highlightsDragGhost = true }, ListPreview(dragSource: "a"))
        // 2 pt under the text, in the ghost of a row that starts at y 22.
        assertHue(color(lifted, 80, 22 + 23), is: theme.primary, "the fill under the text", tolerance: 0.01)
    }

    /// Under a wash, and for a header, the lifted rows cover what is below them.
    func testTheHighlightedGhostHasAGround() {
        let items = [ListItem(id: "h", primary: "Section", kind: .sectionHeader())]
            + (0 ..< 4).map { ListItem(id: "\($0)", primary: solid + solid + solid + solid) }
        let lifted = shot(items, style { $0.highlightsDragGhost = true; $0.surfaceColor = .clear },
                          ListPreview(dragSource: "h"))
        // The middle of the ghost, over the text of row 0 and clear of the header's own.
        assertHue(color(lifted, 150, 12 + 22), is: theme.background!, "ground")
    }

    private func fill(_ opacity: CGFloat) -> NSColor {
        blend(theme.primary.withAlphaComponent(opacity), on: theme.background!)
    }
    /// The box, in points, of the pixels of `r` in the accent at `opacity`.
    private func fillBox(_ r: Raster, _ opacity: CGFloat = 1) -> CGRect {
        let s = CGFloat(r.w) / width, wanted = sRGB(fill(opacity))
        var box = CGRect.null
        for y in 0 ..< r.h {
            for x in 0 ..< r.w {
                let c = r.at(x, y)
                if abs(c.r - wanted.r) + abs(c.g - wanted.g) + abs(c.b - wanted.b) < 0.03 {
                    box = box.union(CGRect(x: CGFloat(x) / s, y: CGFloat(y) / s, width: 1 / s, height: 1 / s))
                }
            }
        }
        return box
    }
    private func assertBox(_ got: CGRect, _ want: CGRect, _ message: String = "", line: UInt = #line) {
        for (g, w) in [(got.minX, want.minX), (got.minY, want.minY), (got.maxX, want.maxX), (got.maxY, want.maxY)] {
            XCTAssertEqual(g, w, accuracy: 1.1, "\(message) \(got), not \(want)", line: line)
        }
    }

    func testTheGhostHasAWidthAScaleAndAnOpacityOfItsOwn() {
        let one = [ListItem(id: "a", primary: "Title")]
        let lift = ListPreview<String>(dragSource: "a")
        // In a window: without one, a faded picture with a shadow is not drawn in the
        // colours that the screen has.
        func picture(_ configure: (inout ThemedListStyle) -> Void) -> Raster {
            let window = OffscreenWindow(ThemedListView(items: one, style: style(configure), palette: theme, preview: lift),
                                         width: width, height: 200)
            defer { window.close() }
            return drawn(window.picture)
        }
        func ghost(_ opacity: CGFloat = 1, _ configure: (inout ThemedListStyle) -> Void) -> CGRect {
            fillBox(picture { $0.highlightsDragGhost = true; configure(&$0) }, opacity)
        }
        // 3 pt of the row are outside its fill, on both sides.
        assertBox(ghost { _ in }, CGRect(x: 15, y: 22, width: 270, height: 26), "the kit's")
        assertBox(ghost { $0.dragGhostInset = 0 }, CGRect(x: 3, y: 22, width: 294, height: 26), "as wide as the row")
        assertBox(ghost { $0.dragGhostInset = 0; $0.dragGhostScale = 0.5 },
                  CGRect(x: 76.5, y: 28.5, width: 147, height: 13), "half")
        let faded = picture { $0.highlightsDragGhost = true; $0.dragGhostOpacity = 0.6 }
        assertBox(fillBox(faded, 0.6), CGRect(x: 15, y: 22, width: 270, height: 26), "see-through")
        assertHue(color(faded, 200, 35), is: fill(0.6), "the fill", tolerance: 0.02)
        // The kit's own card, whose accent is the border. On a 1x screen the border covers
        // its pixels in part, so it is compared with the border of the opaque card.
        let border = color(picture { _ in }, 150, 22)
        assertHue(color(picture { $0.dragGhostOpacity = 0.6 }, 150, 22),
                  is: blend(NSColor(srgbRed: border.r, green: border.g, blue: border.b, alpha: 0.6), on: theme.background!),
                  "the border", tolerance: 0.02)
        XCTAssertGreaterThan(border.b - sRGB(theme.background!).b, 0.3, "the border is in the picture")
    }

    /// The list with a row held at `grab`, which is where the drag begins, and moved to `p`.
    private func held(_ configure: (inout ThemedListStyle) -> Void, at grab: CGPoint, to p: CGPoint) -> Raster {
        let s = style {
            $0.draggable = true; $0.highlightsDragGhost = true; $0.showsScrollIndicators = false
            $0.takesKeyboardFocus = false              // the ring has the colour of the ghost
            configure(&$0)
        }
        let window = OffscreenWindow(ThemedListView(items: three, style: s, palette: theme)
            .dropTargetValidator { _, _ in false }, width: width, height: 200)
        defer { window.close() }
        window.press(CGPoint(x: grab.x - 20, y: grab.y))
        window.drag(to: CGPoint(x: grab.x - 6, y: grab.y))       // sends `grab` first
        window.drag(to: p)
        window.settle()
        return window.picture
    }

    /// Row b, taken 8 pt under its top.
    func testTheGhostStaysWhereItWasGrabbed() {
        let grab = CGPoint(x: 211, y: 34)
        func box(_ p: CGPoint, _ configure: @escaping (inout ThemedListStyle) -> Void = { _ in }) -> CGRect {
            fillBox(held({ $0.tiltsDragGhost = false; $0.holdsDragGhostWhereGrabbed = true; configure(&$0) }, at: grab, to: p))
        }
        assertBox(box(CGPoint(x: 206, y: 90)), CGRect(x: 10, y: 82, width: 270, height: 26))
        assertBox(box(CGPoint(x: 120, y: 90)) { $0.dragGhostInset = 0; $0.dragGhostScale = 0.5 },
                  CGRect(x: 16, y: 86, width: 147, height: 13), "as wide as the row, at half the size")
        assertBox(box(CGPoint(x: 100, y: 90)), CGRect(x: 0, y: 82, width: 174, height: 26), "past the edge of the list")
    }

    /// The point that was grabbed is the pivot: the middle of the card is below it here.
    func testTheGhostLeansAroundThePointThatWasGrabbed() {
        let r = held({ $0.holdsDragGhostWhereGrabbed = true }, at: CGPoint(x: 250, y: 34), to: CGPoint(x: 200, y: 90))
        XCTAssertGreaterThan(abs(ghostTop(r, 60) - ghostTop(r, 200)), 10, "it leans")
        XCTAssertEqual(ghostTop(r, 200), 90 - 8, accuracy: 1)
    }

    /// A header with its section: the grabbed row is the second one that the card shows.
    func testTheGhostOfAChunkStaysWhereItWasGrabbed() {
        let s = style {
            $0.draggable = true; $0.highlightsDragGhost = true; $0.showsScrollIndicators = false
            $0.takesKeyboardFocus = false; $0.tiltsDragGhost = false; $0.holdsDragGhostWhereGrabbed = true
        }
        let window = OffscreenWindow(ThemedListView(items: three, style: s, palette: theme)
            .dragChunk { _ in ["a", "b", "c"] }.dropTargetValidator { _, _ in false }, width: width, height: 200)
        defer { window.close() }
        window.press(CGPoint(x: 130, y: 34))
        window.drag(to: CGPoint(x: 144, y: 34))
        window.drag(to: CGPoint(x: 150, y: 134))
        window.settle()
        assertBox(fillBox(window.picture), CGRect(x: 15, y: 100, width: 270, height: 78))
    }

    /// The text and the fill of the lifted row let the same share of the list through; in
    /// the kit's, the fill also shows through the text.
    func testALiftedRowFadesAsOnePicture() {
        let row = [ListItem(id: "a", primary: solid)]
        let lift = ListPreview<String>(highlight: "a", dragSource: "a")
        let ink = theme.onPrimary(1), ground = theme.background!
        let own = shot(row, style { $0.liftedRowOpacity = 0.5 }, lift), kit = shot(row, style(), lift)
        assertHue(color(own, 280, 12), is: fill(0.5), "the fill")
        assertHue(color(own, 50, 12), is: blend(ink.withAlphaComponent(0.5), on: ground), "the text")
        assertHue(color(kit, 280, 12), is: fill(0.4), "the kit's fill", tolerance: 0.04)
        assertHue(color(kit, 50, 12), is: blend(ink.withAlphaComponent(0.4), on: fill(0.4)), "the kit's text", tolerance: 0.06)
        // A row at rest is not touched, and one that the host dims stays the kit's.
        let rest = [ListItem(id: "a", primary: solid), ListItem(id: "b", primary: solid).dimmed()]
        XCTAssertEqual(shot(rest, style { $0.liftedRowOpacity = 0.5 }).px, shot(rest, style()).px)
    }

    func testTheInsertionLineCanStayInThePointedRow() {
        func lineTop(before id: String?, pointer: String?, stays: Bool = true, chunk: [String]? = nil) -> CGFloat {
            let aim = ListPreview<String>(dropTarget: DropTarget(placement: .between(beforeID: id)), dragChunk: chunk)
            let r = shot(three, style { $0.insertionLineInset = 7; $0.insertionLineStaysInPointedRow = stays },
                         aim.hovering(pointer))
            return ghostTop(r, 20)
        }
        XCTAssertEqual(lineTop(before: "d", pointer: "c"), 76, "in the lower edge of c")
        XCTAssertEqual(lineTop(before: "d", pointer: "d"), 78, "in the upper edge of d")
        XCTAssertEqual(lineTop(before: "d", pointer: nil), 78, "no pointer")
        XCTAssertEqual(lineTop(before: "d", pointer: "a"), 78, "a pointer that is not at the gap")
        XCTAssertEqual(lineTop(before: "d", pointer: "c", stays: false), 78, "the kit's")
        XCTAssertEqual(lineTop(before: nil, pointer: "e"), 128, "the end of the list")
        // The bar of a section, 3 pt.
        XCTAssertEqual(lineTop(before: "d", pointer: "c", chunk: ["e"]), 75, "a lifted section")
    }

    /// A live drag with every part of a look of its own still ends in a drop.
    func testADragInThatLookDrops() {
        var drops: [DropTarget<String>] = []
        let s = style {
            $0.draggable = true; $0.dragMode = .reorderBetween; $0.showsScrollIndicators = false
            $0.highlightsDragGhost = true; $0.tiltsDragGhost = false; $0.insertionLineInset = 7
            $0.insertionLineStaysInPointedRow = true; $0.liftedRowOpacity = 0.5
            $0.dragGhostInset = 0; $0.dragGhostScale = 0.5; $0.dragGhostOpacity = 0.9; $0.holdsDragGhostWhereGrabbed = true
        }
        let window = OffscreenWindow(ThemedListView(items: three, highlight: .constant("a"), style: s, palette: theme,
                                                    onDrop: { drops.append($1) }), width: width, height: 200)
        defer { window.close() }
        window.press(CGPoint(x: 280, y: 13))
        window.drag(to: CGPoint(x: 280, y: 60))
        window.drag(to: CGPoint(x: 290, y: 75))
        window.settle()
        assertHue(color(window.picture, 12, 77), is: theme.primary, "the line, in the lower edge of c")
        assertHue(color(window.picture, 8, 13), is: fill(0.5), "the lifted row")
        window.release(CGPoint(x: 290, y: 75))
        window.settle()
        XCTAssertEqual(drops, [DropTarget(placement: .between(beforeID: "d"))])
        assertHue(color(window.picture, 8, 13), is: theme.primary, "the row is back")
    }

    /// The header stays pinned, so its row does not leave with the scroll.
    func testALiftedRowOfItsOwnOpacityKeepsItsDragWhileTheListScrolls() {
        var drops: [DropTarget<String>] = []
        let items = [ListItem(id: "h", primary: "Section", kind: .sectionHeader())]
            + (0 ..< 40).map { ListItem(id: "\($0)", primary: "Row") }
        let s = style { $0.draggable = true; $0.dragMode = .reorderBetween; $0.liftedRowOpacity = 0.5; $0.showsScrollIndicators = false }
        var tops: [String: CGFloat] = [:]
        let window = OffscreenWindow(ThemedListView(items: items, style: s, palette: theme, onDrop: { drops.append($1) },
                                                    onRowRects: { tops = $0.mapValues(\.minY) })
            .dragChunk { [$0] }, width: width, height: 200)
        defer { window.close() }
        let before = tops["3"]
        window.press(CGPoint(x: 200, y: 13))
        for y in [100, 150, 196, 197, 198, 120] as [CGFloat] { window.drag(to: CGPoint(x: 200, y: y)); window.settle() }
        XCTAssertNotEqual(tops["3"], before, "the list did not scroll, so this proves nothing")
        window.release(CGPoint(x: 200, y: 120))
        window.settle()
        XCTAssertEqual(drops.count, 1)
    }

    /// A row held in a live drag that moved to the left. No row takes the drop, so that no
    /// insertion line in the colour of the ghost is above it.
    private func held(tilts: Bool) -> Raster {
        var s = style { $0.draggable = true; $0.highlightsDragGhost = true }
        s.tiltsDragGhost = tilts
        s.showsScrollIndicators = false
        let window = OffscreenWindow(ThemedListView(items: three, style: s, palette: theme)
            .dropTargetValidator { _, _ in false }, width: width, height: 200)
        defer { window.close() }
        window.press(CGPoint(x: 220, y: 13))
        for x in [180, 140] as [CGFloat] { window.drag(to: CGPoint(x: x, y: 90)) }
        window.settle()
        return window.picture
    }

    /// The first point under the lifted row that has the ghost's fill, at `x`.
    private func ghostTop(_ r: Raster, _ x: CGFloat) -> CGFloat {
        let fill = sRGB(theme.primary)
        let y = stride(from: 40, to: 200, by: 0.5).first { y in
            let c = color(r, x, y)
            return abs(c.r - fill.r) + abs(c.g - fill.g) + abs(c.b - fill.b) < 0.1
        }
        return y ?? .nan
    }

    func testTheGhostCanStayUpright() {
        let upright = held(tilts: false), leaning = held(tilts: true)
        XCTAssertEqual(ghostTop(upright, 100), ghostTop(upright, 250), accuracy: 0.6)
        XCTAssertEqual(ghostTop(upright, 100), 90 - 13, accuracy: 0.6, "centred on the pointer")
        XCTAssertGreaterThan(abs(ghostTop(leaning, 100) - ghostTop(leaning, 250)), 4)
    }
}
