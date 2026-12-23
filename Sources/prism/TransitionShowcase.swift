// prism — the live bench of `Effects`' transitions.
//
// `resolveExit` and `resolveEntrance` are pure math, so the bench drives them:
// one clock loops, and each cell applies the resolved frame to a real
// `ThemedPillView`. The exits run under two tunings, one cut like perch's pills
// and one like wand's cards, because the tuning is what an app supplies. The
// distances are sized to the cells, not copied from the apps.
//
// `PRISM_TRANSITION_T=0.4` (0…1) holds every cell at that progress for a
// deterministic screenshot.

import SwiftUI
import Palette
import PaletteKit
import Effects
import Motion
import ThemeKitUI

/// One loop: rest, play, stay gone.
private let transitionLoopSeconds: Double = 1.8
private let transitionStartSeconds: Double = 0.5
private let transitionPlaySeconds: Double = 0.8

private let transitionFreezeT: Double? =
    ProcessInfo.processInfo.environment["PRISM_TRANSITION_T"].flatMap(Double.init)

/// Eased movement and fade, a buzz on both axes, an opaque pill under its burst.
private let pillExit = ExitTuning(
    fade: .easeOutCubic,
    explode: .init(0.4, easing: .easeOutCubic, fade: .easeOutCubic),
    drop: .init(24, easing: .easeOutCubic, fade: .easeOutCubic),
    rise: .init(24, easing: .easeOutCubic, fade: .easeOutCubic),
    slide: .init(32, easing: .easeOutCubic, fade: .easeOutCubic),
    vibrate: Jitter(x: .init(amplitude: 3, frequency: 6),
                    y: .init(amplitude: 3, frequency: 7, phase: 0.25), endAlpha: 0.4),
    burst: ThemedTransition.Easing { _ in 0 })

/// A drop that accelerates, linear everywhere else, a sideways shake, a card
/// that is gone halfway through its burst.
private let cardExit = ExitTuning(
    fade: .linear,
    explode: .init(0.6, easing: .linear, fade: .linear),
    drop: .init(24, easing: ThemedTransition.Easing { $0 * $0 }, fade: .linear),
    rise: .init(24, easing: .linear, fade: .linear),
    slide: .init(32, easing: .linear, fade: .linear),
    vibrate: Jitter(x: .init(amplitude: 8, frequency: 4), endAlpha: 0),
    burst: ThemedTransition.Easing { 2 * $0 })

private let pillEntrance = EntranceTuning(
    popScale: 0.85, cascadeScale: 0.6, bloomScale: 0.4, dropDistance: 20,
    easing: .easeOutCubic)

// MARK: - The showcase mock (wired into Gallery's `.motion` family)

struct MockTransitions: View, ShowcaseBench {
    let p: ResolvedPalette

    private let exits = ExitEffect.allCases.filter { $0 != .off && $0 != .random }
    private let entrances = EntranceEffect.allCases.filter { $0 != .off && $0 != .random }
    private let bursts: [ExitEffect: ParticleEmission] = [.fireworks: .fireworks, .confetti: .confetti]
    private let columns = [GridItem(.adaptive(minimum: 96 * uiScale), spacing: 8)]

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { timeline in
            let loop = timeline.date.timeIntervalSinceReferenceDate
                .truncatingRemainder(dividingBy: transitionLoopSeconds)
            VStack(alignment: .leading, spacing: 12) {
                section("resolveExit · pill tuning") {
                    ForEach(exits, id: \.self) { exitCell($0, pillExit, at: loop) }
                }
                section("resolveExit · card tuning") {
                    ForEach(exits, id: \.self) { exitCell($0, cardExit, at: loop) }
                }
                section("resolveEntrance · entranceDelay") {
                    ForEach(entrances, id: \.self) { entranceCell($0, at: loop) }
                }
            }
        }
        .showcasePanel(p)
    }

    private func section<V: View>(_ title: String, @ViewBuilder _ cells: () -> V) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(sysFont(9, weight: .semibold, design: .monospaced))
                .foregroundColor(Color(nsColor: p.muted))
            LazyVGrid(columns: columns, alignment: .leading, spacing: 8) { cells() }
        }
    }

    private func progress(at loop: Double, delay: Double = 0) -> Double {
        transitionFreezeT ?? ThemedTransition.progress(
            now: loop, start: transitionStartSeconds, duration: transitionPlaySeconds, delay: delay)
    }

    private func exitCell(_ effect: ExitEffect, _ tuning: ExitTuning, at loop: Double) -> some View {
        let t = progress(at: loop)
        return stage(effect.rawValue) {
            pill("FJ", resolveExit(effect, progress: t, tuning: tuning))
            if let emission = bursts[effect], t > 0, t < 1 {
                ParticleBurstView(emission: emission, colors: [0xFFD700, 0xFF6EC7, 0x00E5FF],
                                  intensity: .subtle, duration: transitionPlaySeconds,
                                  scale: uiScale, frozen: .fraction(t))
            }
        }
    }

    /// Three pills, so the stagger of `cascade` shows.
    private func entranceCell(_ effect: EntranceEffect, at loop: Double) -> some View {
        stage(effect.rawValue) {
            HStack(spacing: 3) {
                ForEach(Array(["A", "S", "D"].enumerated()), id: \.offset) { index, label in
                    let t = progress(at: loop, delay: entranceDelay(effect, index: index, step: 0.16))
                    pill(label, resolveEntrance(effect, progress: t, tuning: pillEntrance))
                }
            }
        }
    }

    private func pill(_ label: String, _ frame: TransitionFrame) -> some View {
        ThemedPillView(palette: p, label: label)
            .scaleEffect(frame.scale)
            .offset(x: frame.dx, y: frame.dy)
            .opacity(frame.alpha)
    }

    private func stage<V: View>(_ name: String, @ViewBuilder _ content: () -> V) -> some View {
        cell(name) {
            ZStack(content: content)
                .frame(maxWidth: .infinity)
                .frame(height: 72 * uiScale)
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6)
                    .stroke(Color(nsColor: p.border), lineWidth: 1))
        }
    }
}
