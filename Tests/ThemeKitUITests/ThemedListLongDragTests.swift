// A lift in a list that is longer than its viewport (projects t-jjss).
//
// The list scrolls under a held row, and `LazyVStack` lets go of a row that has
// left the viewport. While each row carried its own `DragGesture`, the drag ended
// with the row, without a release, so nothing was dropped. For a row of a section in
// an offscreen window, that was about 4 rows on with macOS 27.3 and about 20 rows on
// with 26.7.3. In wand's tome and facet's tree on 27.3, it was once the row was a
// panel or more away. One gesture on the list has no row to lose.
//
// Also here, because they showed in the same drags: where the card of a keyboard
// lift stands, and what the hover does while a row is held.
//
// These cases drive the REAL gesture: mouse and key events are sent to an offscreen
// window. No pointer is over that window, so the hover edges are the test's own.
//
// (CI-only: XCTest needs a full Xcode.)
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
final class ThemedListLongDragTests: XCTestCase {

    private let theme = resolve(Theme.dracula.spec)
    private let width: CGFloat = 300
    private let height: CGFloat = 200
    /// A row of the compact density.
    private let row: CGFloat = 26

    @MainActor private final class Model: ObservableObject {
        @Published var items: [ListItem<Int>]
        @Published var highlight: Int?
        @Published var draggable = true
        var followsHover = false
        var ghostIsTheRow = false
        var takesNoDrop = false
        var drops: [DropTarget<Int>] = []
        var hovers: [Int?] = []
        var rects: [Int: CGRect] = [:]
        let hover = ListHoverProbe<Int>()
        init(_ items: [ListItem<Int>]) { self.items = items }
    }

    private struct Host: View {
        @ObservedObject var model: Model
        let theme: ResolvedPalette
        var body: some View {
            var style = ThemedListStyle()
            style.density = .compact
            style.selectionInk = .solidAccent
            style.draggable = model.draggable
            style.dragMode = .reorderBetween
            style.showsScrollIndicators = false       // they fade on a clock, and `picture` compares pixels
            style.highlightFollowsHover = model.followsHover
            style.highlightsDragGhost = model.ghostIsTheRow
            style.tiltsDragGhost = false
            let takesNoDrop = model.takesNoDrop
            return ThemedListView<Int>(
                items: model.items, highlight: $model.highlight, style: style, palette: theme,
                onHover: { model.hovers.append($0) },
                onDrop: { model.drops.append($1) },
                onRowRects: { model.rects = $0 })
                .dropTargetValidator { _, _ in !takesNoDrop }
                .hoverProbe(model.hover)
        }
    }

    private func rows(_ count: Int, headerEvery section: Int? = nil) -> [ListItem<Int>] {
        (0 ..< count).map { i in
            if let section, i % section == 0 {
                return ListItem<Int>(id: i, primary: "Section \(i)", kind: .sectionHeader())
            }
            return ListItem<Int>(id: i, primary: "Row \(i)")
        }
    }

    private func bench(_ items: [ListItem<Int>], _ configure: (Model) -> Void = { _ in }) -> (OffscreenWindow, Model) {
        let model = Model(items)
        configure(model)
        let window = OffscreenWindow(Host(model: model, theme: theme), width: width, height: height)
        addTeardownBlock { @MainActor in window.close() }
        return (window, model)
    }

    /// The rows that are whole in the viewport.
    private func whole(_ model: Model) -> [Int] {
        model.rects.filter { $0.value.minY >= -0.5 && $0.value.maxY <= height + 0.5 }.keys.sorted()
    }

    /// Hold the pointer at the lower edge of the viewport, or above its upper edge, and
    /// move it a little, as a hand does: each new drop target scrolls itself into view.
    /// At the lower edge a row is cut off, and is a target. At the upper edge the first
    /// row is whole after the first scroll, so the pointer aims at the rows above it.
    /// Ends when `row` is whole in the viewport, and returns whether it got there.
    private func scroll(_ window: OffscreenWindow, _ model: Model, to row: Int, atTheTop: Bool = false) -> Bool {
        let edge: [CGFloat] = atTheTop ? [-34, -47] : [height - 4, height - 2]
        var stalled = 0, last = whole(model)
        while !whole(model).contains(row), stalled < 6 {
            for y in edge { window.drag(to: CGPoint(x: 200, y: y)); window.settle() }
            stalled = whole(model) == last ? stalled + 1 : 0
            last = whole(model)
        }
        return whole(model).contains(row)
    }

    // MARK: - A lift whose row scrolls away

    /// The lifted row is one of a section, which `LazyVStack` lets go of as soon as it is
    /// out of the viewport.
    func testARowOfASectionDropsAtTheEndOfALongList() throws {
        let (window, model) = bench(rows(60, headerEvery: 30))
        window.press(CGPoint(x: 200, y: row * 1.5))                    // row 1
        window.drag(to: CGPoint(x: 200, y: 120))
        XCTAssertTrue(scroll(window, model, to: 59), "the list stopped at row \(whole(model).last ?? -1)")
        XCTAssertNil(model.rects[1], "the lifted row is still laid out, so this proves nothing")
        let end = try XCTUnwrap(model.rects[59])
        window.drag(to: CGPoint(x: 200, y: end.maxY - 3))
        window.release(CGPoint(x: 200, y: end.maxY - 3))
        window.settle()
        XCTAssertEqual(model.drops, [DropTarget(placement: .between(beforeID: nil))])
    }

    /// The other way, in a list without sections: from its last row to before its first.
    func testTheLastRowDropsAtTheStartOfALongList() throws {
        let (window, model) = bench(rows(40)) { $0.highlight = 39 }    // opens at its end
        let last = try XCTUnwrap(model.rects[39], "the list did not open at its end")
        window.press(CGPoint(x: 200, y: last.midY))
        window.drag(to: CGPoint(x: 200, y: 80))
        XCTAssertTrue(scroll(window, model, to: 0, atTheTop: true), "the list stopped at row \(whole(model).first ?? -1)")
        XCTAssertNil(model.rects[39], "the lifted row is still laid out, so this proves nothing")
        window.drag(to: CGPoint(x: 200, y: 3))
        window.release(CGPoint(x: 200, y: 3))
        window.settle()
        XCTAssertEqual(model.drops, [DropTarget(placement: .between(beforeID: 0))])
    }

    /// A row that is not laid out has a place all the same. The pointer above the viewport
    /// aimed at none, which the list read as the gap after its last row: it went there,
    /// and that is where the release dropped.
    func testThePointerAboveTheViewportAimsAtTheRowThatIsThere() throws {
        let (window, model) = bench(rows(120)) { $0.highlight = 60 }
        let held = try XCTUnwrap(model.rects[58], "the list did not open at row 60")
        let first = try XCTUnwrap(whole(model).first)
        window.press(CGPoint(x: 200, y: held.midY))
        window.drag(to: CGPoint(x: 200, y: 60))
        window.drag(to: CGPoint(x: 200, y: -40))
        window.settle()
        XCTAssertTrue(whole(model).contains(first - 2), "the viewport is at rows \(whole(model))")
        window.release(CGPoint(x: 200, y: -40))
        window.settle()
        guard case .between(let before?) = model.drops.first?.placement else {
            return XCTFail("dropped at \(model.drops)")
        }
        XCTAssertTrue((first - 6 ..< first).contains(before), "dropped before row \(before), with row \(first) at the top")
    }

    /// A section header that is pinned to the top of the viewport is drawn over rows
    /// that are in other places: the pointer on it aims at the header.
    func testAPinnedHeaderIsATargetWhereItIsDrawn() throws {
        let (window, model) = bench(rows(60, headerEvery: 30)) { $0.highlight = 16 }
        let header = try XCTUnwrap(model.rects[0]), held = try XCTUnwrap(model.rects[13])
        XCTAssertEqual(header.minY, 0, "the header is not pinned")
        XCTAssertNil(model.rects[2], "the list did not scroll, so the header is in its own place")
        window.press(CGPoint(x: 200, y: held.midY))
        window.drag(to: CGPoint(x: 200, y: held.midY - 30))
        window.drag(to: CGPoint(x: 200, y: header.minY + 4))
        window.release(CGPoint(x: 200, y: header.minY + 4))
        window.settle()
        XCTAssertEqual(model.drops, [DropTarget(placement: .between(beforeID: 0))])
    }

    // MARK: - A lift that ends without a release

    /// The list stops being draggable while a row is held: SwiftUI ends the gesture and
    /// reports no end. Then the list draws what it draws when nothing was ever lifted.
    func testNothingStaysLiftedWhenTheDragEndsWithoutARelease() {
        let (held, model) = bench(rows(6)), (untouched, other) = bench(rows(6))
        held.press(CGPoint(x: 200, y: row * 1.5))
        held.drag(to: CGPoint(x: 200, y: row * 3.5))
        held.settle()
        XCTAssertNotEqual(held.picture.px, untouched.picture.px, "a lift must show, or this proves nothing")
        model.draggable = false; other.draggable = false
        held.settle(); untouched.settle()
        XCTAssertEqual(held.picture.px, untouched.picture.px, "row 1 still looks lifted")
        held.drag(to: CGPoint(x: 200, y: row * 4.5))
        held.release(CGPoint(x: 200, y: row * 4.5))
        held.settle()
        XCTAssertEqual(model.drops, [], "the lift was over")
        XCTAssertEqual(held.picture.px, untouched.picture.px)

        model.draggable = true
        held.settle()
        held.press(CGPoint(x: 200, y: row * 1.5))
        held.drag(to: CGPoint(x: 200, y: row * 3.25))
        held.release(CGPoint(x: 200, y: row * 3.25))
        XCTAssertEqual(model.drops, [DropTarget(placement: .between(beforeID: 3))], "the next drag starts clean")
    }

    // MARK: - The card of a keyboard lift

    /// The first and the last y, in points, at which the picture has the accent's own
    /// colour at x 150. Clear of the focus ring, which has it too.
    private func accent(in picture: Raster) -> ClosedRange<CGFloat>? {
        let scale = CGFloat(picture.w) / width, wanted = sRGB(theme.primary)
        let ys = stride(from: CGFloat(4), to: height - 4, by: 0.5).filter { y in
            let c = picture.at(Int(150 * scale), Int(y * scale))
            return abs(c.r - wanted.r) + abs(c.g - wanted.g) + abs(c.b - wanted.b) < 0.03
        }
        return ys.first.map { $0 ... ys.last! }
    }

    /// The card is the lifted row at full strength, and the row under it is faded. It
    /// stands where a frozen `preview` puts it: 22 pt below the row. No row takes the
    /// drop, so that the aim draws nothing and scrolls nowhere.
    func testTheCardOfAKeyboardLiftStandsAtTheLiftedRow() throws {
        let (window, model) = bench(rows(40)) { $0.ghostIsTheRow = true; $0.takesNoDrop = true }
        window.focus()
        for cursor in [30, 26] {                      // row 30 comes to the lower edge, and 26 is above it
            model.highlight = cursor
            window.settle()
        }
        let lifted = try XCTUnwrap(model.rects[26], "the list did not scroll to the cursor")
        XCTAssertTrue((50 ... height - 60).contains(lifted.minY), "no room for the card under row 26, at \(lifted.minY)")
        window.key(49, " ")
        window.settle()
        let card = try XCTUnwrap(accent(in: window.picture), "no card in the viewport")
        XCTAssertEqual(card.lowerBound, lifted.minY + 22, accuracy: 1)
        XCTAssertEqual(card.upperBound, lifted.maxY + 22, accuracy: 1)
    }

    // MARK: - Hover while a row is held

    /// In wand on macOS 27.3, the rows that the pointer of a drag passed, and those that
    /// a scroll brought under it, lit up as hovered. The edges here are the test's own
    /// (`hoverProbe`), so this holds what the list does with them, not that they come.
    func testTheHoverStaysWhereItWasWhileARowIsHeld() {
        let (window, model) = bench(rows(6)) { $0.followsHover = true }
        model.hover.hover?(1, true)
        window.settle()
        XCTAssertEqual(model.hovers, [1])
        XCTAssertEqual(model.highlight, 1)

        window.press(CGPoint(x: 200, y: row * 1.5))
        window.drag(to: CGPoint(x: 200, y: row * 2.5))
        model.hover.hover?(1, false)
        model.hover.hover?(2, true)
        window.drag(to: CGPoint(x: 200, y: row * 4.5))
        model.hover.hover?(2, false)
        model.hover.hover?(4, true)
        window.settle()
        XCTAssertEqual(model.hovers, [1], "a row that the lift passed was reported as hovered")
        XCTAssertEqual(model.highlight, 1, "the cursor of a menu left the lifted row")

        window.release(CGPoint(x: 200, y: row * 4.5))
        window.settle()
        XCTAssertEqual(model.hovers, [1, nil, 4], "the pointer is over row 4 now")
        XCTAssertEqual(model.highlight, 4)
        model.hover.hover?(4, false)
        XCTAssertEqual(model.hovers, [1, nil, 4, nil], "hover is live again")
    }

    func testALiftThatNoHoverEdgeCameDuringLeavesTheHoverAlone() {
        let (window, model) = bench(rows(6))
        model.hover.hover?(1, true)
        window.press(CGPoint(x: 200, y: row * 1.5))
        window.drag(to: CGPoint(x: 200, y: row * 3.5))
        window.release(CGPoint(x: 200, y: row * 3.5))
        window.settle()
        XCTAssertEqual(model.hovers, [1])
    }

    func testThePointerThatLeftTheListDuringALiftHoversNothingAfterIt() {
        let (window, model) = bench(rows(6))
        model.hover.hover?(1, true)
        window.press(CGPoint(x: 200, y: row * 1.5))
        window.drag(to: CGPoint(x: 200, y: row * 3.5))
        model.hover.hover?(1, false)
        window.release(CGPoint(x: 200, y: row * 3.5))
        window.settle()
        XCTAssertEqual(model.hovers, [1, nil])
    }
}
