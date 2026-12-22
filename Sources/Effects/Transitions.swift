// Transitions — the motion of `ExitEffect` and `EntranceEffect`: a pure
// `progress -> (dx, dy, scale, alpha)` for each word.
//
// The word decides what moves and which way; the app's tuning decides how far
// and on which curve. No tuning ships here, because perch's pills and wand's
// cards agree on the words and not on the distances and curves.
//
// The app owns the clock and the duration, as in the rest of Effects. It turns
// `now` into a progress with `ThemedTransition.progress`, and rolls `random`
// once when the effect starts (`ExitEffect.rolled()`).

import Foundation
import Palette
import Motion

// MARK: - The frame

/// Where a surface is at one moment of a transition, relative to its resting
/// place.
public struct TransitionFrame: Sendable, Hashable {
    /// Offset in points, `+` to the right.
    public var dx: Double
    /// Offset in points, `+` down unless the frame was resolved with `yUp`.
    public var dy: Double
    /// Scale about the surface's centre.
    public var scale: Double
    /// Opacity, 0…1.
    public var alpha: Double

    public init(dx: Double = 0, dy: Double = 0, scale: Double = 1, alpha: Double = 1) {
        self.dx = dx
        self.dy = dy
        self.scale = scale
        self.alpha = alpha
    }

    /// In place, at full size, opaque.
    public static let rest = TransitionFrame()
}

// MARK: - Exit

/// How far, and on which curve, each `ExitEffect` moves in one app.
public struct ExitTuning: Sendable {
    /// A movement that ends somewhere else, with the fade that goes with it.
    public struct Move: Sendable {
        /// What the movement adds by its end: points for `drop`, `rise` and
        /// the slides, scale for `explode` (0.4 ends at 1.4).
        public var amount: Double
        /// The curve of the movement.
        public var easing: ThemedTransition.Easing
        /// The curve of the fade: alpha is `1 - fade(progress)`.
        public var fade: ThemedTransition.Easing

        public init(_ amount: Double, easing: ThemedTransition.Easing,
                    fade: ThemedTransition.Easing) {
            self.amount = amount
            self.easing = easing
            self.fade = fade
        }
    }

    /// `fade`: alpha is `1 - fade(progress)`.
    public var fade: ThemedTransition.Easing
    public var explode: Move
    public var drop: Move
    public var rise: Move
    /// Both `slideLeft` and `slideRight`.
    public var slide: Move
    public var vibrate: Jitter
    /// How the surface itself fades under its particles, for `fireworks` and
    /// `confetti`: alpha is `1 - burst(progress)`. A curve that stays at 0
    /// keeps the surface opaque.
    public var burst: ThemedTransition.Easing

    public init(fade: ThemedTransition.Easing, explode: Move, drop: Move,
                rise: Move, slide: Move, vibrate: Jitter,
                burst: ThemedTransition.Easing) {
        self.fade = fade
        self.explode = explode
        self.drop = drop
        self.rise = rise
        self.slide = slide
        self.vibrate = vibrate
        self.burst = burst
    }
}

/// The surface at `progress` (0…1, clamped) of its exit. `intensity`
/// multiplies the distances, the growth and the shake, not the fade. Pass
/// `yUp` when the view that draws the frame is not flipped.
///
/// `off` and `random` have no motion and return `.rest`.
public func resolveExit(_ effect: ExitEffect, progress: Double, tuning: ExitTuning,
                        intensity: EffectIntensity = .normal,
                        yUp: Bool = false) -> TransitionFrame {
    let k = intensity.multiplier
    func moved(_ move: ExitTuning.Move) -> Double { move.amount * k * move.easing(progress) }
    func faded(_ curve: ThemedTransition.Easing) -> Double { min(1, max(0, 1 - curve(progress))) }
    let down: Double = yUp ? -1 : 1

    switch effect {
    case .off, .random:
        return .rest
    case .fade:
        return TransitionFrame(alpha: faded(tuning.fade))
    case .explode:
        return TransitionFrame(scale: 1 + moved(tuning.explode), alpha: faded(tuning.explode.fade))
    case .drop:
        return TransitionFrame(dy: down * moved(tuning.drop), alpha: faded(tuning.drop.fade))
    case .rise:
        return TransitionFrame(dy: -down * moved(tuning.rise), alpha: faded(tuning.rise.fade))
    case .slideLeft:
        return TransitionFrame(dx: -moved(tuning.slide), alpha: faded(tuning.slide.fade))
    case .slideRight:
        return TransitionFrame(dx: moved(tuning.slide), alpha: faded(tuning.slide.fade))
    case .vibrate:
        return resolveJitter(tuning.vibrate, progress: progress, intensity: intensity, yUp: yUp)
    case .fireworks, .confetti:
        return TransitionFrame(alpha: faded(tuning.burst))
    }
}

// MARK: - Jitter

/// A shake in place that dies out by the end of the run.
public struct Jitter: Sendable, Hashable {
    /// The shake along one axis.
    public struct Wave: Sendable, Hashable {
        /// Points at the start of the run.
        public var amplitude: Double
        /// Cycles over the run.
        public var frequency: Double
        /// Where in its cycle the wave starts, in cycles: 0 starts in place,
        /// 0.25 at the full amplitude.
        public var phase: Double

        public init(amplitude: Double, frequency: Double, phase: Double = 0) {
            self.amplitude = amplitude
            self.frequency = frequency
            self.phase = phase
        }

        /// No movement along this axis.
        public static let still = Wave(amplitude: 0, frequency: 0)
    }

    public var x: Wave
    public var y: Wave
    /// The alpha at the end of the run, reached linearly from 1.
    public var endAlpha: Double

    public init(x: Wave, y: Wave = .still, endAlpha: Double) {
        self.x = x
        self.y = y
        self.endAlpha = endAlpha
    }
}

/// The surface at `progress` (0…1, clamped) of a shake: the motion of
/// `ExitEffect.vibrate`, public for a shake that is not an exit, such as
/// perch's on a key that matches no hint.
public func resolveJitter(_ jitter: Jitter, progress: Double,
                          intensity: EffectIntensity = .normal,
                          yUp: Bool = false) -> TransitionFrame {
    let p = min(1, max(0, progress))
    func offset(_ wave: Jitter.Wave) -> Double {
        wave.amplitude * intensity.multiplier
            * ThemedTransition.dampedSine(p, frequency: wave.frequency, phase: wave.phase)
    }
    return TransitionFrame(dx: offset(jitter.x), dy: (yUp ? -1 : 1) * offset(jitter.y),
                           alpha: ThemedTransition.lerp(1, jitter.endAlpha, p))
}

// MARK: - Entrance

/// Where each `EntranceEffect` starts in one app, and the curve they share.
public struct EntranceTuning: Sendable {
    /// The scale `pop` starts at.
    public var popScale: Double
    /// The scale `cascade` starts at.
    public var cascadeScale: Double
    /// The scale `bloom` starts at.
    public var bloomScale: Double
    /// How far above its place `dropIn` starts, in points.
    public var dropDistance: Double
    /// The curve of the movement and of the fade.
    public var easing: ThemedTransition.Easing

    public init(popScale: Double, cascadeScale: Double, bloomScale: Double,
                dropDistance: Double, easing: ThemedTransition.Easing) {
        self.popScale = popScale
        self.cascadeScale = cascadeScale
        self.bloomScale = bloomScale
        self.dropDistance = dropDistance
        self.easing = easing
    }
}

/// The surface at `progress` (0…1, clamped) of its entrance. `intensity`
/// multiplies the distance of `dropIn`, not the starting scales. Pass `yUp`
/// when the view that draws the frame is not flipped.
///
/// `off` and `random` have no motion and return `.rest`.
public func resolveEntrance(_ effect: EntranceEffect, progress: Double,
                            tuning: EntranceTuning,
                            intensity: EffectIntensity = .normal,
                            yUp: Bool = false) -> TransitionFrame {
    let e = tuning.easing(progress)
    let alpha = min(1, max(0, e))
    func grown(from start: Double) -> Double { ThemedTransition.lerp(start, 1, e) }

    switch effect {
    case .off, .random:
        return .rest
    case .pop:
        return TransitionFrame(scale: grown(from: tuning.popScale))
    case .cascade:
        return TransitionFrame(scale: grown(from: tuning.cascadeScale), alpha: alpha)
    case .fadeIn:
        return TransitionFrame(alpha: alpha)
    case .dropIn:
        let above = tuning.dropDistance * intensity.multiplier * (1 - e)
        return TransitionFrame(dy: yUp ? above : -above, alpha: alpha)
    case .bloom:
        return TransitionFrame(scale: grown(from: tuning.bloomScale), alpha: alpha)
    }
}

/// Seconds that element `index` waits before its entrance starts: `step` for
/// each element before it under `cascade`, 0 under every other kind. Pass it
/// as the `delay` of `ThemedTransition.progress`; a waiting element then
/// resolves at progress 0, where `cascade` is invisible.
public func entranceDelay(_ effect: EntranceEffect, index: Int,
                          step: TimeInterval = ThemedTransition.Duration.staggerStep) -> TimeInterval {
    effect == .cascade ? step * Double(index) : 0
}
