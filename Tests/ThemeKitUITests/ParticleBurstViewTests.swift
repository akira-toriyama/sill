// ThemeKitUI / ParticleBurstView — how the shapes of a burst draw, and which burst
// a seed picks. The numbers a burst is rolled from are pinned in EffectsTests
// (`ParticlesTests`).
// Rasterised windowless (`rasterizeHosted`).

import XCTest
import TestSupport
import SwiftUI
import Effects
@testable import ThemeKitUI

@MainActor
final class ParticleBurstViewTests: XCTestCase {

    /// The RGBA of one red particle of radius 20, held still at the middle of a
    /// 100 pt square, read `dx` points right of its centre.
    private func pixel(_ shape: ParticleShape, dx: Int) -> [UInt8] {
        let still = ParticleEmission(count: 1, launch: .radial(speed: 0...0), gravity: 0,
                                     radius: 20...20, shape: shape)
        let r = rasterizeHosted(
            ParticleBurstView(emission: still, colors: [0xFF0000], frozen: .seconds(0)),
            width: 100, height: 100)
        let scale = r.w / 100
        let i = (50 * scale * r.w + (50 + dx) * scale) * 4
        return Array(r.px[i..<(i + 4)])
    }

    func testADotIsFlatAndASparkHasACoreAndAGlow() {
        // The display's color profile moves pure red a little, so not an exact 0.
        XCTAssertLessThan(pixel(.dot, dx: 0)[1], 64, "no white core")
        XCTAssertEqual(pixel(.dot, dx: 24), [0, 0, 0, 0], "no glow past the edge")
        XCTAssertGreaterThan(pixel(.spark, dx: 0)[1], 128, "a white core")
        XCTAssertGreaterThan(pixel(.spark, dx: 24)[3], 0, "a glow past the edge")
    }

    /// A one-shot, looping or frozen burst of 24 dots. The dots have been in flight
    /// for 1e12 s when the burst starts, so the moment a live view is drawn at does
    /// not move them, and two pictures differ only by their seed.
    private func dots(seed: UInt64?, loopPeriod: Double? = nil,
                      frozen: FrozenFrame? = nil) -> [UInt8] {
        let inFlight = ParticleEmission(count: 24, launch: .sphere(speed: 2e-11...7e-11),
                                        gravity: 0, radius: 2...5, birth: -1e12 ... -1e12,
                                        alphaSpeed: 0, shape: .dot)
        let px = rasterizeHosted(
            ParticleBurstView(emission: inFlight, colors: [0xFFD700, 0xFF6EC7, 0x00E5FF],
                              seed: seed, duration: 1e13, loopPeriod: loopPeriod,
                              frozen: frozen),
            width: 200, height: 200).px
        XCTAssertTrue(px.contains { $0 > 0 }, "the burst drew nothing")
        return px
    }

    func testASeedPicksTheBurst() {
        let one = dots(seed: 1)
        assertSamePicture(one, dots(seed: 1), "the same seed, the same dots")
        assertSamePicture(one, dots(seed: 1, loopPeriod: 1e6), "the first burst of a loop")
        assertSamePicture(one, dots(seed: 1, frozen: .seconds(0)), "a frozen frame")
        XCTAssertFalse(one == dots(seed: 2), "one-shot")
        XCTAssertFalse(one == dots(seed: 2, loopPeriod: 1e6), "loop")
        XCTAssertFalse(one == dots(seed: 2, frozen: .seconds(0)), "frozen")
    }

    func testASeededLoopDoesNotComeBackToItsFirstBurst() {
        func particles(_ period: UInt64) -> Set<Particle> {
            Set(rollBurst(seed: ParticleBurstView.loopSeed(1, period: period),
                          emission: .fireworks, from: [(x: 0.0, y: 0.0)],
                          colors: [0xFFD700], now: 0).particles)
        }
        let first = particles(0)
        XCTAssertFalse(first.isEmpty)
        for period in 1...60 as ClosedRange<UInt64> {
            XCTAssertTrue(first.isDisjoint(with: particles(period)), "period \(period)")
        }
    }

    /// The bursts drawn without a seed are part of the look of the apps that pass none.
    func testWithoutASeedTheBurstsStayTheSame() {
        assertSamePicture(dots(seed: nil), dots(seed: 0xB0BAFE77), "one-shot")
        assertSamePicture(dots(seed: nil, loopPeriod: 1e6),
                          dots(seed: 0x9E3779B97F4A7C15, loopPeriod: 1e6), "loop")
        XCTAssertEqual(ParticleBurstView.loopSeed(nil, period: 3), 4 &* 0x9E3779B97F4A7C15,
                       "a later period of a loop")
        assertSamePicture(dots(seed: nil, frozen: .seconds(0)),
                          dots(seed: 0xC0FFEE, frozen: .seconds(0)), "frozen")
    }
}
