// The standalone list's secondary-click seam (`onSecondaryClick`), from real
// mouse events.
//
// The list learns of a right-click in two ways (`ListSecondaryClick.swift`): a
// monitor that takes the row from the rows' hover, and a recognizer on the
// stack of rows. `ThemedListSecondaryClickTests` drives the first through its seams.
// These cases send right mouse-downs to a list in an offscreen window:
//
//   * Nothing hovers a row in most of them, as on macOS 27 after a typed
//     filter, where a right-click opened nothing (t-v2by). The recognizer is
//     then the only one that can name the row.
//   * The last cases give the list a hovered row, and assert that one press is
//     reported once.
//
// (CI-only: XCTest needs a full Xcode.)
import XCTest
import SwiftUI
import AppKit
import TestSupport
@testable import PaletteKit
@testable import ThemeKitUI

@MainActor
final class ThemedListSecondaryPressTests: XCTestCase {

    private struct Report: Equatable {
        var id: String
        var at: CGPoint
    }

    @MainActor private final class Model: ObservableObject {
        @Published var items: [ListItem<String>]
        @Published var highlight: String?
        /// The host attached `onSecondaryClick`.
        @Published var reports = true
        @Published var hosted = false
        @Published var draggable = false
        /// Goes into each report, from the render that built the action.
        @Published var tag = ""
        /// The list's own helper when nil. A case that needs a hovered row
        /// gives the list this one, and sets its `hovered`.
        var probe: ListSecondaryClick<String>?
        var seen: [Report] = []
        var activated: [String] = []
        /// Each drop the host received, as "source→target".
        var drops: [String] = []
        var rects: [String: CGRect] = [:]
        init(_ items: [ListItem<String>]) { self.items = items }
    }

    private struct Host: View {
        @ObservedObject var model: Model
        var body: some View {
            var style = ThemedListStyle()
            style.showsScrollIndicators = false
            style.hosted = model.hosted
            style.draggable = model.draggable
            style.dragMode = .dropOnto
            let tag = model.tag
            var list = ThemedListView<String>(
                items: model.items, highlight: $model.highlight, style: style, palette: pal,
                onActivate: { model.activated.append($0) },
                onDrop: { context, target in
                    if case .onto(let id) = target.placement { model.drops.append("\(context.sourceID)→\(id)") }
                },
                onRowRects: { model.rects = $0 })
            if let probe = model.probe { list = list.secondaryClickProbe(probe) }
            return model.reports
                ? list.onSecondaryClick { id, at in model.seen.append(Report(id: tag + id, at: at)) }
                : list
        }
    }

    /// The list in an offscreen window, and the mouse buttons over it.
    @MainActor private final class Bench {
        /// Never key: a window that could be key spends the first click on becoming it.
        private final class Window: NSWindow {
            override var canBecomeKey: Bool { false }
        }
        let model: Model
        private let window: Window
        private let height: CGFloat = 300
        private var events = 0

        init(_ items: [ListItem<String>], probe: ListSecondaryClick<String>? = nil) {
            model = Model(items)
            model.probe = probe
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

        private func event(_ type: NSEvent.EventType, _ p: CGPoint) throws -> NSEvent {
            events += 1
            return try XCTUnwrap(NSEvent.mouseEvent(
                with: type, location: NSPoint(x: p.x, y: height - p.y), modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, eventNumber: events, clickCount: 1, pressure: 1))
        }
        /// A left-button event, straight to the window.
        private func left(_ type: NSEvent.EventType, _ p: CGPoint) throws {
            window.sendEvent(try event(type, p))
            runMainLoop(for: 0.02)
        }
        /// A right-button event, through `NSApplication` as a real click
        /// arrives: its local monitors see the event, then the window does.
        private func right(_ type: NSEvent.EventType, _ p: CGPoint) throws {
            // `mouseEvent(with:)` makes every event one of button 0, and SwiftUI
            // reads the button from the number: its tap would take this click.
            let cg = try XCTUnwrap(try event(type, p).cgEvent)
            cg.setIntegerValueField(.mouseEventButtonNumber, value: 1)
            NSApplication.shared.sendEvent(try XCTUnwrap(NSEvent(cgEvent: cg)))
            runMainLoop(for: 0.02)
        }
        func middle(of id: String) throws -> CGPoint {
            let r = try XCTUnwrap(model.rects[id], "row \(id) is not laid out")
            return CGPoint(x: 100, y: r.midY)
        }
        func rightClick(_ p: CGPoint) throws {
            try right(.rightMouseDown, p)
            try right(.rightMouseUp, p)
        }
        func rightClick(_ id: String) throws { try rightClick(try middle(of: id)) }
        func click(_ id: String) throws {
            let p = try middle(of: id)
            try left(.leftMouseDown, p)
            try left(.leftMouseUp, p)
        }
        /// Two moves, so the drag is past its minimum distance and has settled.
        func drag(_ from: String, onto to: String) throws {
            let p = try middle(of: to)
            try left(.leftMouseDown, try middle(of: from))
            try left(.leftMouseDragged, CGPoint(x: p.x + 6, y: p.y))
            try left(.leftMouseDragged, p)
            try left(.leftMouseUp, p)
        }
        /// A point of the list (y down) in AppKit's global screen coordinates.
        func screen(_ p: CGPoint) -> CGPoint {
            window.convertPoint(toScreen: NSPoint(x: p.x, y: height - p.y))
        }
    }

    private func rows() -> [ListItem<String>] {
        [ListItem<String>(id: "H", primary: "H", kind: .sectionHeader(subtitle: "sub")),
         ListItem<String>(id: "a", primary: "a"),
         ListItem<String>(id: "b", primary: "b"),
         ListItem<String>(id: "off", primary: "off", isDisabled: true),
         ListItem<String>(id: "sep", primary: "", kind: .separator)]
    }

    /// Two sections of 29 rows: more than the window holds.
    private func longRows() -> [ListItem<String>] {
        (0 ..< 60).map {
            $0 % 30 == 0
                ? ListItem<String>(id: "H\($0)", primary: "H\($0)", kind: .sectionHeader(subtitle: nil))
                : ListItem<String>(id: "r\($0)", primary: "r\($0)")
        }
    }

    /// For a case that only the recognizer can pass. macOS 26 sends it no right
    /// mouse-down in a window that is not key, and no window of the test
    /// process is key: `makeKeyAndOrderFront` leaves `isKeyWindow` false there.
    private func needsTheRecognizer() throws {
        guard #available(macOS 27, *) else {
            throw XCTSkip("macOS 26 sends the recognizer no right mouse-down in a window that is not key")
        }
    }

    // MARK: no row is hovered

    /// A right-click reports the row under it and the click's screen point,
    /// with no hover before it.
    func testARightClickReportsTheRowUnderIt() throws {
        try needsTheRecognizer()
        let bench = Bench(rows()); defer { bench.close() }
        let p = try bench.middle(of: "b")
        try bench.rightClick(p)
        XCTAssertEqual(bench.model.seen, [Report(id: "b", at: bench.screen(p))])
    }

    /// Section headers are targets too — the tree's header menus need them.
    func testAHeaderIsATarget() throws {
        try needsTheRecognizer()
        let bench = Bench(rows()); defer { bench.close() }
        try bench.rightClick("H")
        XCTAssertEqual(bench.model.seen.map(\.id), ["H"])
    }

    /// The list has one recognizer, and it names the row at the place of the press:
    /// in a list that has scrolled, that is not the row at that height of the content.
    func testARightClickInAScrolledListReportsTheRowUnderIt() throws {
        try needsTheRecognizer()
        let bench = Bench(longRows()); defer { bench.close() }
        bench.model.highlight = "r25"
        bench.settle()
        XCTAssertNil(bench.model.rects["r1"], "the list did not scroll, so this proves nothing")
        try bench.rightClick("r25")
        try bench.rightClick("r20")
        XCTAssertEqual(bench.model.seen.map(\.id), ["r25", "r20"])
    }

    /// A section header that is pinned to the top of the viewport is drawn over rows
    /// that are in other places. A right-click on it is on the header.
    func testARightClickOnAPinnedHeaderReportsTheHeader() throws {
        try needsTheRecognizer()
        let bench = Bench(longRows()); defer { bench.close() }
        bench.model.highlight = "r25"
        bench.settle()
        let header = try XCTUnwrap(bench.model.rects["H0"])
        XCTAssertEqual(header.minY, 0, "the header is not pinned")
        XCTAssertNil(bench.model.rects["r1"], "the list did not scroll, so the header is in its own place")
        try bench.rightClick(CGPoint(x: 100, y: header.midY))
        XCTAssertEqual(bench.model.seen.map(\.id), ["H0"])
    }

    /// A disabled row, a separator and the blank space under the last row are
    /// nobody's: a right-click there reports nothing.
    func testDisabledSeparatorAndBlankSpaceReportNothing() throws {
        let bench = Bench(rows()); defer { bench.close() }
        try bench.rightClick("off")
        try bench.rightClick("sep")
        try bench.rightClick(CGPoint(x: 100, y: 280))
        XCTAssertEqual(bench.model.seen, [])
    }

    /// The target is the row that is under the click now. Here a filter takes
    /// `a` away and `b` moves up into its place, as a typed filter does.
    func testItReportsTheRowThatIsThereNow() throws {
        try needsTheRecognizer()
        let bench = Bench([ListItem<String>(id: "a", primary: "a"), ListItem<String>(id: "b", primary: "b")])
        defer { bench.close() }
        let p = try bench.middle(of: "a")
        try bench.rightClick(p)
        bench.model.items.removeFirst()
        bench.settle()
        try bench.rightClick(p)
        XCTAssertEqual(bench.model.seen.map(\.id), ["a", "b"])
    }

    /// The action that runs is the one the host attached last.
    func testItCallsTheActionOfTheLastRender() throws {
        try needsTheRecognizer()
        let bench = Bench(rows()); defer { bench.close() }
        try bench.rightClick("a")
        bench.model.tag = "second "
        bench.settle()
        try bench.rightClick("a")
        XCTAssertEqual(bench.model.seen.map(\.id), ["a", "second a"])
    }

    /// Without the seam a right-click reports nothing, and the left button
    /// still activates the row.
    func testWithoutTheSeamNothingIsReported() throws {
        let bench = Bench(rows()); defer { bench.close() }
        bench.model.reports = false
        bench.settle()
        try bench.rightClick("a")
        try bench.click("a")
        XCTAssertEqual(bench.model.seen, [])
        XCTAssertEqual(bench.model.activated, ["a"])
    }

    /// The seam can come and go: a list that gains it reports, one that loses
    /// it stops.
    func testTheSeamCanBeAttachedLater() throws {
        try needsTheRecognizer()
        let bench = Bench(rows()); defer { bench.close() }
        bench.model.reports = false
        bench.settle()
        bench.model.reports = true
        bench.settle()
        try bench.rightClick("a")
        bench.model.reports = false
        bench.settle()
        try bench.rightClick("b")
        XCTAssertEqual(bench.model.seen.map(\.id), ["a"])
    }

    /// A `hosted` list (combo / menu) reports nothing: its AppKit host owns
    /// the mouse.
    func testAHostedListReportsNothing() throws {
        let bench = Bench(rows()); defer { bench.close() }
        bench.model.hosted = true
        bench.settle()
        try bench.rightClick("a")
        XCTAssertEqual(bench.model.seen, [])
    }

    /// A draggable row keeps its drag beside the right-click report, in either
    /// order.
    func testADraggableRowStillDragsAndStillReports() throws {
        try needsTheRecognizer()
        let bench = Bench(rows()); defer { bench.close() }
        bench.model.draggable = true
        bench.settle()
        try bench.drag("a", onto: "b")
        try bench.rightClick("a")
        try bench.drag("b", onto: "a")
        XCTAssertEqual(bench.model.drops, ["a→b", "b→a"])
        XCTAssertEqual(bench.model.seen.map(\.id), ["a"])
    }

    /// The seam leaves a row's drag alone. This case sends no right-click, so
    /// it also runs where the recognizer gets none (macOS 26).
    func testADraggableRowWithTheSeamStillDrags() throws {
        let bench = Bench(rows()); defer { bench.close() }
        bench.model.draggable = true
        bench.settle()
        try bench.drag("a", onto: "b")
        XCTAssertEqual(bench.model.drops, ["a→b"])
    }

    /// The seam leaves a row's click alone, in a list that drags and in one that does
    /// not. No right-click here either, so it runs on macOS 26 too.
    func testARowWithTheSeamStillTakesItsClick() throws {
        for draggable in [false, true] {
            let bench = Bench(rows()); defer { bench.close() }
            bench.model.draggable = draggable
            bench.settle()
            try bench.click("a")
            XCTAssertEqual(bench.model.activated, ["a"], "draggable: \(draggable)")
        }
    }

    /// A right-click changes no list state on its own (the highlight stays
    /// where it was, nothing activates) — the host decides what it means. The
    /// left button keeps its own meaning on the same row.
    func testARightClickChangesNoState() throws {
        try needsTheRecognizer()
        let bench = Bench(rows()); defer { bench.close() }
        bench.model.highlight = "b"
        bench.settle()
        try bench.rightClick("a")
        XCTAssertEqual(bench.model.seen.map(\.id), ["a"])
        XCTAssertEqual(bench.model.highlight, "b")
        XCTAssertEqual(bench.model.activated, [])
        try bench.click("a")
        XCTAssertEqual(bench.model.activated, ["a"])
        XCTAssertEqual(bench.model.seen.map(\.id), ["a"])
    }

    // MARK: the parts, without a window

    /// The recognizer takes a right mouse-down and keeps what tells that press
    /// from the next.
    func testTheRecognizerKeepsThePressItTook() throws {
        let recognizer = SecondaryPressRecognizer()
        let event = try XCTUnwrap(NSEvent.mouseEvent(
            with: .rightMouseDown, location: NSPoint(x: 3, y: 4), modifierFlags: [], timestamp: 42,
            windowNumber: 0, context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
        recognizer.rightMouseDown(with: event)
        XCTAssertEqual(recognizer.press.timestamp, 42)
    }

    /// A row's press is reported, unless the monitor reported that press from
    /// the hover.
    func testARowsPressIsReportedUnlessTheMonitorReportedIt() throws {
        let seam = ListSecondaryClick<String>()
        var seen: [String] = []
        seam.bind { id, _ in seen.append(id) }
        defer { seam.bind(nil) }
        seam.press("a", SecondaryPress.Press(screenPoint: .zero, timestamp: 1))
        XCTAssertEqual(seen, ["a"])

        seam.hovered = "h"
        let event = try XCTUnwrap(NSEvent.mouseEvent(
            with: .rightMouseDown, location: .zero, modifierFlags: [], timestamp: 2,
            windowNumber: 0, context: nil, eventNumber: 2, clickCount: 1, pressure: 1))
        NSApplication.shared.sendEvent(event)               // the monitor reports "h"
        seam.press("a", SecondaryPress.Press(screenPoint: .zero, timestamp: 2))
        XCTAssertEqual(seen, ["a", "h"])
        seam.press("b", SecondaryPress.Press(screenPoint: .zero, timestamp: 3))
        XCTAssertEqual(seen, ["a", "h", "b"])
    }

    // MARK: a row is hovered

    /// The monitor reports a press on the hovered row, and the row's
    /// recognizer does not report that press again.
    func testAPressOnTheHoveredRowIsReportedOnce() throws {
        let probe = ListSecondaryClick<String>()
        let bench = Bench(rows(), probe: probe); defer { bench.close() }
        probe.hovered = "a"
        try bench.rightClick("a")
        XCTAssertEqual(bench.model.seen.map(\.id), ["a"])
    }

    /// The hover names the row when it has one: the recognizer adds no second
    /// report, for the row at the press.
    func testTheHoveredRowIsTheTargetWhenThereIsOne() throws {
        let probe = ListSecondaryClick<String>()
        let bench = Bench(rows(), probe: probe); defer { bench.close() }
        probe.hovered = "a"
        try bench.rightClick("b")
        XCTAssertEqual(bench.model.seen.map(\.id), ["a"])
    }

    /// A press that the hover reported does not silence the recognizer for the
    /// next one.
    func testTheRecognizerReportsThePressAfterOneTheHoverReported() throws {
        try needsTheRecognizer()
        let probe = ListSecondaryClick<String>()
        let bench = Bench(rows(), probe: probe); defer { bench.close() }
        probe.hovered = "a"
        try bench.rightClick("a")
        probe.hovered = nil
        try bench.rightClick("b")
        XCTAssertEqual(bench.model.seen.map(\.id), ["a", "b"])
    }
}
