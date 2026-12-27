// ThemeKitUI — the clock of an effect that plays once and is gone, or plays again
// every `loopPeriod` (`ParticleBurstView`, `InkSplatterView`).

import SwiftUI

/// The dates on which a live burst or splat has to be drawn: when it lands, for every
/// frame while it changes, and once when it is gone. Between them nothing on it moves.
struct BurstClock: TimelineSchedule {
    /// When the first one lands.
    let start: Date
    /// How long one shows.
    let duration: TimeInterval
    /// nil = it lands once.
    let loopPeriod: Double?
    /// The share of `duration`, from the landing on, in which it holds still.
    var holdFraction = 0.0

    /// The step of `TimelineView(.animation)`: 120 frames a second, also on a screen that
    /// refreshes 165 times (measured on macOS 26, 2026-12-24).
    private static let frame = 1.0 / 120

    /// The cadence that is running `now` seconds after `start`, counted from 0, and the
    /// second at which it landed.
    func cadence(at now: Double) -> (index: UInt64, landed: Double) {
        guard let loopPeriod, loopPeriod > 0 else { return (0, 0) }
        let index = UInt64(max(0, floor(now / loopPeriod)))
        return (index, Double(index) * loopPeriod)
    }

    /// Ends on `.distantFuture`: a schedule that runs out of dates with the effect holds
    /// most of a core from then on, and its last picture never shows (measured on macOS 26,
    /// 2026-12-24).
    func entries(from startDate: Date, mode: Mode) -> UnfoldFirstSequence<Date> {
        sequence(first: startDate) { date in
            guard date < .distantFuture else { return nil }
            return min(start.addingTimeInterval(next(after: date.timeIntervalSince(start))), .distantFuture)
        }
    }

    private func next(after now: Double) -> Double {
        let landed = cadence(at: now).landed, age = now - landed
        let landsAgain = loopPeriod.map { $0 > 0 ? landed + $0 : .infinity } ?? .infinity
        let change = if age < holdFraction * duration {
            min(landed + holdFraction * duration, landsAgain)
        } else if age < duration {
            now
        } else {
            landsAgain
        }
        // Never closer than a frame. That also corrects a `Date` that was rounded to just
        // before the change: the one after it draws the new picture.
        return max(change, now + Self.frame)
    }
}
