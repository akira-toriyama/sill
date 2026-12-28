// ThemeKitUI — SwiftUI-native pixel-sprite view (nearest-neighbour, crisp cells).
//
// Replaces the #17a AppKit-backed bridge with a pure SwiftUI `View`.
// Rendering pipeline: `pixelImage(_:color:)` (Task 2) builds a
// 1px/cell CGImage with `.interpolation(.none)`, which `.resizable().frame(…)`
// scales up without any blurring. Intrinsic size: the sprite's `pixelSize(cell:)`,
// expressed via `.frame(width:height:)` on the Image.
//
// Three render branches (NO @ViewState write during render — that's forbidden):
//   1. Single frame (`frames.count == 1`): static Image — no TimelineView.
//   2. Frozen (`frozen != nil`): static Image at the frozen clock value.
//   3. Live animation: `TimelineView(.animation)`; clock is birth-relative
//      (`now = context.date.timeIntervalSince(start)` where `start` is a `@ViewState`
//      default set exactly once at init — reading it during render is fine).

import SwiftUI
import PixelArt
import Effects
import Motion

public struct PixelSpriteView: View {
    /// The animation frames; a single-element array is a static sprite.
    public var frames: [PixelSprite]
    /// Passes through `frames` per second (ignored when `frames.count == 1`).
    public var hz: Double
    /// One sprite cell's size in points.
    public var cell: CGFloat
    /// Override tint (nil = the sprite's intrinsic cell colours).
    public var color: UInt32?
    /// nil = live; non-nil = hold that frame. A fraction is a share of one pass
    /// through `frames`.
    public var frozen: FrozenFrame?

    public init(frames: [PixelSprite], hz: Double = CanonicalSprite.waddleHz,
                cell: CGFloat, color: UInt32? = nil, frozen: FrozenFrame? = nil) {
        self.frames = frames
        self.hz = hz
        self.cell = cell
        self.color = color
        self.frozen = frozen
    }

    /// Convenience for a static (single-frame) sprite.
    public init(sprite: PixelSprite, cell: CGFloat, color: UInt32? = nil) {
        self.init(frames: [sprite], cell: cell, color: color, frozen: nil)
    }

    // Birth timestamp — set once at view identity creation; NEVER written during
    // render. `@ViewState` default `Date()` is captured at the first render and stays
    // stable for the lifetime of this view identity.
    @ViewState private var start = Date()


    /// Reduce Motion rests the effect on a still frame instead of running the
    /// clock — the same substitution `AnimatedBorderView` makes for its rim.
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The frame to hold, if any. An explicit `frozen:` still wins: an app that
    /// asked for a specific frame gets it, and Reduce Motion only supplies one
    /// when the caller supplied none.
    private var stillFrame: FrozenFrame? {
        frozen ?? (reduceMotion ? ReduceMotionStill.loop : nil)
    }

    /// Seconds one pass through `frames` takes. Rounded up, because `1 / hz * hz`
    /// can fall below 1, and a fraction would then land one frame early.
    private var passSeconds: TimeInterval { hz > 0 ? (1 / hz).nextUp : 0 }

    public var body: some View {
        if frames.isEmpty {
            // Defensive: no frames → zero-size transparent placeholder.
            Color.clear.frame(width: 0, height: 0)
        } else if frames.count == 1 {
            spriteImage(frames[0])
        } else if let f = stillFrame {
            spriteImage(ThemedTransition.frameStep(now: f.clock(run: passSeconds),
                                                   hz: hz, frames: frames))
        } else {
            // `context.date.timeIntervalSince(start)` gives seconds elapsed since
            // this view was born; `start` is read (never written) here.
            TimelineView(.animation) { context in
                let now = context.date.timeIntervalSince(start)
                spriteImage(ThemedTransition.frameStep(now: now, hz: hz, frames: frames))
            }
        }
    }

    /// Render `sprite` as a nearest-neighbour Image sized to `pixelSize(cell:)`.
    @ViewBuilder private func spriteImage(_ sprite: PixelSprite) -> some View {
        let size = sprite.pixelSize(cell: cell)
        pixelImage(sprite, color: color)
            .resizable()
            .frame(width: size.width, height: size.height)
    }
}
