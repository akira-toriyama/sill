import SwiftUI

/// The clock the path-walking pet views draw against, and the one place that
/// decides whether it runs. `ChompCorridorView`, `LinePetsView` and
/// `PathPetView` each carried this branch verbatim.
///
/// Live = `TimelineView(.animation)` with a birth-relative clock
/// (`timeline.date.timeIntervalSince(start)`; `start` is `@State` that is only
/// ever read). Still = a static `Canvas` at an ABSOLUTE clock value in seconds.
/// `paint` must stay a PURE function of `now` — nothing in it may write
/// `@State` — so the same frame can be drawn any number of times.
///
/// Which still: the caller's `frozen:` when it gave one, else
/// `ReduceMotionStill.clock` under Reduce Motion. An explicit frame wins;
/// Reduce Motion only supplies one when the caller supplied none.
///
/// Internal. `PixelSpriteView` follows the same clock rule but draws an `Image`
/// through three modes rather than a `Canvas` through two, and keeps its own
/// branch.
struct StillableCanvas: View {
    let frozen: Double?
    let paint: (inout GraphicsContext, CGSize, _ now: Double) -> Void

    @State private var start = Date()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var stillFrame: Double? {
        frozen ?? (reduceMotion ? ReduceMotionStill.clock : nil)
    }

    var body: some View {
        if let f = stillFrame {
            Canvas { ctx, size in
                paint(&ctx, size, f)
            }
        } else {
            TimelineView(.animation) { timeline in
                Canvas { ctx, size in
                    paint(&ctx, size, timeline.date.timeIntervalSince(start))
                }
            }
        }
    }
}
