// A lift is only as good as the rows it was resolved against (t-dgm2). A host
// can change `items` while a row is held — facet's tree does on every window
// that opens or closes — and SwiftUI does not end the drag for that. Measured
// here on macOS 26:
//
//   * a row's `DragGesture` keeps firing after the row has left the list, and
//     its closures still see the list as it was, so clearing the lift once is
//     not enough: the next move starts it again
//     (macOS 27.0 ends the gesture instead, also when SwiftUI only rebuilds
//     the row: no more moves, and no release);
//   * a mouse-up that never arrives leaves the lift behind, and the next drag
//     that SwiftUI reports belongs to another row.
//
// Either way the release used to commit a source, or a target, that the user
// was not looking at.
//
// Since projects t-jjss the list has one gesture, on the stack of its rows, and
// no row has its own. It outlives every row, on macOS 27 too, so the lift has to
// follow the rows by itself in each of these cases.
//
// These cases drive the REAL gesture: mouse and key events are sent to an
// offscreen window, and the drops the host receives are the assertion.
//
// (CI-only: XCTest needs a full Xcode.)
import XCTest
import SwiftUI
import AppKit
import TestSupport
import ListCore
@testable import PaletteKit
@testable import ThemeKitUI

@MainActor
final class ThemedListDragLivenessTests: XCTestCase {

    private typealias Target = ListCore.DropTarget<String>

    private struct Drop: Equatable {
        var source: String
        var members: [String]
        var target: Target
    }

    @MainActor private final class Model: ObservableObject {
        @Published var items: [ListItem<String>]
        @Published var highlight: String?
        var drops: [Drop] = []
        var rects: [String: CGRect] = [:]
        init(_ items: [ListItem<String>]) { self.items = items }
    }

    private struct Host: View {
        @ObservedObject var model: Model
        var body: some View {
            var style = ThemedListStyle()
            style.draggable = true
            style.dragMode = .dropOnto
            style.showsScrollIndicators = false       // they fade on a clock, and `picture` compares pixels
            return ThemedListView<String>(
                items: model.items, highlight: $model.highlight, style: style, palette: pal,
                onDrop: { model.drops.append(Drop(source: $0.sourceID, members: $0.memberIDs, target: $1)) },
                onRowRects: { model.rects = $0 })
        }
    }

    /// The list in an offscreen window, and the pointer over it.
    @MainActor private final class Bench {
        /// Key only for the keyboard case: a window that could be key and is not
        /// spends the first click on becoming it.
        private final class Window: NSWindow {
            var takesKey = false
            override var canBecomeKey: Bool { takesKey }
        }
        let model: Model
        private let window: Window
        private let height: CGFloat = 400
        private var clicks = 0

        init(_ items: [ListItem<String>]) {
            model = Model(items)
            window = Window(contentRect: NSRect(x: -5000, y: -5000, width: 300, height: height),
                            styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: Host(model: model))
            window.orderBack(nil)
            settle()
        }
        func close() { window.orderOut(nil) }

        func settle() {
            window.contentView?.layoutSubtreeIfNeeded()
            runMainLoop(for: 0.15)
        }

        private func mouse(_ type: NSEvent.EventType, _ p: CGPoint) {
            if type == .leftMouseDown { clicks += 1 }
            window.sendEvent(NSEvent.mouseEvent(
                with: type, location: NSPoint(x: p.x, y: height - p.y), modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, eventNumber: clicks, clickCount: 1, pressure: 1)!)
            runMainLoop(for: 0.02)
        }
        private func middle(of id: String) throws -> CGPoint {
            let r = try XCTUnwrap(model.rects[id], "row \(id) is not laid out")
            return CGPoint(x: 100, y: r.midY)
        }
        func press(_ id: String) throws { mouse(.leftMouseDown, try middle(of: id)) }
        /// Two events, so the drag is past its minimum distance and has settled.
        func drag(to id: String) throws {
            let p = try middle(of: id)
            mouse(.leftMouseDragged, CGPoint(x: p.x + 6, y: p.y))
            mouse(.leftMouseDragged, p)
        }
        func release(over id: String) throws { mouse(.leftMouseUp, try middle(of: id)) }
        func drag(_ from: String, onto to: String) throws {
            try press(from); try drag(to: to); try release(over: to)
        }

        /// What the list draws right now.
        func picture() throws -> Data {
            settle()
            let view = try XCTUnwrap(window.contentView)
            let rep = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: rep)
            return try XCTUnwrap(rep.representation(using: .png, properties: [:]))
        }

        func focus() {
            window.takesKey = true
            window.makeKeyAndOrderFront(nil)
            window.selectNextKeyView(nil)
            settle()
        }
        /// Back to a window that takes a click without becoming key first.
        func unfocus() { window.takesKey = false }
        func key(_ code: UInt16, _ chars: String) {
            window.sendEvent(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, characters: chars, charactersIgnoringModifiers: chars,
                isARepeat: false, keyCode: code)!)
            runMainLoop(for: 0.05)
        }
    }

    private func section(_ name: String, _ rows: Int) -> [ListItem<String>] {
        [ListItem(id: "h\(name)", primary: name, kind: .sectionHeader())]
            + (0..<rows).map { ListItem(id: "\(name)\($0)", primary: "\(name)\($0)") }
    }
    private func bench() -> Bench {
        let b = Bench(section("A", 3) + section("B", 3))
        addTeardownBlock { @MainActor in b.close() }
        return b
    }
    private func onto(_ id: String) -> Target { Target(placement: .onto(id: id)) }
    private func drop(_ source: String, onto id: String) -> Drop {
        Drop(source: source, members: [source], target: onto(id))
    }

    // MARK: the bench itself

    func testADragCommitsTheRowItLifted() throws {
        let b = bench()
        try b.drag("A1", onto: "B1")
        XCTAssertEqual(b.model.drops, [drop("A1", onto: "B1")],
                       "the synthesized drag must reach the real gesture, or every case below is vacuous")
    }

    // MARK: the source

    func testALiftEndsWhenItsSourceLeavesTheList() throws {
        let b = bench()
        try b.press("A1"); try b.drag(to: "A2")
        b.model.items.removeAll { $0.id == "A1" }
        b.settle()
        try b.drag(to: "B1"); try b.release(over: "B1")
        XCTAssertEqual(b.model.drops, [], "A1 is gone; its gesture still fires and must not lift it again")

        try b.drag("B2", onto: "A0")
        XCTAssertEqual(b.model.drops, [drop("B2", onto: "A0")], "the next drag starts clean")
    }

    func testADragDoesNotContinueALiftWhoseMouseUpWasLost() throws {
        let b = bench()
        try b.press("A1"); try b.drag(to: "A2")          // …and no mouse-up
        // SwiftUI spends one whole click on noticing; the drag after it is reported.
        try b.drag("B1", onto: "A0")
        b.model.drops = []
        try b.drag("B1", onto: "A0")
        XCTAssertEqual(b.model.drops, [drop("B1", onto: "A0")],
                       "the drag on B1 took over A1's lift and committed A1")
    }

    // MARK: the target

    func testASectionAddedAboveKeepsTheDrag() throws {
        let b = bench()
        try b.press("A1"); try b.drag(to: "A2")
        b.model.items = section("Z", 2) + b.model.items
        b.settle()
        try b.drag(to: "Z1"); try b.release(over: "Z1")
        XCTAssertEqual(b.model.drops, [drop("A1", onto: "Z1")],
                       "the new section rebuilt the rows below it, or the drop resolved against the old rows")
    }

    /// Section A with B1 in it, and a row that was not there before.
    private var b1InSectionA: [ListItem<String>] {
        var items = section("A", 3)
        items.append(ListItem<String>(id: "B1", primary: "B1"))
        items.append(ListItem<String>(id: "N", primary: "N"))
        return items + section("B", 3).filter { $0.id != "B1" }
    }

    func testARowThatChangedSectionResolvesAgainstTheRowsOnScreen() throws {
        let b = bench()
        try b.press("B1"); try b.drag(to: "B2")
        b.model.items = b1InSectionA                      // SwiftUI rebuilds B1 in its new section
        b.settle()
        try b.drag(to: "N"); try b.release(over: "N")
        XCTAssertEqual(b.model.drops, [drop("B1", onto: "N")],
                       "N is under the pointer, but the lifted row still resolved against the old rows")
    }

    // MARK: a gesture that stops without an end

    /// Hold `row`, change the list, and let go. Whatever became of the gesture,
    /// the list must then draw what it draws when nothing was ever lifted. The
    /// pointer moves once more before the release: a lift is drawn where the
    /// pointer last was, and after a scroll that place is out of the picture.
    private func assertNothingStaysLifted(_ items: [ListItem<String>], hold row: String, over: String,
                                          then change: (Model) -> Void, releaseOver target: String,
                                          line: UInt = #line) throws {
        func open() -> Bench {
            let b = Bench(items)
            addTeardownBlock { @MainActor in b.close() }
            return b
        }
        let held = open(), untouched = open()
        try held.press(row); try held.drag(to: over)
        XCTAssertNotEqual(try held.picture(), try untouched.picture(), "a lift must show, or this proves nothing", line: line)
        change(held.model); change(untouched.model)
        held.settle(); untouched.settle()
        try held.drag(to: target); try held.release(over: target)
        XCTAssertEqual(try held.picture(), try untouched.picture(), "\(row) still looks lifted", line: line)
    }

    func testNothingStaysLiftedWhenTheRowChangedSection() throws {
        try assertNothingStaysLifted(section("A", 3) + section("B", 3), hold: "B1", over: "B2",
                                     then: { $0.items = self.b1InSectionA }, releaseOver: "A0")
    }

    func testNothingStaysLiftedWhenTheRowScrolledAway() throws {
        try assertNothingStaysLifted(section("A", 3) + section("B", 60), hold: "A1", over: "A2",
                                     then: { $0.highlight = "B50" }, releaseOver: "B50")
    }

    func testAReleaseDoesNotCommitATargetThatLeftTheList() throws {
        let b = bench()
        try b.press("A1"); try b.drag(to: "B2")
        b.model.items.removeAll { $0.id == "B2" }
        b.settle()
        try b.release(over: "B1")                         // no move since the change
        XCTAssertEqual(b.model.drops, [], "B2 is gone; nothing on screen promised a drop")
    }

    func testASectionIsNotDroppedInsideItself() throws {
        let b = bench()
        try b.press("hB"); try b.drag(to: "A1")           // aimed at the gap before A2
        b.model.items = section("B", 3) + section("A", 3).dropFirst()
        b.settle()                                        // A2 is a row of section B now
        try b.release(over: "A1")
        XCTAssertEqual(b.model.drops, [], "the gap is inside the section being dragged")
    }

    // MARK: the keyboard lift

    func testAKeyboardLiftFollowsTheRows() throws {
        let b = bench()
        b.focus()
        b.model.highlight = "B1"
        b.settle()
        b.key(49, " ")                                    // lift, aimed at the first candidate (hA)
        b.key(125, "\u{F701}")                            // ↓ A0
        b.key(125, "\u{F701}")                            // ↓ A1
        b.model.items.removeAll { $0.id == "A0" }         // the aim stays on A1
        b.settle()
        b.model.items.removeAll { $0.id == "A1" }         // the aim moves to the next row, A2
        b.settle()
        b.key(36, "\r")
        XCTAssertEqual(b.model.drops, [drop("B1", onto: "A2")])

        b.model.drops = []
        b.key(49, " ")
        b.model.items.removeAll { $0.id == "B1" }
        b.settle()
        b.key(36, "\r")
        XCTAssertEqual(b.model.drops, [], "the lifted row is gone")
    }

    func testAPointerDragReplacesAKeyboardLift() throws {
        let b = bench()
        b.focus()
        b.model.highlight = "B1"
        b.settle()
        b.key(49, " ")
        b.unfocus()
        try b.drag("A1", onto: "B2")
        XCTAssertEqual(b.model.drops, [drop("A1", onto: "B2")])
    }
}
