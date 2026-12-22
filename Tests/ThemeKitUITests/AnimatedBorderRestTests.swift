// What `AnimatedBorderView` does while nothing on it moves: the glow of the
// static `primary` stroke (`glowsWithoutEffect`) and the clock of an effect that
// rests between flashes.
//
// The redraw counts come from the stroked `Shape` itself: the view asks it for
// its path once per draw, so a shape that counts those calls counts the draws.
// A cycling twin in the same window setup has to draw first: where `TimelineView`
// does not tick at all, a still border proves nothing.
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
    /// How far inside the frame the line runs, leaving room for the glow.
    private let pad: CGFloat = 24

    /// A square `inset` points inside the frame.
    private struct InsetSquare: Shape {
        let inset: CGFloat
        func path(in rect: CGRect) -> Path { Path(rect.insetBy(dx: inset, dy: inset)) }
    }

    // MARK: - The glow of the static stroke

    /// The strongest alpha (0…255) strictly outside the line, 3 pt or more away.
    private func alphaOutsideTheLine(effect: EffectSpec? = nil, effectsEnabled: Bool = true,
                                     glow: AnimatedBorderGlow = .bloom,
                                     glowsWithoutEffect: Bool?) -> UInt8 {
        var v = AnimatedBorderView(palette: theme, effect: effect, effectsEnabled: effectsEnabled,
                                   in: InsetSquare(inset: pad), lineWidth: 3, breathTo: 3, glow: glow)
        if let glowsWithoutEffect { v.glowsWithoutEffect = glowsWithoutEffect }
        let r = rasterizeHosted(v, width: side, height: side)
        guard r.w > 0 else { XCTFail("the hosted view produced no bitmap"); return 0 }
        let edge = Int((pad - 3) * CGFloat(r.w) / side)
        var strongest: UInt8 = 0
        for y in 0 ..< r.h {
            for x in 0 ..< r.w where min(x, y, r.w - 1 - x, r.h - 1 - y) < edge {
                strongest = max(strongest, r.px[(y * r.w + x) * 4 + 3])
            }
        }
        return strongest
    }

    func testTheStaticStrokeIsFlatByDefault() {
        XCTAssertEqual(alphaOutsideTheLine(glowsWithoutEffect: nil), 0)
        XCTAssertEqual(alphaOutsideTheLine(effect: .neon, effectsEnabled: false,
                                           glowsWithoutEffect: nil), 0)
    }

    func testTheStaticStrokeGlowsWhenAsked() {
        XCTAssertGreaterThan(alphaOutsideTheLine(glowsWithoutEffect: true), 20)
        XCTAssertGreaterThan(alphaOutsideTheLine(effect: .neon, effectsEnabled: false,
                                                 glowsWithoutEffect: true), 20)
        XCTAssertEqual(alphaOutsideTheLine(glow: .none, glowsWithoutEffect: true), 0,
                       "`glow: .none` stays flat")
    }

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

        @MainActor init(side: CGFloat, token: Int = 0, make: @escaping (Counter, Int) -> AnyView) {
            self.make = make
            window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: side, height: side),
                              styleMask: [.borderless], backing: .buffered, defer: false)
            host = NSHostingView(rootView: make(draws, token))
            host.frame = NSRect(x: 0, y: 0, width: side, height: side)
            window.contentView = host
            host.layoutSubtreeIfNeeded()
        }

        @MainActor func pixels() -> [UInt8] {
            guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return [] }
            host.cacheDisplay(in: host.bounds, to: rep)
            guard let data = rep.bitmapData else { return [] }
            return Array(UnsafeBufferPointer(start: data, count: rep.bytesPerRow * rep.pixelsHigh))
        }

        @MainActor func setToken(_ token: Int) { host.rootView = make(draws, token) }

        /// Draws made during the next `seconds`.
        @MainActor func drawsDuring(_ seconds: TimeInterval) -> Int {
            let before = draws.value
            let deadline = Date().addingTimeInterval(seconds)
            while Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
            return draws.value - before
        }

        /// Draws made during the next `seconds`, and the share of one core that
        /// this process used meanwhile. A window can use a whole core without
        /// drawing: SwiftUI does that when a `TimelineView` schedule runs out
        /// (0.44 of a core in this test, against 0.005 at rest, 2026-12-22).
        @MainActor func rest(_ seconds: TimeInterval) -> (draws: Int, core: Double) {
            func cpu() -> Double { Double(clock()) / Double(CLOCKS_PER_SEC) }
            let c = cpu(), t = Date()
            let drawn = drawsDuring(seconds)
            return (drawn, (cpu() - c) / Date().timeIntervalSince(t))
        }
    }

    private func live(cycles: Bool, token: Int = 0) -> Live {
        let theme = theme, side = side
        return Live(side: side, token: token) { draws, token in
            var v = AnimatedBorderView(palette: theme, effect: .neon, in: CountingSquare(draws: draws),
                                       lineWidth: 3, breathTo: 3, glow: .none, flashToken: token)
            v.cyclesColors = cycles
            // Reduce Motion is on on the hosted runner, and would stop the clock.
            return AnyView(v.frame(width: side, height: side)
                .environment(\._accessibilityReduceMotion, false))
        }
    }

    func testARestingBorderStopsDrawingAndAFlashWakesItOnce() {
        let cycling = live(cycles: true)
        _ = cycling.drawsDuring(0.2)
        XCTAssertGreaterThan(cycling.drawsDuring(0.5), 10, "a rim that moves keeps drawing")
        cycling.window.contentView = nil                   // ordered out, it would tick on

        let resting = live(cycles: false)
        defer { resting.window.orderOut(nil) }
        _ = resting.drawsDuring(0.3)                       // attach + the clock's re-anchor
        let still = resting.rest(0.5)
        XCTAssertEqual(still.draws, 0, "nothing moves, so nothing is drawn")
        XCTAssertLessThan(still.core, 0.2)

        resting.setToken(1)
        let burst = resting.drawsDuring(0.4)
        XCTAssertGreaterThanOrEqual(burst, 5, "a flash plays its 5 blinks")
        let after = resting.rest(0.5)
        XCTAssertEqual(after.draws, 0, "the clock stops after the flash")
        XCTAssertLessThan(after.core, 0.2, "and the window does not spin")

        for token in 2...3 {
            resting.setToken(token)
            Thread.sleep(forTimeInterval: 0.3)             // over before its first frame
            _ = resting.drawsDuring(0.2)
            XCTAssertEqual(resting.drawsDuring(0.3), 0, "a burst nobody saw ends too")
        }
    }

    /// A flash whose end no live frame draws must not leave the clock running:
    /// one that ends while Reduce Motion holds the rim still, and one cut off by
    /// a token bump in the turn that takes the effect away.
    func testAFlashThatEndsUnseenDoesNotHoldTheClock() {
        var reduceMotion = true, effect: EffectSpec? = .neon
        let theme = theme, side = side
        let border = Live(side: side, token: 1) { draws, token in
            var v = AnimatedBorderView(palette: theme, effect: effect, in: CountingSquare(draws: draws),
                                       lineWidth: 3, breathTo: 3, glow: .none, flashToken: token)
            v.cyclesColors = false
            return AnyView(v.frame(width: side, height: side)
                .environment(\._accessibilityReduceMotion, reduceMotion))
        }
        defer { border.window.orderOut(nil) }
        _ = border.drawsDuring(0.4)
        reduceMotion = false
        border.setToken(1)
        _ = border.drawsDuring(0.3)
        XCTAssertEqual(border.drawsDuring(0.3), 0, "ended under Reduce Motion")

        border.setToken(2)
        _ = border.drawsDuring(0.05)
        effect = nil
        border.setToken(3)
        _ = border.drawsDuring(0.1)
        effect = .neon
        border.setToken(3)
        _ = border.drawsDuring(0.3)
        XCTAssertEqual(border.drawsDuring(0.3), 0, "cut off with its effect")
    }

    /// The frame the paused clock leaves on screen is the resting rim, not the
    /// last blink: after an entrance flash, and after a flash on a token bump.
    func testTheRimRestsOnItsSteadyHueAfterAFlash() {
        let calm = live(cycles: false), born = live(cycles: false, token: 1)
        defer { calm.window.orderOut(nil); born.window.orderOut(nil) }
        _ = born.drawsDuring(0.5)
        let resting = calm.pixels()
        XCTAssertTrue(resting.contains { $0 != 0 })
        XCTAssertEqual(born.pixels(), resting)
        born.setToken(2)
        _ = born.drawsDuring(0.5)
        XCTAssertEqual(born.pixels(), resting)
    }
}
