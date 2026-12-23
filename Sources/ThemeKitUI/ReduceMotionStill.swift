import SwiftUI

/// The still frame the effect views rest on when the system asks for reduced
/// motion.
///
/// Every effect renderer here already had the mechanism to stop: a
/// `frozen: FrozenFrame?` input that renders ONE deterministic frame, built so
/// prism can screenshot an effect mid-flight. Honouring Reduce Motion is
/// therefore not new rendering code — it is deciding WHICH still to rest on and
/// saying it in one place, so the views cannot drift to different answers.
///
/// Internal on purpose. An app does not choose this; the system setting does.
/// An app that wants a specific frame already has the public `frozen:`
/// argument, and an explicit `frozen:` still wins over these (see
/// `StillableCanvas` for the line-pets, and `stillFrame` in each of the other
/// views).
enum ReduceMotionStill {

    /// For an effect that ends after its `duration` (`InkSplatterView`,
    /// `ParticleBurstView`).
    ///
    /// Mid-life, not `0`. A burst at t=0 has not emitted and a splatter has not
    /// landed: resting there does not read as "the effect, held still", it
    /// reads as "the effect, broken". Half-way is the frame that still shows
    /// what the effect IS, which is the point of leaving it on screen at all
    /// rather than hiding it.
    static let burst: FrozenFrame = .fraction(0.5)

    /// For an effect that repeats until the view goes away (`LinePetsView`,
    /// `PixelSpriteView`).
    ///
    /// Any fixed second is arbitrary here — a pet's position at 0.5s depends on
    /// its path length and speed, which a constant cannot know. What it must be
    /// is deterministic and past the degenerate opening moment, so the held
    /// frame shows a pet on its path and a sprite on a real animation frame
    /// (at the default 1.5 Hz, 0.5s lands on frame 2 of the cycle) rather than
    /// everything stacked at its origin.
    static let loop: FrozenFrame = .seconds(0.5)
}
