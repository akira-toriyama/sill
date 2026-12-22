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
}
