// ThemeKitUI — the still frame that an effect view's `frozen:` asks for.

import Foundation

/// The frame an effect view holds still. The case names the unit, so a call site
/// reads `frozen: .fraction(0.5)` or `frozen: .seconds(0.5)`, and a bare number
/// does not compile.
///
/// Every view with a `frozen:` of this type accepts both cases. A fraction is a
/// share of one run of the view's effect:
///
/// | view | one run |
/// |---|---|
/// | `InkSplatterView`, `ParticleBurstView` | `duration` |
/// | `LinePetsView` | one lap of the track |
/// | `PixelSpriteView` | one pass through `frames` |
public enum FrozenFrame: Equatable, Sendable {
    /// A share of one run, clamped to 0…1.
    case fraction(Double)
    /// Seconds since the effect started.
    case seconds(TimeInterval)

    /// The clock value to draw, for an effect whose one run lasts `run` seconds.
    func clock(run: TimeInterval) -> TimeInterval {
        switch self {
        case .fraction(let f): return max(0, min(1, f)) * run
        case .seconds(let s): return s
        }
    }
}
