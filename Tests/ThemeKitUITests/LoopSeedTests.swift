// ThemeKitUI / LoopSeed — a looping burst or splat rolls a new shape in each period.

import XCTest
import TestSupport
import SwiftUI
import Effects
@testable import ThemeKitUI

@MainActor
final class LoopSeedTests: XCTestCase {

    /// `parts` lists what a shape is made of. No part of one period may come back in
    /// a later one, for a loop with a seed and for one without.
    private func assertNoPartComesBack<Part: Hashable>(
        file: StaticString = #filePath, line: UInt = #line, _ parts: (UInt64) -> [Part]) {
        for seed in [nil, 1] as [UInt64?] {
            var seen: Set<Part> = []
            for period in 0...60 as ClosedRange<UInt64> {
                let new = Set(parts(loopSeed(seed, period: period)))
                XCTAssertFalse(new.isEmpty, file: file, line: line)
                let back = new.intersection(seen).count
                XCTAssertEqual(back, 0, "seed \(seed.map(String.init) ?? "nil"), period \(period): "
                               + "\(back) of \(new.count) parts were there before", file: file, line: line)
                seen.formUnion(new)
            }
        }
    }

    func testNoParticleOfALoopComesBack() {
        for emission in [.fireworks, .confetti] as [ParticleEmission] {
            assertNoPartComesBack { seed in
                rollBurst(seed: seed, emission: emission, from: [(x: 0.0, y: 0.0)],
                          colors: [0xFFD700], now: 0).particles
            }
        }
    }

    /// The outline of a splat, as the ratio of each vertex's distance from the centre to
    /// the one before it. A blob that comes back turned, moved or in another size still
    /// has the same ratios.
    func testNoOutlineOfALoopComesBack() {
        assertNoPartComesBack { seed in
            rollSplatter(at: (x: 0, y: 0), size: 100, colors: [0xFFD700], seed: seed, now: 0)
                .units.flatMap { unit in
                    [unit.body, unit.rim].flatMap { blob in
                        let r = blob.map { hypot($0.x - unit.center.x, $0.y - unit.center.y) }
                        return zip(r, r.dropFirst()).map { ($1 / $0 * 1e9).rounded() }
                    }
                }
        }
    }

    /// The first splat of a loop is the one-shot splat, with a seed and without.
    /// (`ParticleBurstViewTests` pins the same for a burst.)
    func testTheFirstSplatOfALoopIsTheOneShotSplat() {
        func picture(_ seed: UInt64?, loopPeriod: Double? = nil, frozen: FrozenFrame? = nil) -> [UInt8] {
            let px = rasterizeHosted(
                InkSplatterView(colors: [0xFFD700, 0xFF6EC7, 0x00E5FF], seed: seed,
                                duration: 1e6, loopPeriod: loopPeriod, frozen: frozen),
                width: 200, height: 200).px
            XCTAssertTrue(px.contains { $0 > 0 }, "the splat drew nothing")
            return px
        }
        for seed in [nil, 1] as [UInt64?] {
            assertSamePicture(picture(seed), picture(seed, loopPeriod: 1e6), "seed \(seed ?? 0)")
        }
        assertSamePicture(picture(nil), picture(0x9E3779B97F4A7C15, frozen: .seconds(0)),
                          "the look of a splat without a seed")
        XCTAssertFalse(picture(1) == picture(2), "a seed picks the splat")
    }
}
