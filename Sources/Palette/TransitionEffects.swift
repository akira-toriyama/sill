// The words for how a surface leaves and enters the screen: the config
// vocabulary behind perch's hint pills and wand's HUD cards. The motion of
// each word is `resolveExit` / `resolveEntrance` in `Effects`.
//
// The words live in `Palette` for the reason `canonicalEffectNames` does: a
// Core that links no AppKit validates its config against them.

/// How a surface leaves the screen. The raw value is the config token.
public enum ExitEffect: String, Sendable, Hashable, CaseIterable {
    /// No motion: the app removes the surface at once.
    case off
    /// Fades in place.
    case fade
    /// Grows while it fades.
    case explode
    /// Falls while it fades.
    case drop
    /// Floats up while it fades.
    case rise
    /// Leaves to the left while it fades.
    case slideLeft = "slide-left"
    /// Leaves to the right while it fades.
    case slideRight = "slide-right"
    /// Shakes in place.
    case vibrate
    /// Bursts into `ParticleEmission.fireworks`.
    case fireworks
    /// Bursts into `ParticleEmission.confetti`.
    case confetti
    /// One of the kinds above, picked by `rolled()`.
    case random

    /// `random` replaced by a kind that moves, never `off`; every other kind
    /// unchanged. Roll once when the effect starts and keep the result: a roll
    /// per frame shows a different effect on every frame.
    public func rolled() -> ExitEffect {
        guard self == .random else { return self }
        return Self.allCases.filter { $0 != .off && $0 != .random }.randomElement() ?? .off
    }
}

/// How a surface enters the screen. The raw value is the config token.
public enum EntranceEffect: String, Sendable, Hashable, CaseIterable {
    /// No motion: the surface is there at once.
    case off
    /// Grows a little into place, opaque from the start.
    case pop
    /// Grows and fades in, each element a moment after the one before
    /// (`entranceDelay` in `Effects`).
    case cascade
    /// Fades in, in place.
    case fadeIn = "fade-in"
    /// Falls into place while it fades in.
    case dropIn = "drop-in"
    /// Grows from less than half its size while it fades in.
    case bloom
    /// One of the kinds above, picked by `rolled()`.
    case random

    /// `random` replaced by a kind that moves, never `off`; every other kind
    /// unchanged. Roll once when the effect starts and keep the result: a roll
    /// per frame shows a different effect on every frame.
    public func rolled() -> EntranceEffect {
        guard self == .random else { return self }
        return Self.allCases.filter { $0 != .off && $0 != .random }.randomElement() ?? .off
    }
}
