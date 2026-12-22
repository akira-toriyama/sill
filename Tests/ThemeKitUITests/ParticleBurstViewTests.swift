// ThemeKitUI / ParticleBurstView — how the shapes of a burst draw. The numbers a
// burst is rolled from are pinned in EffectsTests (`ParticlesTests`).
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
}
