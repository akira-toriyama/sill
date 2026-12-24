// ThemeKitUI / LinePetsView — the pace (t-yv9m). A `lapSeconds` view re-derives
// its speed from its own size every frame, so at one clock value the leader sits
// at the same FRACTION of the lap whatever the view's size (a panel that grows
// with its rows keeps its lap time); a fixed `speed` view keeps the same DISTANCE
// instead. Rasterised windowless (`rasterizeHosted`) on a frozen clock.
//
// (CI-only: XCTest needs a full Xcode.)

import XCTest
import TestSupport
import SwiftUI
import AppKit
import Effects
@testable import ThemeKitUI

@MainActor
final class LinePetsViewTests: XCTestCase {

    private let height: CGFloat = 100
    private let inset: CGFloat = 18

    /// The x centre, in points, of what the view drew in the band around the
    /// track's top edge — where the leader is while it walks that edge. nil when
    /// nothing drew there.
    private func leaderX(_ view: LinePetsView, width: CGFloat) -> CGFloat? {
        let r = rasterizeHosted(view, width: width, height: height)
        guard !r.px.isEmpty else { XCTFail("the hosted view produced no bitmap"); return nil }
        let s = CGFloat(r.w) / width
        var sum: CGFloat = 0, n: CGFloat = 0
        for y in 0 ..< min(r.h, Int(2 * inset * s)) {
            for x in 0 ..< r.w where r.px[(y * r.w + x) * 4 + 3] > 0 {
                sum += CGFloat(x); n += 1
            }
        }
        return n > 0 ? sum / n / s : nil
    }

    // MARK: - The pace the view walks at

    func testWalkSpeedIsTheFixedSpeedOrTheLapSpeed() {
        let track = CGRect(x: 0, y: 0, width: 100, height: 40)            // perim 280
        XCTAssertEqual(LinePetsView(speed: 33).walkSpeed(on: track), 33)
        XCTAssertEqual(LinePetsView(lapSeconds: 4).walkSpeed(on: track), 70, accuracy: 1e-9)
        XCTAssertEqual(LinePetsView(lapSeconds: 4).walkSpeed(on: track),
                       linePetSpeed(around: track, lapSeconds: 4))
        XCTAssertNil(LinePetsView(speed: 33).lapSeconds)
    }

    // MARK: - Where the leader is drawn

    /// Lap 8 s, clock 1 s: the leader is 1/8 of the way round. Track 164×64
    /// (perim 456) puts it 57 pt along the top edge, track 364×64 (perim 856)
    /// 107 pt along: x = 18 + 57 = 75 and 18 + 107 = 125.
    func testLapSecondsKeepsTheLeaderAtTheSameFractionOfTheLap() throws {
        let view = LinePetsView(pets: [.chomp], inset: inset, scale: 1, lapSeconds: 8, frozen: .seconds(1))
        let narrow = try XCTUnwrap(leaderX(view, width: 200), "nothing drew on the top edge")
        let wide = try XCTUnwrap(leaderX(view, width: 400), "nothing drew on the top edge")
        XCTAssertEqual(narrow, 75, accuracy: 5)
        XCTAssertEqual(wide, 125, accuracy: 5)
        XCTAssertEqual(wide - narrow, 50, accuracy: 2,
                       "a wider track must move the leader by its share of the longer lap")
    }

    /// The control: at a fixed 57 pt/s and clock 1 s the leader is 57 pt along
    /// the top edge on both tracks, so it sits at x = 75 either way.
    func testFixedSpeedKeepsTheLeaderAtTheSameDistance() throws {
        let view = LinePetsView(pets: [.chomp], inset: inset, scale: 1, speed: 57, frozen: .seconds(1))
        let narrow = try XCTUnwrap(leaderX(view, width: 200), "nothing drew on the top edge")
        let wide = try XCTUnwrap(leaderX(view, width: 400), "nothing drew on the top edge")
        XCTAssertEqual(narrow, 75, accuracy: 5)
        XCTAssertEqual(wide - narrow, 0, accuracy: 2)
    }

    /// A lap time that cannot be walked draws nothing, like a non-positive speed.
    func testNonPositiveLapSecondsDrawsNothing() {
        let view = LinePetsView(pets: [.chomp], inset: inset, scale: 1, lapSeconds: 0, frozen: .seconds(1))
        XCTAssertNil(leaderX(view, width: 200))
    }

    // MARK: - The chase

    /// The pets walk the top edge at a lap position of 40 and 40 − gap: a wider gap
    /// puts the second pet further back, and nil is 24 × `scale`.
    func testChaseGapPlacesTheNextPet() {
        func shot(_ gap: CGFloat?) -> [UInt8] {
            var v = LinePetsView(pets: [.chomp, .ghost], inset: inset, scale: 1, speed: 40, frozen: .seconds(1))
            v.chaseGap = gap
            return rasterizeHosted(v, width: 200, height: height).px
        }
        XCTAssertFalse(shot(nil).isEmpty)
        XCTAssertEqual(shot(nil), shot(24))
        XCTAssertNotEqual(shot(24), shot(28))

        // One pet, drawn `gap` behind where the leader is.
        func lone(_ v: LinePetsView) -> CGFloat? { leaderX(v, width: 200) }
        var pair = LinePetsView(pets: [.ghost, .ghost], inset: inset, scale: 1, speed: 100, frozen: .seconds(1))
        pair.chaseGap = 60
        let leader = LinePetsView(pets: [.ghost], inset: inset, scale: 1, speed: 100, frozen: .seconds(1))
        // Their centre is the leader's, half the gap back.
        XCTAssertEqual(lone(pair) ?? 0, (lone(leader) ?? 0) - 30, accuracy: 2)
    }

    // MARK: - The clock

    private final class Counter {
        /// When the canvas drew, on its own clock.
        var times: [Double] = []
        var n: Int { times.count }
    }

    /// The pets' canvas, noting the frames it draws.
    private func counted(_ drawn: Counter, maxFramesPerSecond: Double) -> some View {
        StillableCanvas(frozen: nil, maxFramesPerSecond: maxFramesPerSecond, run: { _ in 1 }) { ctx, _, now in
            drawn.times.append(now)
            ctx.fill(Path(CGRect(x: now, y: 0, width: 10, height: 10)), with: .color(.red))
        }
        .frame(width: 100, height: 100)
        .environment(\._accessibilityReduceMotion, false)
    }

    private func draws(_ drawn: Counter, _ frames: Int = 3) -> Bool {
        let goal = drawn.n + frames
        return reaches { drawn.n >= goal }
    }

    /// Runs a live canvas in an unordered window for as long as `test` takes.
    private func live(maxFramesPerSecond: Double, _ test: (Counter) -> Void) {
        let drawn = Counter()
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 100, height: 100),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = NSHostingView(rootView: counted(drawn, maxFramesPerSecond: maxFramesPerSecond))
        defer { window.contentView = nil }
        test(drawn)
    }

    /// Told by the time between two frames, not by the frames in a second: a loaded
    /// host draws fewer of those, but never two closer than the cap allows.
    func testTheFrameCapHoldsTheClockBack() {
        func shortestGap(_ drawn: Counter) -> Double {
            zip(drawn.times.dropFirst(), drawn.times).map { $0 - $1 }.min() ?? .infinity
        }
        XCTAssertEqual(LinePetsView().maxFramesPerSecond, 30)
        live(maxFramesPerSecond: 10) { drawn in
            XCTAssertTrue(draws(drawn, 6), "the clock runs")
            XCTAssertGreaterThan(shortestGap(drawn), 0.09, "at most 10 a second")
        }
        for uncapped in [1000, Double.infinity] {
            live(maxFramesPerSecond: uncapped) { drawn in
                XCTAssertTrue(reaches { shortestGap(drawn) < 0.05 }, "\(uncapped): the cap is what held it back")
            }
        }
        let clock = FrameClock()
        defer { clock.stop() }
        live(maxFramesPerSecond: -1) { drawn in
            XCTAssertTrue(clock.pass(30))
            XCTAssertLessThanOrEqual(drawn.n, 1, "a still, and no hang")
        }
    }

    // MARK: - Out of sight

    /// A window whose occlusion the test decides.
    private final class Occludable: NSWindow {
        var seen = true {
            didSet { NotificationCenter.default.post(name: NSWindow.didChangeOcclusionStateNotification, object: self) }
        }
        override var occlusionState: NSWindow.OcclusionState { seen ? .visible : [] }
    }

    func testTheClockRestsWhileTheOverlayIsNotSeen() {
        let drawn = Counter()
        let window = Occludable(contentRect: NSRect(x: 0, y: 0, width: 100, height: 100),
                                styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = NSHostingView(rootView: OverlayContent(content: counted(drawn, maxFramesPerSecond: 60),
                                                                    sight: OverlaySight(of: window)))
        let clock = FrameClock()
        defer { window.contentView = nil; clock.stop() }
        XCTAssertTrue(draws(drawn), "seen until AppKit says otherwise")
        window.seen = false
        XCTAssertTrue(clock.seesTheEnd { drawn.n }, "nobody sees it")
        window.seen = true
        XCTAssertTrue(draws(drawn), "it walks on")
    }

    /// The shell tells its content. AppKit posts the notification from an app's event
    /// loop, which a test does not run, so the test posts it.
    func testAnOverlayShellRestsItsContentWhenOrderedOut() {
        let drawn = Counter()
        let shell = OverlayShell(rootView: counted(drawn, maxFramesPerSecond: 60))
        let clock = FrameClock()
        defer { clock.stop() }
        shell.show(at: CGRect(x: 100, y: 100, width: 100, height: 100))
        XCTAssertTrue(draws(drawn))
        shell.hide()
        NotificationCenter.default.post(name: NSWindow.didChangeOcclusionStateNotification, object: shell.panel)
        XCTAssertTrue(clock.seesTheEnd { drawn.n })
    }
}
