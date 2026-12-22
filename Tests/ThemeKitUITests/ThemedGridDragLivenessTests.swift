// A lift is only as good as the cells it was resolved against (t-4z8m) — the grid
// twin of ThemedListDragLivenessTests. A host can change `data` while a cell is
// held, and SwiftUI does not end the drag for that. Measured here on macOS 26:
//
//   * a cell's `DragGesture` keeps firing after the cell has left the grid, and
//     its closures still see the data as it was, so clearing the lift once is not
//     enough: the next move starts it again (macOS 27.0 ends the gesture instead);
//   * a mouse-up that never arrives leaves the lift behind, and the next drag
//     that SwiftUI reports belongs to another cell;
//   * a reorder slot is an index, so a change before it moves it to another gap.
//
// These cases drive the REAL gesture: mouse and key events are sent to an
// offscreen window, and the drops the host receives are the assertion.
//
// (CI-only: XCTest needs a full Xcode.)
import XCTest
import TestSupport
import SwiftUI
import GridCore
@testable import PaletteKit
@testable import ThemeKitUI

@MainActor
final class ThemedGridDragLivenessTests: XCTestCase {

    private struct Drop: Equatable {
        var source: String
        var placement: GridDropPlacement<String>
    }

    @MainActor private final class Model: ObservableObject {
        @Published var ids: [String]
        let mode: GridDragMode
        var drops: [Drop] = []
        var cells: [String: CGRect] = [:]
        var ghost: CGRect?
        init(_ ids: [String], _ mode: GridDragMode) { self.ids = ids; self.mode = mode }
    }

    private struct Host: View {
        @ObservedObject var model: Model
        var body: some View {
            ThemedGridView(model.ids, id: \.self, layout: .fixed(columns: 3), palette: pal) { id, state in
                Color.clear.frame(height: 60).background(GeometryReader { geo in
                    Color.clear.onChange(of: geo.frame(in: .global), initial: true) { _, frame in
                        if state.isGhost { model.ghost = frame } else { model.cells[id] = frame }
                    }
                })
            }
            .draggable(model.mode)
            .onGridDrop { model.drops.append(Drop(source: $0.sourceID, placement: $1.placement)) }
        }
    }

    /// A 3-column grid and the pointer over it.
    @MainActor private final class Bench {
        let model: Model
        let window: OffscreenWindow

        init(_ ids: [String], _ mode: GridDragMode) {
            model = Model(ids, mode)
            window = OffscreenWindow(Host(model: model), width: 320, height: 400)
        }
        func change(_ edit: (inout [String]) -> Void) { edit(&model.ids); window.settle() }

        private func point(_ id: String) throws -> CGPoint {
            let f = try XCTUnwrap(model.cells[id], "\(id) is not laid out")
            return CGPoint(x: f.midX - 10, y: f.midY)        // left of the middle: the slot BEFORE the cell
        }
        func press(_ id: String) throws { window.press(try point(id)) }
        func drag(to id: String) throws { window.drag(to: try point(id)) }
        func release(over id: String) throws { window.release(try point(id)) }
        func drag(_ from: String, to: String) throws {
            try press(from); try drag(to: to); try release(over: to)
        }
    }

    private func bench(_ mode: GridDragMode = .dropOnto) -> Bench {
        let b = Bench(["a", "b", "c", "d", "e", "f"], mode)
        addTeardownBlock { @MainActor in b.window.close() }
        return b
    }

    // MARK: the bench itself

    func testADragCommitsTheCellItLifted() throws {
        let onto = bench()
        try onto.drag("a", to: "e")
        XCTAssertEqual(onto.model.drops, [Drop(source: "a", placement: .onto(id: "e"))],
                       "the synthesized drag must reach the real gesture, or every case below is vacuous")
        let reorder = bench(.reorderAt)
        try reorder.drag("a", to: "e")
        XCTAssertEqual(reorder.model.drops, [Drop(source: "a", placement: .at(index: 4))])
    }

    // MARK: the source

    func testALiftEndsWhenItsSourceLeavesTheGrid() throws {
        let b = bench()
        try b.press("a"); try b.drag(to: "b")
        b.change { $0.removeAll { $0 == "a" } }
        try b.drag(to: "e"); try b.release(over: "e")
        XCTAssertEqual(b.model.drops, [], "a is gone; its gesture still fires and must not lift it again")

        try b.drag("c", to: "f")
        XCTAssertEqual(b.model.drops, [Drop(source: "c", placement: .onto(id: "f"))], "the next drag starts clean")
    }

    func testADragDoesNotContinueALiftWhoseMouseUpWasLost() throws {
        let b = bench()
        try b.press("a"); try b.drag(to: "b")                // …and no mouse-up
        // SwiftUI spends one whole click on noticing; the drag after it is reported.
        try b.drag("d", to: "f")
        b.model.drops = []
        try b.drag("d", to: "f")
        XCTAssertEqual(b.model.drops, [Drop(source: "d", placement: .onto(id: "f"))],
                       "the drag on d took over a's lift and committed a")
    }

    // MARK: the target

    func testAReleaseDoesNotCommitATargetThatLeftTheGrid() throws {
        let b = bench()
        try b.press("a"); try b.drag(to: "e")
        b.change { $0.removeAll { $0 == "e" } }
        try b.release(over: "d")                             // no move since the change
        XCTAssertEqual(b.model.drops, [], "e is gone; nothing on screen promised a drop")
    }

    func testAReorderSlotStaysBeforeTheCellItWasResolvedFor() throws {
        let b = bench(.reorderAt)
        try b.press("a"); try b.drag(to: "e")                // the slot before e
        b.change { $0.removeAll { $0 == "c" } }
        try b.release(over: "e")
        XCTAssertEqual(b.model.drops, [Drop(source: "a", placement: .at(index: 3))],
                       "e is at 3 now; index 4 is the slot after it")
    }

    func testAReorderSlotIsDroppedWithTheCellItWasResolvedFor() throws {
        let b = bench(.reorderAt)
        try b.press("a"); try b.drag(to: "e")
        b.change { $0.removeAll { $0 == "e" } }
        try b.release(over: "d")
        XCTAssertEqual(b.model.drops, [])
    }

    // MARK: the keyboard lift

    private func press(_ keys: (code: UInt16, chars: String)..., in b: Bench) {
        for k in keys { b.window.key(k.code, k.chars) }
    }
    private let space = (code: UInt16(49), chars: " ")
    private let enter = (code: UInt16(36), chars: "\r")
    private let right = (code: UInt16(124), chars: "\u{F703}")

    func testAKeyboardLiftFollowsTheCells() {
        let b = bench()
        b.window.focus()
        press(right, space, right, in: b)                    // the cursor goes to b; lift it, aim at e
        b.change { $0.removeAll { $0 == "a" } }
        XCTAssertEqual(b.model.ghost.map { [$0.midX, $0.midY] }, b.model.cells["e"].map { [$0.midX, $0.midY] },
                       "the ghost stays on e, which moved one place up")
        press(enter, in: b)
        XCTAssertEqual(b.model.drops, [Drop(source: "b", placement: .onto(id: "e"))], "the aim stays on e")

        b.model.drops = []
        press(space, in: b)                                  // aimed at the first candidate, c
        b.change { $0.removeAll { $0 == "c" } }
        press(enter, in: b)
        XCTAssertEqual(b.model.drops, [Drop(source: "b", placement: .onto(id: "d"))], "c is gone; d is next")

        b.model.drops = []
        press(space, in: b)
        b.change { $0.removeAll { $0 == "b" } }
        press(enter, in: b)
        XCTAssertEqual(b.model.drops, [], "the lifted cell is gone")
    }

    func testAPointerDragReplacesAKeyboardLift() throws {
        let b = bench()
        b.window.focus()
        press(right, space, in: b)
        b.window.unfocus()
        try b.drag("d", to: "f")
        XCTAssertEqual(b.model.drops, [Drop(source: "d", placement: .onto(id: "f"))])
    }
}
