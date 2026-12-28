// The standalone list's secondary-click seam (`onSecondaryClick`, t-gdf2).
//
// The target is the row that the right mouse-down lands on, not the row that
// SwiftUI's hover last reported: macOS 27 reports no hover while the cursor is
// hidden, and a right-click after a typed filter then opened nothing (t-v2by).
// So no case here hovers anything. Each one sends real mouse events to a list
// in an offscreen window, through `NSApplication`, and asserts on what the
// host's action received.
//
// (CI-only: XCTest needs a full Xcode.)
import XCTest
import SwiftUI
import AppKit
import TestSupport
@testable import PaletteKit
@testable import ThemeKitUI

@MainActor
final class ThemedListSecondaryClickTests: XCTestCase {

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
            let list = ThemedListView<String>(
                items: model.items, highlight: $model.highlight, style: style, palette: pal,
                onActivate: { model.activated.append($0) },
                onDrop: { context, target in
                    if case .onto(let id) = target.placement { model.drops.append("\(context.sourceID)→\(id)") }
                },
                onRowRects: { model.rects = $0 })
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

        /// Through `NSApplication`, as a real click arrives: its local monitors
        /// see the event, then the window does.
        private func mouse(_ type: NSEvent.EventType, _ p: CGPoint) throws {
            events += 1
            var event = try XCTUnwrap(NSEvent.mouseEvent(
                with: type, location: NSPoint(x: p.x, y: height - p.y), modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, eventNumber: events, clickCount: 1, pressure: 1))
            if type == .rightMouseDown || type == .rightMouseUp {
                // `mouseEvent(with:)` makes every event one of button 0, and SwiftUI
                // reads the button from the number: its tap would take this click.
                let cg = try XCTUnwrap(event.cgEvent)
                cg.setIntegerValueField(.mouseEventButtonNumber, value: 1)
                event = try XCTUnwrap(NSEvent(cgEvent: cg))
            }
            NSApplication.shared.sendEvent(event)
            runMainLoop(for: 0.02)
        }
        func middle(of id: String) throws -> CGPoint {
            let r = try XCTUnwrap(model.rects[id], "row \(id) is not laid out")
            return CGPoint(x: 100, y: r.midY)
        }
        func rightClick(_ p: CGPoint) throws {
            try mouse(.rightMouseDown, p)
            try mouse(.rightMouseUp, p)
        }
        func rightClick(_ id: String) throws { try rightClick(try middle(of: id)) }
        func click(_ id: String) throws {
            let p = try middle(of: id)
            try mouse(.leftMouseDown, p)
            try mouse(.leftMouseUp, p)
        }
        /// Two moves, so the drag is past its minimum distance and has settled.
        func drag(_ from: String, onto to: String) throws {
            let p = try middle(of: to)
            try mouse(.leftMouseDown, try middle(of: from))
            try mouse(.leftMouseDragged, CGPoint(x: p.x + 6, y: p.y))
            try mouse(.leftMouseDragged, p)
            try mouse(.leftMouseUp, p)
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

    /// A right-click reports the row under it and the click's screen point,
    /// with no hover before it.
    func testARightClickReportsTheRowUnderIt() throws {
        let bench = Bench(rows()); defer { bench.close() }
        let p = try bench.middle(of: "b")
        try bench.rightClick(p)
        XCTAssertEqual(bench.model.seen, [Report(id: "b", at: bench.screen(p))])
    }

    /// Section headers are targets too — the tree's header menus need them.
    func testAHeaderIsATarget() throws {
        let bench = Bench(rows()); defer { bench.close() }
        try bench.rightClick("H")
        XCTAssertEqual(bench.model.seen.map(\.id), ["H"])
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
        let bench = Bench(rows()); defer { bench.close() }
        bench.model.draggable = true
        bench.settle()
        try bench.drag("a", onto: "b")
        try bench.rightClick("a")
        try bench.drag("b", onto: "a")
        XCTAssertEqual(bench.model.drops, ["a→b", "b→a"])
        XCTAssertEqual(bench.model.seen.map(\.id), ["a"])
    }

    /// A right-click changes no list state on its own (the highlight stays
    /// where it was, nothing activates) — the host decides what it means. The
    /// left button keeps its own meaning on the same row.
    func testARightClickChangesNoState() throws {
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
}
