// ThemeKitUI — SwiftUI-native pixel-pet border lap (#17h). The pac / ghost
// sprites lap the view's inset border, the SAME lap math the old draw used,
// now drawn into a SwiftUI `Canvas` with nearest-neighbor pixel sprites
// (the Task-2 `drawPixelSprite` helper). Drawn against `StillableCanvas`'s
// clock (sill's `f(now)`). Transparent background.
//
// GENERAL: the `pets`, border `inset` (points), pet `scale` and the pace are
// inputs — an app laps pets around a focused-window ring (halo) or a panel edge
// (facet). The pace is either a fixed `speed` (points per second: a bigger track
// takes longer) or `lapSeconds` (one lap per that many seconds whatever the
// track's size: the speed is re-derived from the view's own size every frame,
// `linePetSpeed(around:lapSeconds:)`, so a view that resizes with its host — a
// panel whose height follows its content — never changes its lap time, and the
// pets keep their place on the lap across the resize). prism passes its showcase
// values (chomp+ghost, scaled by the gallery knob) and gets the same pixels.
// `frozen` (a `FrozenFrame`) holds one frame.
//
// COORDINATE / ORIENTATION
// `linePetPosition(on:distance:)` (Effects) places pets in a NON-flipped
// (+y-UP) frame where "top" = `track.maxY`, and returns `rot` as the travel
// angle measured CCW from +x in that +y-up frame. The SwiftUI `Canvas` here is
// kept in its DEFAULT +y-DOWN space — we do NOT flip the whole CTM. Instead each
// pet's placement is converted to canvas space at the point:
//   * `posCanvas = CGPoint(x: px, y: bounds.height - py)`  (flip y only here)
//   * `rotCanvas = -rot`                                   (negate the angle)
// This keeps the sprites UPRIGHT with no per-sprite flip: the Task-2
// `pixelCGImage` bakes row-0-at-TOP, so a sprite drawn in a +y-DOWN canvas is
// already upright. (The earlier draw fought a +y-up frame and needed internal
// y-flips; here we do not.)
//   * `.chomp` TUMBLES so the mouth opens along travel — drawn with `rotCanvas`.
//     The pac wedge is y-symmetric, so negating the angle does not distort it.
//   * `.ghost` stays UPRIGHT (rotation 0); only its eyes track travel. The gaze
//     is picked from the +y-UP tangent `(cos rot, sin rot)` fed to
//     `GhostLook.facing` (which uses the +y-up convention), so the cardinal is
//     correct even though the body is drawn in the +y-down canvas.
//
// CLOCK: `StillableCanvas` owns it — live, `frozen:` and Reduce Motion. Every
// drawn pixel is a PURE function of `now` (the sprites come from the pure
// Effects selectors; no randomness) — so NO `@ViewState` is written during render.

import SwiftUI
import Effects

public struct LinePetsView: View {
    /// Which pets lap the border, in chase order (leader first).
    public var pets: [LinePet]
    /// Border inset in points (the pets walk the inset rect's perimeter).
    public var inset: CGFloat
    /// Pet render scale.
    public var scale: CGFloat
    /// Lap speed in points/second. Not read while `lapSeconds` is set.
    public var speed: CGFloat
    /// One lap per this many seconds, whatever the track's size; nil walks at
    /// `speed`. Set by `init(pets:inset:scale:lapSeconds:frozen:)`.
    public var lapSeconds: CGFloat?
    /// nil = live; non-nil = hold that frame. A fraction is a share of one lap.
    public var frozen: FrozenFrame?
    /// Points along the track from one pet to the next; nil = 24 × `scale`, about
    /// two ghosts. A var, not an `init` label: the API differ reads a changed label
    /// list as the old initialiser being removed.
    public var chaseGap: CGFloat?
    /// The most frames drawn in a second, below what most screens show: each frame
    /// costs CPU for as long as the pets walk (docs/window-shell.md has the figures).
    /// Raise it for pets that walk fast: at 160 pt/s a 30th of a second is a step
    /// of 5 pt.
    public var maxFramesPerSecond: Double = 30

    /// Pets walking at a fixed `speed` in points per second.
    public init(pets: [LinePet] = [.chomp, .ghost], inset: CGFloat = 18,
                scale: CGFloat = 1, speed: CGFloat = 70, frozen: FrozenFrame? = nil) {
        self.pets = pets
        self.inset = inset
        self.scale = scale
        self.speed = speed
        self.lapSeconds = nil
        self.frozen = frozen
    }

    /// Pets that go once around the track every `lapSeconds`, whatever its size —
    /// for a view whose size follows its host (facet's tree panel grows and
    /// shrinks with its rows; halo's ring follows the focused window).
    public init(pets: [LinePet] = [.chomp, .ghost], inset: CGFloat = 18,
                scale: CGFloat = 1, lapSeconds: CGFloat, frozen: FrozenFrame? = nil) {
        self.pets = pets
        self.inset = inset
        self.scale = scale
        self.speed = 0
        self.lapSeconds = lapSeconds
        self.frozen = frozen
    }

    /// The speed the pets walk `track` at: `speed`, or the one that laps `track`
    /// in `lapSeconds` when that is set.
    func walkSpeed(on track: CGRect) -> CGFloat {
        lapSeconds.map { linePetSpeed(around: track, lapSeconds: $0) } ?? speed
    }

    /// Seconds one lap takes in a view of `size`; 0 when nothing walks there.
    private func lapTime(in size: CGSize) -> TimeInterval {
        let track = CGRect(origin: .zero, size: size).insetBy(dx: inset, dy: inset)
        let speed = walkSpeed(on: track)
        guard track.width > 0, track.height > 0, speed > 0 else { return 0 }
        return Double(2 * (track.width + track.height) / speed)
    }

    public var body: some View {
        StillableCanvas(frozen: frozen, maxFramesPerSecond: maxFramesPerSecond, run: lapTime(in:)) { ctx, size, now in
            paint(into: &ctx, size: size, now: now)
        }
    }

    /// Lap every pet around the inset border and blit its pixel sprite, applying
    /// the +y-up → +y-down conversion at each pet's placement.
    private func paint(into ctx: inout GraphicsContext, size: CGSize, now: Double) {
        let bounds = CGRect(origin: .zero, size: size)
        guard bounds.width > 1, bounds.height > 1, !pets.isEmpty else { return }

        // Lap math — the SAME perimeter walk the old border-lap draw used.
        let track = bounds.insetBy(dx: inset, dy: inset)
        guard track.width > 0, track.height > 0 else { return }
        let speed = walkSpeed(on: track)
        guard speed > 0 else { return }
        let perim = 2 * (track.width + track.height)
        let leader = CGFloat(now).truncatingRemainder(dividingBy: perim / speed) * speed
        let chaseGap = self.chaseGap ?? 24 * scale

        for (i, pet) in pets.enumerated() {
            var pos = leader - CGFloat(i) * chaseGap
            pos = pos.truncatingRemainder(dividingBy: perim)
            if pos < 0 { pos += perim }
            let (px, py, rot) = linePetPosition(on: track, distance: pos)

            // +y-UP frame → +y-DOWN canvas: flip y at the point, negate the angle.
            let posCanvas = CGPoint(x: px, y: bounds.height - py)
            let rotCanvas = -rot

            switch pet {
            case .chomp:
                // Pac TUMBLES so its (y-symmetric) mouth opens along travel.
                let cell = scale * chompPetFootprint / CGFloat(chompPetCells)
                drawPixelSprite(in: &ctx, chompPacSprite(now: now),
                                cell: cell, at: posCanvas, rotation: rotCanvas,
                                color: SpriteColor.pacYellow)
            case .ghost:
                // The ghost stays UPRIGHT — only its eyes track travel. Feed the
                // +y-UP tangent (cos rot, sin rot) to GhostLook.facing (+y → up).
                let look = GhostLook.facing(dx: Double(cos(rot)), dy: Double(sin(rot)))
                let ghost = chompGhostSprite(now: now, look: look)
                // Divisor = the sprite's actual height (not a literal 14) — the
                // parity-faithful sizing the old border-lap ghost draw used.
                let cell = scale * ghostPetFootprint / CGFloat(ghost.height)
                drawPixelSprite(in: &ctx, ghost,
                                cell: cell, at: posCanvas, rotation: 0, color: nil)
            }
        }
    }
}
