// What `AnimatedBorderView` does while nothing on it moves: the glow of the
// static `primary` stroke (`glowsWithoutEffect`) and the clock of an effect that
// rests between flashes.
//
// The redraw counts come from the stroked `Shape` itself: the view asks it for
// its path once per draw, so a shape that counts those calls counts the draws.
// Beside it runs a `FrameClock`: where no frames come at all, a still border proves
// nothing.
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
        private let drawn = Counter()
        let window: NSWindow
        private let host: NSHostingView<AnyView>
        private let make: (Counter, Int) -> AnyView

        @MainActor init(side: CGFloat, token: Int = 0, make: @escaping (Counter, Int) -> AnyView) {
            self.make = make
            window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: side, height: side),
                              styleMask: [.borderless], backing: .buffered, defer: false)
            host = NSHostingView(rootView: make(drawn, token))
            host.frame = NSRect(x: 0, y: 0, width: side, height: side)
            window.contentView = host
            host.layoutSubtreeIfNeeded()
        }

        /// Out of its window the view stops. Ordered out, it would tick on.
        @MainActor func close() { window.contentView = nil }

        @MainActor func pixels() -> [UInt8] {
            guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return [] }
            host.cacheDisplay(in: host.bounds, to: rep)
            guard let data = rep.bitmapData else { return [] }
            return Array(UnsafeBufferPointer(start: data, count: rep.bytesPerRow * rep.pixelsHigh))
        }

        @MainActor func setToken(_ token: Int) { host.rootView = make(drawn, token) }

        /// Whether the view goes on to draw `times` more times.
        @MainActor func draws(_ times: Int) -> Bool {
            let goal = drawn.value + times
            return reaches { drawn.value >= goal }
        }

        @MainActor func rests(by clock: FrameClock) -> Bool { clock.seesTheEnd { drawn.value } }
    }

    /// Longer than a flash of 5 blinks (0.17 s).
    private let pastAFlash: TimeInterval = 0.3
    /// Blinks for ten minutes: a flash that no host stalls through.
    private let endless = 30 * 600

    private func live(cycles: Bool, token: Int = 0, blinks: @escaping () -> Int = { 5 }) -> Live {
        let theme = theme, side = side
        return Live(side: side, token: token) { draws, token in
            var v = AnimatedBorderView(palette: theme, effect: .neon, in: CountingSquare(draws: draws),
                                       lineWidth: 3, breathTo: 3, glow: .none, flashToken: token)
            v.cyclesColors = cycles
            v.flashBlinks = blinks()
            // Reduce Motion is on on the hosted runner, and would stop the clock.
            return AnyView(v.frame(width: side, height: side)
                .environment(\._accessibilityReduceMotion, false))
        }
    }

    func testARimThatMovesKeepsDrawing() {
        let cycling = live(cycles: true)
        defer { cycling.close() }
        XCTAssertTrue(cycling.draws(30))
    }

    func testARestingBorderStopsDrawingAndAFlashWakesItOnce() {
        let clock = FrameClock()
        defer { clock.stop() }
        var blinks = endless
        let resting = live(cycles: false, blinks: { blinks })
        defer { resting.close() }
        XCTAssertTrue(resting.rests(by: clock), "nothing moves, so nothing is drawn")

        resting.setToken(1)
        XCTAssertTrue(resting.draws(10), "the clock runs while a flash plays")
        blinks = 5
        resting.setToken(2)
        XCTAssertTrue(resting.rests(by: clock), "the clock stops after the flash")

        for token in 3...4 {
            resting.setToken(token)
            XCTAssertTrue(resting.draws(1), "the bump rolls the flash")
            Thread.sleep(forTimeInterval: pastAFlash)
            XCTAssertTrue(resting.rests(by: clock), "a burst nobody saw ends too")
        }
    }

    /// A window can use a whole core without drawing: SwiftUI does that when a
    /// `TimelineView` schedule runs out (0.44 of a core in this test, against 0.005
    /// at rest, 2026-12-22). Load only lowers the share, so it fails no border that
    /// rests, but can hide one that spins.
    func testARestingBorderDoesNotSpin() {
        func cpu() -> Double { Double(clock()) / Double(CLOCKS_PER_SEC) }
        for (token, state) in ["never flashed", "after a flash"].enumerated() {
            let frames = FrameClock(), resting = live(cycles: false, token: token)
            defer { resting.close() }
            XCTAssertTrue(resting.rests(by: frames), state)
            frames.stop()
            runMainLoop(for: 0.1)
            let c = cpu(), t = Date()
            runMainLoop(for: 0.5)
            XCTAssertLessThan((cpu() - c) / Date().timeIntervalSince(t), 0.2, state)
        }
    }

    /// A flash whose end no live frame draws must not leave the clock running:
    /// one that ends while Reduce Motion holds the rim still, and one cut off by
    /// a token bump in the turn that takes the effect away.
    func testAFlashThatEndsUnseenDoesNotHoldTheClock() {
        var reduceMotion = true, effect: EffectSpec? = .neon, blinks = 5
        let theme = theme, side = side
        let border = Live(side: side, token: 1) { draws, token in
            var v = AnimatedBorderView(palette: theme, effect: effect, in: CountingSquare(draws: draws),
                                       lineWidth: 3, breathTo: 3, glow: .none, flashToken: token)
            v.cyclesColors = false
            v.flashBlinks = blinks
            return AnyView(v.frame(width: side, height: side)
                .environment(\._accessibilityReduceMotion, reduceMotion))
        }
        let clock = FrameClock()
        defer { border.close(); clock.stop() }
        runMainLoop(for: 0.1)                              // the clock's re-anchor at attach
        Thread.sleep(forTimeInterval: pastAFlash)
        reduceMotion = false
        border.setToken(1)
        XCTAssertTrue(border.rests(by: clock), "ended under Reduce Motion")

        blinks = endless
        border.setToken(2)
        XCTAssertTrue(border.draws(10), "the flash plays")
        effect = nil
        border.setToken(3)
        XCTAssertTrue(border.rests(by: clock), "no effect")
        effect = .neon
        border.setToken(3)
        XCTAssertTrue(border.rests(by: clock), "cut off with its effect")
    }

    /// The frame the paused clock leaves on screen is the resting rim, not the
    /// last blink: after an entrance flash, and after a flash on a token bump.
    func testTheRimRestsOnItsSteadyHueAfterAFlash() {
        let clock = FrameClock()
        let calm = live(cycles: false), born = live(cycles: false, token: 1)
        defer { clock.stop(); calm.close(); born.close() }
        XCTAssertTrue(born.rests(by: clock))
        let resting = calm.pixels()
        XCTAssertTrue(resting.contains { $0 != 0 })
        XCTAssertEqual(born.pixels(), resting)
        born.setToken(2)
        XCTAssertTrue(born.rests(by: clock))
        XCTAssertEqual(born.pixels(), resting)
    }
}
