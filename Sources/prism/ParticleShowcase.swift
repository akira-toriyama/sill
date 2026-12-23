// prism — the LIVE particle-burst bench (now a CONSUMER of ThemeKitUI).
//
// `Effects`' particle atom (`rollBurst` / `resolveParticles` / `drawParticles`)
// is pure MATH + a draw helper, not a widget. #17a promoted the live host into
// the public `ThemeKitUI.ParticleBurstView` (a thin `NSViewRepresentable` that
// owns the redraw clock and paints the REAL `drawParticles`); prism drops its
// in-tree bridge and just drives that public view — drift-zero, the #16 pattern.
//
// Three stages per card — 花火 fireworks (radial glow), 紙吹雪 confetti (a
// party-popper of tumbling paper) and an app's own `ParticleEmission` — feed the
// SAME public view different inputs, so every theme shows the emissions cycling
// live. Theme-tinted: each burst's palette is the card's `primary` + `secondary`
// plus a festive constant set. `PRISM_PARTICLE_T=0.35` freezes a deterministic
// mid-burst frame (passed to the view's public `frozen` seam as a fraction).

import SwiftUI
import AppKit
import Palette
import PaletteKit
import Effects
import ThemeKitUI

/// The festive base hues every burst mixes with the theme accent (gold / pink
/// / cyan / lime / violet) — guarantees variety even on a monochrome theme.
private let festiveHues: [UInt32] = [0xFFD700, 0xFF6EC7, 0x00E5FF, 0x9EFF00, 0xBC6BFF]

/// `0xRRGGBB` for a resolved `NSColor` (sRGB) — feeds the pure `rollBurst`.
private func hexU32(_ c: NSColor) -> UInt32 {
    guard let s = c.usingColorSpace(.sRGB) else { return 0xFFFFFF }
    let r = UInt32((s.redComponent * 255).rounded())
    let g = UInt32((s.greenComponent * 255).rounded())
    let b = UInt32((s.blueComponent * 255).rounded())
    return (r << 16) | (g << 8) | b
}

/// `PRISM_PARTICLE_T` (0…1) freezes a deterministic mid-burst frame for a static
/// screenshot; absent it, the bench runs live.
private let particleFreeze: FrozenFrame? =
    ProcessInfo.processInfo.environment["PRISM_PARTICLE_T"].flatMap(Double.init).map(FrozenFrame.fraction)

/// An emission that is neither of the named ones: the numbers of wand's gesture
/// burst. Flat dots, and an emitter that was already running when the burst
/// appears, so the first frame is a full disc.
private let ownEmission = ParticleEmission(
    count: 351, launch: .sphere(speed: 185...255), gravity: 80,
    radius: 4.8...7.2, life: (0.5 / 0.78)...(0.7 / 0.78), birth: -0.7...0.08,
    alphaSpeed: -1.5, shape: .dot)

// MARK: - The showcase mock (wired into Gallery's `.particles` family)

/// The whole particle specimen for one theme card: three live stages — 花火,
/// 紙吹雪 and an app's own emission — each driving the REAL `ParticleBurstView`,
/// plus a fact legend.
struct MockParticles: View {
    let p: ResolvedPalette

    /// Theme accent + festive hues — the burst inherits the theme while
    /// staying celebratory (perch's "accent + gold/pink/cyan", generalized).
    private var burstColors: [UInt32] {
        [hexU32(p.primary), hexU32(p.secondary)] + festiveHues
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("Effects · particles — rollBurst → resolveParticles (closed-form) → the real ParticleBurstView (ThemeKitUI)")
                .font(sysFont(9, weight: .semibold, design: .monospaced))
                .foregroundColor(Color(nsColor: p.muted))

            HStack(spacing: 12) {
                // Fireworks burst from upper-centre, and cool and shrink as they fade.
                stage("花火 · fireworks", emission: .fireworks, originY: 0.46,
                      duration: 1.05, radiusSpeed: -2)
                // Confetti shoots up from near the bottom edge (a party popper).
                stage("紙吹雪 · confetti", emission: .confetti, originY: 0.94,
                      duration: 1.6)
            }
            stage("an app's own ParticleEmission · flat dots, already in flight on the first frame",
                  emission: ownEmission, originY: 0.5, duration: 0.78,
                  radiusSpeed: -3.6, intensity: .normal, height: 240)
            legend
        }
        .showcasePanel(p, stroke: p.border)
    }

    /// One labelled live stage — a contained dark-or-theme panel the burst
    /// plays inside, with a "● live" tag so a screenshot reads as moving. The
    /// burst starts at the middle of the panel's width, `originY` of the way down
    /// (the view is flipped, +y down).
    private func stage(_ title: String, emission: ParticleEmission, originY: CGFloat,
                       duration: TimeInterval, radiusSpeed: Double = 0,
                       intensity: EffectIntensity = .bold, height: CGFloat = 132) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                Text(title)
                    .font(sysFont(8.5, weight: .medium, design: .monospaced))
                    .foregroundColor(Color(nsColor: p.foreground))
                liveDot
            }
            ParticleBurstView(emission: emission, colors: burstColors, intensity: intensity,
                              duration: duration, radiusSpeed: radiusSpeed,
                              loopPeriod: duration + 0.4, scale: uiScale,
                              frozen: particleFreeze,
                              emitters: { [CGPoint(x: $0.midX, y: $0.height * originY)] })
                .frame(height: height * uiScale)
                .frame(maxWidth: .infinity)
                .background(RoundedRectangle(cornerRadius: 7)
                    .fill(Color(nsColor: p.background ?? .underPageBackgroundColor)))
                .overlay(RoundedRectangle(cornerRadius: 7)
                    .stroke(Color(nsColor: p.border), lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: 7))
        }
        .frame(maxWidth: .infinity)
    }

    private var liveDot: some View {
        let accent = Color(nsColor: p.primary)
        return HStack(spacing: 3) {
            Circle().fill(accent).frame(width: 6 * uiScale, height: 6 * uiScale)
                .shadow(color: accent, radius: 3)
            Text("live").font(sysFont(8, weight: .bold, design: .monospaced))
                .foregroundColor(accent.opacity(0.9))
        }
    }

    /// The atom's facts, read off the vocabulary (no hard-coded numbers drift).
    private var legend: some View {
        HStack(spacing: 6) {
            Text("intensity").font(sysFont(8, weight: .semibold, design: .monospaced))
                .foregroundColor(Color(nsColor: p.muted))
            ForEach(EffectIntensity.allCases, id: \.self) { i in
                HStack(spacing: 3) {
                    Text(i.rawValue)
                        .font(sysFont(8, weight: .medium, design: .monospaced))
                        .foregroundColor(Color(nsColor: p.foreground))
                    Text(String(format: "%.1f×", i.multiplier))
                        .font(sysFont(7.5, design: .monospaced))
                        .foregroundColor(Color(nsColor: p.primary))
                }
                .padding(.horizontal, 5).padding(.vertical, 2)
                .overlay(RoundedRectangle(cornerRadius: 4)
                    .stroke(Color(nsColor: p.border), lineWidth: 1))
            }
        }
    }
}
