// Transition tests: perch's and wand's numbers, reproduced from one function.
//
// The golden rows were printed by perch's and wand's own functions, compiled
// from their sources at perch 9331056 (`GhostDriver.update`,
// `OverlayCanvas.currentAppearState`, `runShake` / `runFade` / `runVibrate`)
// and wand 01e11f8 (`HUDContentView.exitTransform`). A row that changes here
// means that an app which adopts `resolveExit` changes how it looks.

import XCTest
import Motion
@testable import Palette
@testable import Effects

/// `(dx, dy, scale, alpha)`.
private typealias Row = (Double, Double, Double, Double)

/// The progress of each column of the golden rows.
private let columns: [Double] = [0, 0.3, 0.8, 1]

/// Curves that have no name in `Motion`.
private let quadratic = ThemedTransition.Easing { $0 * $0 }
private let never = ThemedTransition.Easing { _ in 0 }

private func cubic(_ amount: Double) -> ExitTuning.Move {
    ExitTuning.Move(amount, easing: .easeOutCubic, fade: .easeOutCubic)
}

private func linear(_ amount: Double, easing: ThemedTransition.Easing = .linear) -> ExitTuning.Move {
    ExitTuning.Move(amount, easing: easing, fade: .linear)
}

private func perchBuzz(endAlpha: Double) -> Jitter {
    Jitter(x: .init(amplitude: 3, frequency: 6),
           y: .init(amplitude: 3, frequency: 7, phase: 0.25), endAlpha: endAlpha)
}

/// perch `narrow`: a pill that the typed prefix removes. `match` differs only
/// in `burst`, where the pill stays opaque under its particles.
private let perchNarrow = ExitTuning(
    fade: .easeOutCubic, explode: cubic(0.4), drop: cubic(120), rise: cubic(120),
    slide: cubic(160), vibrate: perchBuzz(endAlpha: 0.4), burst: .easeOutCubic)

/// perch `unmatch`: every pill, on the red flash.
private let perchUnmatch = ExitTuning(
    fade: .linear, explode: cubic(0.4), drop: cubic(120), rise: cubic(120),
    slide: cubic(160), vibrate: perchBuzz(endAlpha: 1), burst: never)

private let perchShake = Jitter(x: .init(amplitude: 4, frequency: 3), endAlpha: 1)

private let wandCard = ExitTuning(
    fade: .linear, explode: linear(0.6), drop: linear(240, easing: quadratic),
    rise: linear(120), slide: linear(260),
    vibrate: Jitter(x: .init(amplitude: 10, frequency: 4), endAlpha: 0),
    burst: ThemedTransition.Easing { 2 * $0 })

private let perchAppear = EntranceTuning(
    popScale: 0.85, cascadeScale: 0.6, bloomScale: 0.4, dropDistance: 40,
    easing: .easeOutCubic)

final class TransitionGoldenTests: XCTestCase {

    private func check(_ golden: [Row], _ name: String, line: UInt = #line,
                       _ frame: (Double) -> TransitionFrame) {
        for (p, row) in zip(columns, golden) {
            let f = frame(p)
            XCTAssertEqual(f.dx, row.0, accuracy: 1e-9, "\(name) dx at \(p)", line: line)
            XCTAssertEqual(f.dy, row.1, accuracy: 1e-9, "\(name) dy at \(p)", line: line)
            XCTAssertEqual(f.scale, row.2, accuracy: 1e-9, "\(name) scale at \(p)", line: line)
            XCTAssertEqual(f.alpha, row.3, accuracy: 1e-9, "\(name) alpha at \(p)", line: line)
        }
    }

    // MARK: - perch, exits (y down)

    private let perchNarrowNormal: [ExitEffect: [Row]] = [
        .fade: [(0, 0, 1, 1), (0, 0, 1, 0.343), (0, 0, 1, 0.008), (0, 0, 1, 0)],
        .explode: [(0, 0, 1, 1), (0, 0, 1.2628, 0.343), (0, 0, 1.3968, 0.008), (0, 0, 1.4, 0)],
        .drop: [(0, 0, 1, 1), (0, 78.84, 1, 0.343), (0, 119.04, 1, 0.008), (0, 120, 1, 0)],
        .rise: [(0, 0, 1, 1), (0, -78.84, 1, 0.343), (0, -119.04, 1, 0.008), (0, -120, 1, 0)],
        .slideLeft: [(0, 0, 1, 1), (-105.12, 0, 1, 0.343), (-158.72, 0, 1, 0.008), (-160, 0, 1, 0)],
        .slideRight: [(0, 0, 1, 1), (105.12, 0, 1, 0.343), (158.72, 0, 1, 0.008), (160, 0, 1, 0)],
        .vibrate: [(0, 3, 1, 1), (-1.99721868422, 1.69893568819, 1, 0.82),
            (-0.570633909777, -0.485410196625, 1, 0.52), (0, 0, 1, 0.4)],
        .fireworks: [(0, 0, 1, 1), (0, 0, 1, 0.343), (0, 0, 1, 0.008), (0, 0, 1, 0)],
    ]

    private let perchNarrowBold: [ExitEffect: [Row]] = [
        .fade: [(0, 0, 1, 1), (0, 0, 1, 0.343), (0, 0, 1, 0.008), (0, 0, 1, 0)],
        .explode: [(0, 0, 1, 1), (0, 0, 1.42048, 0.343), (0, 0, 1.63488, 0.008), (0, 0, 1.64, 0)],
        .drop: [(0, 0, 1, 1), (0, 126.144, 1, 0.343), (0, 190.464, 1, 0.008), (0, 192, 1, 0)],
        .rise: [(0, 0, 1, 1), (0, -126.144, 1, 0.343), (0, -190.464, 1, 0.008), (0, -192, 1, 0)],
        .slideLeft: [(0, 0, 1, 1), (-168.192, 0, 1, 0.343), (-253.952, 0, 1, 0.008), (-256, 0, 1, 0)],
        .slideRight: [(0, 0, 1, 1), (168.192, 0, 1, 0.343), (253.952, 0, 1, 0.008), (256, 0, 1, 0)],
        .vibrate: [(0, 4.8, 1, 1), (-3.19554989475, 2.7182971011, 1, 0.82),
            (-0.913014255643, -0.7766563146, 1, 0.52), (0, 0, 1, 0.4)],
        .fireworks: [(0, 0, 1, 1), (0, 0, 1, 0.343), (0, 0, 1, 0.008), (0, 0, 1, 0)],
    ]

    func testPerchNarrow() {
        for (effect, golden) in perchNarrowNormal {
            check(golden, "\(effect)") { resolveExit(effect, progress: $0, tuning: perchNarrow) }
        }
        for (effect, golden) in perchNarrowBold {
            check(golden, "\(effect) bold") {
                resolveExit(effect, progress: $0, tuning: perchNarrow, intensity: .bold)
            }
        }
        // perch plays `fade` in place of either burst on `narrow`.
        check(perchNarrowNormal[.fireworks]!, "confetti") {
            resolveExit(.confetti, progress: $0, tuning: perchNarrow)
        }
    }

    private let perchUnmatchNormal: [ExitEffect: [Row]] = [
        .fade: [(0, 0, 1, 1), (0, 0, 1, 0.7), (0, 0, 1, 0.2), (0, 0, 1, 0)],
        .vibrate: [(0, 3, 1, 1), (-1.99721868422, 1.69893568819, 1, 1),
            (-0.570633909777, -0.485410196625, 1, 1), (0, 0, 1, 1)],
    ]

    private let perchUnmatchBold: [ExitEffect: [Row]] = [
        .fade: [(0, 0, 1, 1), (0, 0, 1, 0.7), (0, 0, 1, 0.2), (0, 0, 1, 0)],
        .vibrate: [(0, 4.8, 1, 1), (-3.19554989475, 2.7182971011, 1, 1),
            (-0.913014255643, -0.7766563146, 1, 1), (0, 0, 1, 1)],
    ]

    func testPerchUnmatch() {
        for (effect, golden) in perchUnmatchNormal {
            check(golden, "\(effect)") { resolveExit(effect, progress: $0, tuning: perchUnmatch) }
        }
        for (effect, golden) in perchUnmatchBold {
            check(golden, "\(effect) bold") {
                resolveExit(effect, progress: $0, tuning: perchUnmatch, intensity: .bold)
            }
        }
    }

    func testPerchShake() {
        check([(0, 0, 1, 1), (-1.64579870642, 0, 1, 1), (0.470228201834, 0, 1, 1), (0, 0, 1, 1)], "shake") {
            resolveJitter(perchShake, progress: $0)
        }
        check([(0, 0, 1, 1), (-2.63327793027, 0, 1, 1), (0.752365122934, 0, 1, 1), (0, 0, 1, 1)], "shake bold") {
            resolveJitter(perchShake, progress: $0, intensity: .bold)
        }
    }

    /// On `match` and `unmatch` the pill stays as it is while its particles fly.
    func testPerchBurstLeavesThePillInPlace() {
        for p in columns {
            XCTAssertEqual(resolveExit(.fireworks, progress: p, tuning: perchUnmatch), .rest)
            XCTAssertEqual(resolveExit(.confetti, progress: p, tuning: perchUnmatch), .rest)
        }
    }

    // MARK: - wand, exits (y up)

    private let wandNormal: [ExitEffect: [Row]] = [
        .fade: [(0, 0, 1, 1), (0, 0, 1, 0.7), (0, 0, 1, 0.2), (0, 0, 1, 0)],
        .explode: [(0, 0, 1, 1), (0, 0, 1.18, 0.7), (0, 0, 1.48, 0.2), (0, 0, 1.6, 0)],
        .drop: [(0, 0, 1, 1), (0, -21.6, 1, 0.7), (0, -153.6, 1, 0.2), (0, -240, 1, 0)],
        .rise: [(0, 0, 1, 1), (0, 36, 1, 0.7), (0, 96, 1, 0.2), (0, 120, 1, 0)],
        .slideLeft: [(0, 0, 1, 1), (-78, 0, 1, 0.7), (-208, 0, 1, 0.2), (-260, 0, 1, 0)],
        .slideRight: [(0, 0, 1, 1), (78, 0, 1, 0.7), (208, 0, 1, 0.2), (260, 0, 1, 0)],
        .vibrate: [(0, 0, 1, 1), (6.65739561407, 0, 1, 0.7), (1.90211303259, 0, 1, 0.2), (0, 0, 1, 0)],
        .fireworks: [(0, 0, 1, 1), (0, 0, 1, 0.4), (0, 0, 1, 0), (0, 0, 1, 0)],
        .confetti: [(0, 0, 1, 1), (0, 0, 1, 0.4), (0, 0, 1, 0), (0, 0, 1, 0)],
    ]

    private let wandBold: [ExitEffect: [Row]] = [
        .fade: [(0, 0, 1, 1), (0, 0, 1, 0.7), (0, 0, 1, 0.2), (0, 0, 1, 0)],
        .explode: [(0, 0, 1, 1), (0, 0, 1.288, 0.7), (0, 0, 1.768, 0.2), (0, 0, 1.96, 0)],
        .drop: [(0, 0, 1, 1), (0, -34.56, 1, 0.7), (0, -245.76, 1, 0.2), (0, -384, 1, 0)],
        .rise: [(0, 0, 1, 1), (0, 57.6, 1, 0.7), (0, 153.6, 1, 0.2), (0, 192, 1, 0)],
        .slideLeft: [(0, 0, 1, 1), (-124.8, 0, 1, 0.7), (-332.8, 0, 1, 0.2), (-416, 0, 1, 0)],
        .slideRight: [(0, 0, 1, 1), (124.8, 0, 1, 0.7), (332.8, 0, 1, 0.2), (416, 0, 1, 0)],
        .vibrate: [(0, 0, 1, 1), (10.6518329825, 0, 1, 0.7), (3.04338085214, 0, 1, 0.2), (0, 0, 1, 0)],
        .fireworks: [(0, 0, 1, 1), (0, 0, 1, 0.4), (0, 0, 1, 0), (0, 0, 1, 0)],
        .confetti: [(0, 0, 1, 1), (0, 0, 1, 0.4), (0, 0, 1, 0), (0, 0, 1, 0)],
    ]

    func testWandCard() {
        for (effect, golden) in wandNormal {
            check(golden, "\(effect)") {
                resolveExit(effect, progress: $0, tuning: wandCard, yUp: true)
            }
        }
        for (effect, golden) in wandBold {
            check(golden, "\(effect) bold") {
                resolveExit(effect, progress: $0, tuning: wandCard, intensity: .bold, yUp: true)
            }
        }
    }

    // MARK: - perch, entrances (y down)

    private let perchAppearNormal: [EntranceEffect: [Row]] = [
        .pop: [(0, 0, 0.85, 1), (0, 0, 0.94855, 1), (0, 0, 0.9988, 1), (0, 0, 1, 1)],
        .cascade: [(0, 0, 0.6, 0), (0, 0, 0.8628, 0.657), (0, 0, 0.9968, 0.992), (0, 0, 1, 1)],
        .fadeIn: [(0, 0, 1, 0), (0, 0, 1, 0.657), (0, 0, 1, 0.992), (0, 0, 1, 1)],
        .dropIn: [(0, -40, 1, 0), (0, -13.72, 1, 0.657), (0, -0.32, 1, 0.992), (0, 0, 1, 1)],
        .bloom: [(0, 0, 0.4, 0), (0, 0, 0.7942, 0.657), (0, 0, 0.9952, 0.992), (0, 0, 1, 1)],
    ]

    private let perchAppearBold: [EntranceEffect: [Row]] = [
        .pop: [(0, 0, 0.85, 1), (0, 0, 0.94855, 1), (0, 0, 0.9988, 1), (0, 0, 1, 1)],
        .cascade: [(0, 0, 0.6, 0), (0, 0, 0.8628, 0.657), (0, 0, 0.9968, 0.992), (0, 0, 1, 1)],
        .fadeIn: [(0, 0, 1, 0), (0, 0, 1, 0.657), (0, 0, 1, 0.992), (0, 0, 1, 1)],
        .dropIn: [(0, -64, 1, 0), (0, -21.952, 1, 0.657), (0, -0.512, 1, 0.992), (0, 0, 1, 1)],
        .bloom: [(0, 0, 0.4, 0), (0, 0, 0.7942, 0.657), (0, 0, 0.9952, 0.992), (0, 0, 1, 1)],
    ]

    func testPerchAppear() {
        for (effect, golden) in perchAppearNormal {
            check(golden, "\(effect)") { resolveEntrance(effect, progress: $0, tuning: perchAppear) }
        }
        for (effect, golden) in perchAppearBold {
            check(golden, "\(effect) bold") {
                resolveEntrance(effect, progress: $0, tuning: perchAppear, intensity: .bold)
            }
        }
    }

    /// Every kind that moves is in a table above, so a new case fails here
    /// until its numbers are written down.
    func testTablesCoverTheVocabulary() {
        let exits = Set(ExitEffect.allCases).subtracting([.off, .random])
        XCTAssertEqual(Set(wandNormal.keys), exits)
        XCTAssertEqual(Set(perchNarrowNormal.keys).union([.confetti]), exits)
        XCTAssertEqual(Set(perchAppearNormal.keys),
                       Set(EntranceEffect.allCases).subtracting([.off, .random]))
    }
}

final class TransitionTests: XCTestCase {

    func testOffAndRandomStayAtRest() {
        for p in columns {
            XCTAssertEqual(resolveExit(.off, progress: p, tuning: wandCard), .rest)
            XCTAssertEqual(resolveExit(.random, progress: p, tuning: wandCard), .rest)
            XCTAssertEqual(resolveEntrance(.off, progress: p, tuning: perchAppear), .rest)
            XCTAssertEqual(resolveEntrance(.random, progress: p, tuning: perchAppear), .rest)
        }
    }

    func testProgressIsClamped() {
        for effect in ExitEffect.allCases {
            XCTAssertEqual(resolveExit(effect, progress: -1, tuning: perchNarrow),
                           resolveExit(effect, progress: 0, tuning: perchNarrow))
            XCTAssertEqual(resolveExit(effect, progress: 2, tuning: perchNarrow),
                           resolveExit(effect, progress: 1, tuning: perchNarrow))
        }
        for effect in EntranceEffect.allCases {
            XCTAssertEqual(resolveEntrance(effect, progress: -1, tuning: perchAppear),
                           resolveEntrance(effect, progress: 0, tuning: perchAppear))
            XCTAssertEqual(resolveEntrance(effect, progress: 2, tuning: perchAppear), .rest)
        }
    }

    /// `yUp` mirrors `dy` and nothing else.
    func testYUpMirrorsDy() {
        for effect in ExitEffect.allCases {
            var down = resolveExit(effect, progress: 0.3, tuning: perchNarrow)
            down.dy = -down.dy
            XCTAssertEqual(resolveExit(effect, progress: 0.3, tuning: perchNarrow, yUp: true), down)
        }
        for effect in EntranceEffect.allCases {
            var down = resolveEntrance(effect, progress: 0.3, tuning: perchAppear)
            down.dy = -down.dy
            XCTAssertEqual(resolveEntrance(effect, progress: 0.3, tuning: perchAppear, yUp: true), down)
        }
    }

    /// An overshooting curve carries the movement past its end, never the alpha
    /// out of 0…1.
    func testOvershootKeepsAlphaInRange() {
        let spring = EntranceTuning(popScale: 0.5, cascadeScale: 0.5, bloomScale: 0.5,
                                    dropDistance: 10, easing: .spring())
        let frames = (0...100).map {
            resolveEntrance(.bloom, progress: Double($0) / 100, tuning: spring)
        }
        XCTAssertTrue(frames.contains { $0.scale > 1 })
        XCTAssertTrue(frames.allSatisfy { (0...1).contains($0.alpha) })
    }

    /// 30 ms per element under `cascade`; the others start together.
    func testEntranceDelay() {
        XCTAssertEqual(entranceDelay(.cascade, index: 0), 0)
        XCTAssertEqual(entranceDelay(.cascade, index: 4), 0.12, accuracy: 1e-9)
        XCTAssertEqual(entranceDelay(.cascade, index: 4, step: 0.06), 0.24, accuracy: 1e-9)
        for effect in EntranceEffect.allCases where effect != .cascade {
            XCTAssertEqual(entranceDelay(effect, index: 4), 0)
        }
    }

    /// An element that still waits for its turn is invisible.
    func testWaitingCascadeElementIsInvisible() {
        let p = ThemedTransition.progress(now: 0.05, start: 0, duration: 0.15,
                                          delay: entranceDelay(.cascade, index: 2))
        XCTAssertEqual(resolveEntrance(.cascade, progress: p, tuning: perchAppear).alpha, 0)
    }
}
