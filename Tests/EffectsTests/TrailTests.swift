// Trail-geometry tests — the pure path primitives (wand's walkPath +
// buildHybridPath corner-rounding, lifted). Deterministic geometry asserted
// against hand-derived values; all boundaries binary-exact (the #6 lesson).
// swift test runs on CI only (CLT has no XCTest).

import XCTest
import AppKit
@testable import Effects

final class TrailTests: XCTestCase {

    // MARK: - resampleAlongPolyline (arc-length walker)

    func testResampleEvenSpacingNoDuplicateEnd() {
        // 100pt line, interval 25 → marks at 0,25,50,75,100 (end NOT doubled).
        let m = resampleAlongPolyline([(x: 0, y: 0), (x: 100, y: 0)], interval: 25)
        XCTAssertEqual(m.count, 5)
        XCTAssertEqual(m.map { $0.point.x }, [0, 25, 50, 75, 100])
        XCTAssertTrue(m.allSatisfy { $0.point.y == 0 })
        XCTAssertTrue(m.allSatisfy { $0.tangent == (x: 1, y: 0) })  // forward along +x
    }

    func testResampleUnevenAppendsHead() {
        // interval 30 on 100pt → 0,30,60,90, then the head (100) is appended.
        let m = resampleAlongPolyline([(x: 0, y: 0), (x: 100, y: 0)], interval: 30)
        XCTAssertEqual(m.map { $0.point.x }, [0, 30, 60, 90, 100])
    }

    /// The walk adds `interval` up, so on a length that the interval divides it
    /// can stop a rounding error short of the end (16.8 × 5 ⇒ 83.99999999999999).
    func testResampleMarksTheEndOnceWhenTheIntervalDividesTheLength() {
        for tenths in 5...200 {
            let interval = Double(tenths) / 10
            for count in 1...60 {
                let length = interval * Double(count)
                for angle in [0.0, 0.7, 2.5] {
                    let end = (x: 3 + length * cos(angle), y: -7 + length * sin(angle))
                    let m = resampleAlongPolyline([(x: 3, y: -7), end], interval: interval)
                    guard m.count == count + 1, let last = m.last, last.point == end else {
                        return XCTFail("interval \(interval) × \(count) at \(angle): \(m.count) marks, "
                                       + "ending at \(m.suffix(2).map(\.point)) instead of once at \(end)")
                    }
                }
            }
        }
    }

    func testResampleCarriesAcrossCorner() {
        // L-shape: right 50 then up 50, interval 25. Spacing must carry through
        // the join: 0,25,50 (corner) along x, then 25,50 up y → y = 25, 50.
        let m = resampleAlongPolyline([(x: 0, y: 0), (x: 50, y: 0), (x: 50, y: 50)],
                                      interval: 25)
        XCTAssertEqual(m.map { $0.point.x }, [0, 25, 50, 50, 50])
        XCTAssertEqual(m.map { $0.point.y }, [0, 0, 0, 25, 50])
        XCTAssertEqual(m[4].tangent.x, 0, accuracy: 1e-9)   // last leg points +y
        XCTAssertEqual(m[4].tangent.y, 1, accuracy: 1e-9)
    }

    func testResampleEdgeCases() {
        XCTAssertTrue(resampleAlongPolyline([] as [(x: Double, y: Double)], interval: 10).isEmpty)
        XCTAssertTrue(resampleAlongPolyline([(x: 0, y: 0), (x: 9, y: 0)], interval: 0).isEmpty)
        // single point → one mark, default tangent.
        let one = resampleAlongPolyline([(x: 3, y: 4)], interval: 5)
        XCTAssertEqual(one.count, 1)
        XCTAssertTrue(one[0].tangent == (x: 1, y: 0))
    }

    func testRoundedCornerCutsAndBridges() {
        // ⌐ corner at (10,0); radius 4 ≤ ½·10 → P=(6,0), Q=(10,4) via (10,0).
        let steps = roundedCornerPath([(x: 0, y: 0), (x: 10, y: 0), (x: 10, y: 10)],
                                      radius: 4)
        XCTAssertEqual(steps, [
            .move(x: 0, y: 0),
            .line(x: 6, y: 0),
            .quadCurve(x: 10, y: 4, cx: 10, cy: 0),
            .line(x: 10, y: 10),
        ])
    }

    func testRoundedCornerRadiusCappedToHalfLeg() {
        // Huge radius is capped to ½ the shorter adjacent leg (5 here).
        let steps = roundedCornerPath([(x: 0, y: 0), (x: 10, y: 0), (x: 10, y: 10)],
                                      radius: 100)
        XCTAssertEqual(steps, [
            .move(x: 0, y: 0),
            .line(x: 5, y: 0),
            .quadCurve(x: 10, y: 5, cx: 10, cy: 0),
            .line(x: 10, y: 10),
        ])
    }

    func testRoundedCornerTrivialCounts() {
        XCTAssertEqual(roundedCornerPath([] as [(x: Double, y: Double)], radius: 4), [])
        XCTAssertEqual(roundedCornerPath([(x: 1, y: 2)], radius: 4), [.move(x: 1, y: 2)])
        XCTAssertEqual(roundedCornerPath([(x: 0, y: 0), (x: 5, y: 5)], radius: 4),
                       [.move(x: 0, y: 0), .line(x: 5, y: 5)])
    }

    @MainActor
    func testNSBezierPathFromSteps() {
        let steps = roundedCornerPath([(x: 0, y: 0), (x: 10, y: 0), (x: 10, y: 10)],
                                      radius: 4)
        let path = nsBezierPath(steps, lineWidth: 2)
        XCTAssertEqual(path.elementCount, 4)        // move, line, curve, line
        XCTAssertEqual(path.lineWidth, 2, accuracy: 1e-9)
        var pts = [NSPoint](repeating: .zero, count: 3)
        XCTAssertEqual(path.element(at: 0, associatedPoints: &pts), .moveTo)
        XCTAssertEqual(path.element(at: 2, associatedPoints: &pts), .cubicCurveTo)
    }
}
