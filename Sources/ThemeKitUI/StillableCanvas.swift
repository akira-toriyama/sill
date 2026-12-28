import SwiftUI

/// The clock `LinePetsView` draws against, and the one place that decides
/// whether it runs.
///
/// Live = `TimelineView(.animation)`, at most `maxFramesPerSecond`, with a
/// birth-relative clock (`timeline.date.timeIntervalSince(start)`; `start` is
/// `@ViewState` that is only ever read). Still = a static `Canvas` at the clock value of one `FrozenFrame`.
/// `paint` must stay a PURE function of `now` — nothing in it may write
/// `@ViewState` — so the same frame can be drawn any number of times.
///
/// Which still: the caller's `frozen:` when it gave one, else
/// `ReduceMotionStill.loop` under Reduce Motion. An explicit frame wins;
/// Reduce Motion only supplies one when the caller supplied none.
///
/// The live clock is paused while the `OverlayShell` around it cannot be seen
/// (`OverlaySight`).
///
/// Internal. `PixelSpriteView` follows the same clock rule but draws an `Image`
/// through three modes rather than a `Canvas` through two, and keeps its own
/// branch.
struct StillableCanvas: View {
    let frozen: FrozenFrame?
    /// The most frames the live clock draws in a second.
    let maxFramesPerSecond: Double
    /// Seconds one run takes in a canvas of the given size — what a frozen
    /// fraction is a share of.
    let run: (CGSize) -> TimeInterval
    let paint: (inout GraphicsContext, CGSize, _ now: Double) -> Void

    @ViewState private var start = Date()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isOverlaySeen) private var isOverlaySeen

    private var stillFrame: FrozenFrame? {
        frozen ?? (reduceMotion ? ReduceMotionStill.loop : nil)
    }

    var body: some View {
        if let f = stillFrame {
            Canvas { ctx, size in
                paint(&ctx, size, f.clock(run: run(size)))
            }
        } else {
            // SwiftUI walks the clock up in steps of this interval: tiny ones, or one
            // below 0, hang the main thread. nil is every frame the screen shows.
            TimelineView(.animation(minimumInterval: maxFramesPerSecond < 1000 ? 1 / max(maxFramesPerSecond, 0) : nil,
                                    paused: !isOverlaySeen)) { timeline in
                Canvas { ctx, size in
                    paint(&ctx, size, timeline.date.timeIntervalSince(start))
                }
            }
        }
    }
}
