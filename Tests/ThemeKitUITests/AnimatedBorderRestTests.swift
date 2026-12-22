// What `AnimatedBorderView` does while nothing on it moves: the clock of an
// effect that rests between flashes, and Reduce Motion.
//
// The redraw counts come from the stroked `Shape` itself: the view asks it for
// its path once per draw, so a shape that counts those calls counts the draws.
// Every still count is paired with a cycling twin in the same window setup, and
// the test skips where the twin does not tick either — a hosted runner does not
// always advance `TimelineView`, and there a still border proves nothing.
//
// (CI-only: XCTest needs a full Xcode.)
import XCTest
import SwiftUI
import AppKit
import os
import TestSupport
import Palette
import PaletteKit
import Effects
@testable import ThemeKitUI

@MainActor
final class AnimatedBorderRestTests: XCTestCase {

    private let theme = resolve(Theme.dracula.spec)
    private let side: CGFloat = 120

    // MARK: - Reduce Motion

    /// Under Reduce Motion the clock stands at 0, which is also when an entrance
    /// burst starts: a border born with a token must rest, not hold the first
    /// blink. The setting is read-only in SwiftUI's public environment, so this
    /// goes through its underscored twin.
    func testReduceMotionShowsNoEntranceFlash() {
        func border(token: Int, reduceMotion: Bool) -> some View {
            var v = AnimatedBorderView(palette: theme, effect: .neon, lineWidth: 3, breathTo: 3,
                                       glow: .none, flashToken: token)
            v.cyclesColors = false
            return v.environment(\._accessibilityReduceMotion, reduceMotion)
        }
        let born = rasterizeHosted(border(token: 1, reduceMotion: true), width: side, height: side)
        let calm = rasterizeHosted(border(token: 0, reduceMotion: true), width: side, height: side)
        XCTAssertGreaterThan(calm.w, 0)
        XCTAssertTrue(calm.px.contains { $0 != 0 }, "the rim itself still draws")
        XCTAssertEqual(born.px, calm.px)
    }

    // MARK: - When the clock is needed

    /// `movesBetweenFlashes` answers for `resolveBorder` without running it, so
    /// the two are compared over every effect, with and without a colour cycle
    /// and a breath.
    func testTheClockRunsExactlyWhenTheResolvedFrameChanges() {
        var specs = canonicalEffectNames.filter { $0 != "random" }.compactMap(borderEffectFor)
        specs.append(EffectSpec(steady: 0x112233, flash: []))
        specs.append(EffectSpec(steady: 0x112233, flash: [0x445566]))
        XCTAssertGreaterThan(specs.count, 10)
        for spec in specs {
            for cycles in [false, true] {
                for breathTo in [3.0, 5.0] {
                    var v = AnimatedBorderView(palette: theme, effect: spec, lineWidth: 3,
                                               breathTo: breathTo, cycleSeconds: 4)
                    v.cyclesColors = cycles
                    let frames = stride(from: 0.0, to: 4.0, by: 0.25).map {
                        resolveBorder(spec: spec, baseWidth: 3, minWidth: 3, maxWidth: breathTo,
                                      cycleSeconds: 4, cycleColors: cycles, now: $0, flash: nil)
                    }
                    XCTAssertEqual(v.movesBetweenFlashes, frames.contains { $0 != frames[0] },
                                   "\(spec) cycles=\(cycles) breathTo=\(breathTo)")
                }
            }
        }
    }

    // MARK: - The clock that runs

    private final class Counter: Sendable {
        private let n = OSAllocatedUnfairLock(initialState: 0)
        var value: Int { n.withLock { $0 } }
        func bump() { n.withLock { $0 += 1 } }
    }

    private struct CountingSquare: Shape {
        let draws: Counter
        func path(in rect: CGRect) -> Path { draws.bump(); return Path(rect) }
    }

    /// Hosted in an unordered window, as in AnimatedBorderEntranceFlashTests.
    private final class Live {
        let draws = Counter()
        let window: NSWindow
        private let host: NSHostingView<AnyView>
        private let make: (Counter, Int) -> AnyView

        @MainActor init(side: CGFloat, make: @escaping (Counter, Int) -> AnyView) {
            self.make = make
            window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: side, height: side),
                              styleMask: [.borderless], backing: .buffered, defer: false)
            host = NSHostingView(rootView: make(draws, 0))
            host.frame = NSRect(x: 0, y: 0, width: side, height: side)
            window.contentView = host
            host.layoutSubtreeIfNeeded()
        }

        @MainActor func setToken(_ token: Int) { host.rootView = make(draws, token) }

        /// Draws made during the next `seconds`.
        @MainActor func drawsDuring(_ seconds: TimeInterval) -> Int {
            let before = draws.value
            let deadline = Date().addingTimeInterval(seconds)
            while Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
            return draws.value - before
        }
    }

    private func live(cycles: Bool) -> Live {
        let theme = theme, side = side
        return Live(side: side) { draws, token in
            var v = AnimatedBorderView(palette: theme, effect: .neon, in: CountingSquare(draws: draws),
                                       lineWidth: 3, breathTo: 3, glow: .none, flashToken: token)
            v.cyclesColors = cycles
            return AnyView(v.frame(width: side, height: side))
        }
    }

    func testARestingBorderStopsDrawingAndAFlashWakesItOnce() throws {
        let cycling = live(cycles: true)
        _ = cycling.drawsDuring(0.2)
        let cyclingDraws = cycling.drawsDuring(0.5)
        cycling.window.orderOut(nil)
        try XCTSkipIf(cyclingDraws < 10, "TimelineView does not tick here (\(cyclingDraws) draws)")

        let resting = live(cycles: false)
        defer { resting.window.orderOut(nil) }
        _ = resting.drawsDuring(0.3)                       // attach + the clock's re-anchor
        XCTAssertEqual(resting.drawsDuring(0.5), 0, "nothing moves, so nothing is drawn")

        resting.setToken(1)
        let burst = resting.drawsDuring(0.4)
        XCTAssertGreaterThanOrEqual(burst, 5, "a flash plays its 5 blinks")
        XCTAssertEqual(resting.drawsDuring(0.5), 0, "the clock stops after the flash")
        print("draws: cycling \(cyclingDraws)/0.5 s, flash \(burst)")
    }
}
