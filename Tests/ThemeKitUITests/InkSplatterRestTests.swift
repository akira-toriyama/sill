// ThemeKitUI / InkSplatterView — a live splat is drawn when it changes and at no other
// time: not while it holds, and not once it is gone.
//
// The view asks `center` for the place of the splat once per draw, so a closure that
// counts those calls counts the draws. `AnimatedBorderRestTests` says why a `FrameClock`
// runs beside a view that must stay still.
//
// (CI-only: XCTest needs a full Xcode.)

import XCTest
import TestSupport
import SwiftUI
import AppKit
import Effects
@testable import ThemeKitUI

@MainActor
final class InkSplatterRestTests: XCTestCase {

    // MARK: - The dates of the clock

    /// At any moment, the picture of the clock's last date is the one that belongs there:
    /// the splat of that cadence, and no more of its fade behind than one frame.
    func testTheClockMissesNoChange() {
        let start = Date(timeIntervalSinceReferenceDate: 820_000_000.123)
        let frame = 1.0 / 100, step = 0.0007
        for (duration, loopPeriod) in [(1.4, nil), (1.4, 1.8), (0.3, 1.1), (1, 1), (1, 0.8), (1, 0.5),
                                       (0, nil), (0, 0.5), (1, 0)] as [(Double, Double?)] {
            let clock = SplatterClock(start: start, duration: duration, loopPeriod: loopPeriod)
            func picture(_ now: Double) -> (index: UInt64, alpha: Double) {
                let (index, landed) = clock.cadence(at: now)
                return (index, SplatterShape(units: [], startedAt: landed, duration: duration).alpha(now: now))
            }
            var dates = clock.entries(from: start, mode: .normal).makeIterator()
            var shown = 0.0, next = dates.next()?.timeIntervalSince(start)
            for now in stride(from: 0, to: 4, by: step) {
                while let date = next, date <= now { (shown, next) = (date, dates.next()?.timeIntervalSince(start)) }
                let due = [picture(now), picture(max(0, now - frame))], drawn = picture(shown)
                let alphas = due.map(\.alpha)
                XCTAssertTrue(due.contains { $0.index == drawn.index }, "duration \(duration), loop "
                              + "\(loopPeriod ?? 0): cadence \(drawn.index) at \(now)")
                XCTAssertTrue((alphas.min()! - 1e-6 ... alphas.max()! + 1e-6).contains(drawn.alpha)
                              || due[0].index != due[1].index, "duration \(duration), loop "
                              + "\(loopPeriod ?? 0): alpha \(drawn.alpha), not \(alphas) at \(now)")
            }
        }
    }

    /// A one-shot splat, from its landing on: its fade, and no other date.
    func testTheClockRestsBeforeAndAfterTheFade() {
        let clock = SplatterClock(start: .now, duration: 10, loopPeriod: nil)
        let dates = clock.entries(from: clock.start, mode: .normal).map { $0.timeIntervalSince(clock.start) }
        XCTAssertEqual(dates.first, 0)
        XCTAssertEqual(dates.last, Date.distantFuture.timeIntervalSince(clock.start))
        XCTAssertTrue(dates.dropFirst().dropLast().allSatisfy { (6.6 ... 10.01).contains($0) })
        XCTAssertGreaterThan(dates.count, 3 * 100, "the fade is smooth")

        let forever = SplatterClock(start: .now, duration: .infinity, loopPeriod: nil)
        XCTAssertEqual(Array(forever.entries(from: forever.start, mode: .normal)),
                       [forever.start, .distantFuture])
    }

    // MARK: - The view

    /// A splat in an unordered window, as in AnimatedBorderRestTests.
    private final class Live {
        private final class Counter { var draws = 0 }
        private let counter = Counter()
        private let window: NSWindow
        private let host: NSHostingView<AnyView>
        private let side: CGFloat = 60

        @MainActor init(_ splat: InkSplatterView) {
            window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: side, height: side),
                              styleMask: [.borderless], backing: .buffered, defer: false)
            host = NSHostingView(rootView: AnyView(EmptyView()))
            window.contentView = host
            show(splat)
        }

        @MainActor func show(_ splat: InkSplatterView) {
            var splat = splat
            splat.center = { [counter] in counter.draws += 1; return CGPoint(x: $0.midX, y: $0.midY) }
            // Reduce Motion is on on the hosted runner, and would stop the clock.
            host.rootView = AnyView(splat.frame(width: side, height: side)
                .environment(\._accessibilityReduceMotion, false))
            host.layoutSubtreeIfNeeded()
        }

        /// Out of its window the view stops. Ordered out, it would tick on.
        @MainActor func close() { window.contentView = nil }

        /// Whether the view goes on to draw `times` more times.
        @MainActor func draws(_ times: Int) -> Bool {
            let goal = counter.draws + times
            return reaches { counter.draws >= goal }
        }

        @MainActor func rests(by clock: FrameClock) -> Bool { clock.seesTheEnd { counter.draws } }

        @MainActor var picture: [UInt8] { rasterize(host).px }
        @MainActor var isBlank: Bool { !picture.contains { $0 != 0 } }
    }

    private func splat(_ color: UInt32 = 0xFFD700, duration: Double, loopPeriod: Double? = nil) -> InkSplatterView {
        InkSplatterView(colors: [color], duration: duration, loopPeriod: loopPeriod)
    }

    func testASplatThatHoldsIsNotDrawnAgain() {
        let clock = FrameClock(), live = Live(splat(duration: 1e6))
        defer { clock.stop(); live.close() }
        XCTAssertTrue(live.rests(by: clock))
        XCTAssertFalse(live.isBlank)
    }

    func testASplatThatIsGoneIsNotDrawnAgain() {
        let clock = FrameClock(), live = Live(splat(duration: 0.2))
        defer { clock.stop(); live.close() }
        XCTAssertTrue(reaches { live.isBlank }, "the fade wakes the view by itself")
        XCTAssertTrue(live.rests(by: clock))
        XCTAssertTrue(live.isBlank)
    }

    func testALoopWakesForEverySplat() {
        let live = Live(splat(duration: 0.1, loopPeriod: 0.2))
        defer { live.close() }
        for _ in 0 ..< 3 {
            XCTAssertTrue(reaches { live.isBlank }, "gone")
            XCTAssertTrue(reaches { !live.isBlank }, "landed again")
        }
    }

    /// What the caller changes shows at once, also on a splat that rests.
    func testAChangeShowsWhileTheSplatRests() {
        let clock = FrameClock(), live = Live(splat(duration: 1e6))
        defer { clock.stop(); live.close() }
        XCTAssertTrue(live.rests(by: clock))
        let gold = live.picture
        live.show(splat(0x00E5FF, duration: 1e6))
        XCTAssertTrue(reaches { live.picture != gold }, "another ink")
        live.show(splat(duration: 0.01))
        XCTAssertTrue(reaches { live.isBlank }, "a duration that is over")
        XCTAssertTrue(live.rests(by: clock))
        live.show(splat(duration: 1e6))
        XCTAssertTrue(reaches { live.picture == gold }, "a duration that is not over yet")
        XCTAssertTrue(live.rests(by: clock))
    }

    /// `AnimatedBorderRestTests.testARestingBorderDoesNotSpin` says what this measures.
    func testARestingSplatDoesNotSpin() {
        func cpu() -> Double { Double(Darwin.clock()) / Double(CLOCKS_PER_SEC) }
        for duration in [1e6, 0.01] {
            let frames = FrameClock(), live = Live(splat(duration: duration))
            defer { live.close() }
            XCTAssertTrue(live.rests(by: frames))
            frames.stop()
            runMainLoop(for: 0.1)
            let c = cpu(), t = Date()
            runMainLoop(for: 0.5)
            XCTAssertLessThan((cpu() - c) / Date().timeIntervalSince(t), 0.2, "duration \(duration)")
        }
    }
}
