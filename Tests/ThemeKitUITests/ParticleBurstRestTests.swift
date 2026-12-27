// ThemeKitUI / ParticleBurstView — a live burst is drawn while it plays and at no other
// time: not once it is gone, and not between two bursts of a loop.
//
// The view asks `emitters` for the emitter points once per draw, so that closure tells
// `LiveEffect` of every draw. `AnimatedBorderRestTests` says why a `FrameClock` runs
// beside a view that must stay still.
//
// (CI-only: XCTest needs a full Xcode.)

import XCTest
import TestSupport
import SwiftUI
import Effects
@testable import ThemeKitUI

@MainActor
final class ParticleBurstRestTests: XCTestCase {

    // MARK: - The dates of the clock

    /// While a burst plays there is a date for every frame. Once it is gone there is one,
    /// which clears it, and no other until the next burst lands.
    func testTheClockTicksOnlyWhileABurstPlays() {
        let start = Date(timeIntervalSinceReferenceDate: 820_000_000.123)
        // A `Date` this far from its epoch is rounded by up to 1e-7 s.
        let frame = 1.0 / 120, rounding = 1e-6, end = 4.0
        for (duration, loopPeriod) in [(1.1, nil), (0.3, 1.1), (1, 1), (1, 0.4), (0, nil), (0, 0.5),
                                       (1, 0)] as [(Double, Double?)] {
            let clock = BurstClock(start: start, duration: duration, loopPeriod: loopPeriod)
            let name = "duration \(duration), loop \(loopPeriod ?? 0)"
            let dates = Array(clock.entries(from: start, mode: .normal).lazy
                .map { $0.timeIntervalSince(start) }.prefix { $0 < end })
            let period = loopPeriod.flatMap { $0 > 0 ? $0 : nil } ?? .infinity
            for landed in period < end ? Array(stride(from: 0, to: end - 2 * frame, by: period)) : [0] {
                let own = dates.filter { $0 > landed - rounding && $0 < landed + period - rounding }
                let gone = min(landed + duration, landed + period, end)
                XCTAssertLessThan(own.first ?? end, landed + frame + rounding, "\(name): the burst of \(landed) lands")
                XCTAssertTrue(zip(own, own.dropFirst()).allSatisfy { $1 - $0 < frame + rounding },
                              "\(name): the burst of \(landed) skips a frame")
                XCTAssertGreaterThan(own.last ?? 0, gone - frame - rounding, "\(name): the burst of \(landed) stops early")
                XCTAssertLessThan(own.last ?? end, gone + 2 * frame, "\(name): drawn after the burst of \(landed)")
                if gone < min(landed + period, end) {
                    XCTAssertGreaterThanOrEqual(own.last ?? 0, gone, "\(name): the burst of \(landed) is not cleared")
                }
            }
        }
    }

    // MARK: - The view

    private func burst(_ color: UInt32 = 0xFFD700, duration: Double, loopPeriod: Double? = nil) -> LiveEffect.Make {
        { drawn in
            // Large dots that stay in place, so that one is on the picture until it is gone.
            let still = ParticleEmission(count: 1, launch: .radial(speed: 0...0), gravity: 0,
                                         radius: 20...20, alphaSpeed: 0, shape: .dot)
            return ParticleBurstView(emission: still, colors: [color], duration: duration, loopPeriod: loopPeriod,
                                     emitters: { drawn(); return [CGPoint(x: $0.midX, y: $0.midY)] })
        }
    }

    func testABurstThatPlaysKeepsDrawing() {
        let live = LiveEffect(burst(duration: 1e6))
        defer { live.close() }
        XCTAssertTrue(live.draws(30))
        XCTAssertFalse(live.isBlank)
    }

    func testABurstThatIsGoneIsNotDrawnAgain() {
        let clock = FrameClock(), live = LiveEffect(burst(duration: 0.2))
        defer { clock.stop(); live.close() }
        XCTAssertTrue(reaches { live.isBlank }, "the end is drawn")
        XCTAssertTrue(live.rests(by: clock))
        XCTAssertTrue(live.isBlank)
    }

    func testALoopIsNotDrawnBetweenTwoBursts() {
        let clock = FrameClock(), live = LiveEffect(burst(duration: 0.2, loopPeriod: 1e6))
        defer { clock.stop(); live.close() }
        XCTAssertTrue(reaches { live.isBlank }, "the end is drawn")
        XCTAssertTrue(live.rests(by: clock))
        XCTAssertTrue(live.isBlank)
    }

    func testALoopWakesForEveryBurst() {
        let live = LiveEffect(burst(duration: 0.1, loopPeriod: 0.2))
        defer { live.close() }
        for _ in 0 ..< 3 {
            XCTAssertTrue(reaches { live.isBlank }, "gone")
            XCTAssertTrue(reaches { !live.isBlank }, "plays again")
        }
    }

    /// What the caller changes shows at once, also on a view that rests.
    func testAChangeWakesAViewAtRest() {
        let clock = FrameClock(), live = LiveEffect(burst(duration: 0.01))
        defer { clock.stop(); live.close() }
        XCTAssertTrue(live.rests(by: clock))
        XCTAssertTrue(live.isBlank)
        live.show(burst(duration: 1e6))
        XCTAssertTrue(reaches { !live.isBlank }, "a duration that is not over yet")
        XCTAssertTrue(live.draws(30), "it plays on")
        let gold = live.picture
        live.show(burst(0x00E5FF, duration: 1e6))
        XCTAssertTrue(reaches { live.picture != gold }, "another color")
        live.show(burst(duration: 0.01))
        XCTAssertTrue(reaches { live.isBlank }, "a duration that is over")
        XCTAssertTrue(live.rests(by: clock))
    }

    /// `AnimatedBorderRestTests.testARestingBorderDoesNotSpin` says what this measures.
    func testAViewAtRestDoesNotSpin() {
        func cpu() -> Double { Double(Darwin.clock()) / Double(CLOCKS_PER_SEC) }
        for loopPeriod in [nil, 1e6] {
            let frames = FrameClock(), live = LiveEffect(burst(duration: 0.01, loopPeriod: loopPeriod))
            defer { live.close() }
            XCTAssertTrue(live.rests(by: frames))
            frames.stop()
            runMainLoop(for: 0.1)
            let c = cpu(), t = Date()
            runMainLoop(for: 0.5)
            XCTAssertLessThan((cpu() - c) / Date().timeIntervalSince(t), 0.2, "loop \(loopPeriod ?? 0)")
        }
    }
}
