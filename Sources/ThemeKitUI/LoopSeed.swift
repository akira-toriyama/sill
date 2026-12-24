// ThemeKitUI — the seeds of an effect that rolls a new shape every `loopPeriod`
// (`ParticleBurstView`, `InkSplatterView`).

/// The seed that a loop rolls its shape from in `period`, counted from 0. The first
/// period rolls from `seed` itself; nil = a fixed seed, so the loop is the same each
/// time it plays.
///
/// The step between two periods must not be 0x9E37…, the one that the generator behind
/// `rollBurst` and `rollSplatter` adds for every number it draws. A seed that moves on by
/// that step only skips one draw, so the shapes of earlier periods come back: a
/// `.fireworks` burst every 5 periods, one particle short, and single splats of ink in
/// the same place.
func loopSeed(_ seed: UInt64?, period: UInt64) -> UInt64 {
    (seed ?? 0x9E3779B97F4A7C15) &+ period &* 0xD1B54A32D192ED03
}
