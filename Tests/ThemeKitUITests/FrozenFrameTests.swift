// ThemeKitUI / FrozenFrame — both units name the same frame in every view that
// takes a `frozen:`. Each view case compares the two spellings of one frame byte
// for byte, against a control frame that must differ, so a view that ignored its
// `frozen:` or measured a fraction against the wrong run fails.
// Rasterised windowless (`rasterizeHosted`).
//
// (CI-only: XCTest needs a full Xcode.)

import XCTest
import TestSupport
import SwiftUI
import Effects
@testable import ThemeKitUI

@MainActor
final class FrozenFrameTests: XCTestCase {

    private let hues: [UInt32] = [0xFFD700, 0xFF6EC7, 0x00E5FF]

    func testClockTurnsAFractionIntoAShareOfTheRunAndKeepsSeconds() {
        XCTAssertEqual(FrozenFrame.fraction(0.25).clock(run: 8), 2)
        XCTAssertEqual(FrozenFrame.fraction(-1).clock(run: 8), 0)
        XCTAssertEqual(FrozenFrame.fraction(3).clock(run: 8), 8)
        XCTAssertEqual(FrozenFrame.seconds(12).clock(run: 8), 12, "seconds may pass the end of the run")
    }

    /// `view(fraction)` and `view(seconds)` draw the same pixels, and `view(other)`
    /// draws different ones.
    private func assertSameFrame<V: View>(_ fraction: FrozenFrame, _ seconds: FrozenFrame,
                                          not other: FrozenFrame,
                                          line: UInt = #line, _ view: (FrozenFrame) -> V) {
        let shots = [fraction, seconds, other].map {
            rasterizeHosted(view($0), width: 200, height: 100).px
        }
        XCTAssertTrue(shots[0].contains { $0 > 0 }, "the frozen view drew nothing", line: line)
        XCTAssertTrue(shots[0] == shots[1], "\(fraction) and \(seconds) are the same frame", line: line)
        XCTAssertFalse(shots[0] == shots[2], "\(other) is a different frame", line: line)
    }

    func testBurstFractionIsAShareOfDuration() {
        assertSameFrame(.fraction(0.25), .seconds(0.5), not: .seconds(0.25)) {
            ParticleBurstView(colors: hues, duration: 2, frozen: $0)
        }
    }

    /// The splat holds full opacity for its first two thirds, so the frames
    /// compared are in the fade.
    func testSplatFractionIsAShareOfDuration() {
        assertSameFrame(.fraction(0.875), .seconds(1.75), not: .seconds(0.875)) {
            InkSplatterView(colors: hues, duration: 2, frozen: $0)
        }
    }

    /// Track 164×64 (perimeter 456): 57 pt/s laps it in 8 s.
    func testPetsFractionIsAShareOfTheLap() {
        assertSameFrame(.fraction(0.25), .seconds(2), not: .seconds(0.25)) {
            LinePetsView(speed: 57, frozen: $0)
        }
        assertSameFrame(.fraction(0.25), .seconds(1), not: .seconds(0.25)) {
            LinePetsView(lapSeconds: 4, frozen: $0)
        }
    }

    /// Two frames at 0.5 Hz: one pass takes 2 s, the second frame its latter half.
    func testSpriteFractionIsAShareOfOnePass() {
        assertSameFrame(.fraction(0.75), .seconds(1.5), not: .seconds(0.75)) {
            PixelSpriteView(frames: CanonicalSprite.waddleFrames, hz: 0.5, cell: 6, frozen: $0)
        }
        // The last of eight frames, at a rate whose pass is not a binary fraction.
        let eight = [GhostLook.up, .right, .down, .left].flatMap(CanonicalSprite.ghostFrames(look:))
        assertSameFrame(.fraction(0.875), .seconds(0.625), not: .seconds(0.5)) {
            PixelSpriteView(frames: eight, hz: 1.5, cell: 6, frozen: $0)
        }
    }
}
