// ThemeKitUI — the short motion a list row's leading image plays when the pointer
// comes onto the row (`ListItem.iconEffect`).
//
// Drawn as a transform of the finished image, NOT with a symbol effect: AppKit's
// and SwiftUI's animate SF Symbols and nothing else, and the images a row gets are
// Phosphor glyphs, favicons and app icons. The curves are AppKit's own, read off an
// `NSImageView` that played each effect on an SF Symbol frame by frame (macOS 26 VM,
// 2026-12-23; the same effect on a Phosphor glyph changed no pixel).

import SwiftUI

/// What a row's leading image does when the pointer comes onto the row. The raw
/// values are the words a config file can use.
public enum ListIconEffect: String, Equatable, Sendable, CaseIterable {
    /// Swells, dips and settles.
    case bounce
    /// Fades and comes back.
    case pulse

    /// `bounce`'s size at these seconds; between two of them it eases in and out.
    private static let bounceSizes: [(at: TimeInterval, scale: Double)] =
        [(0, 1), (0.18, 1.24), (0.40, 0.90), (0.58, 1)]

    /// Seconds one play takes.
    var duration: TimeInterval {
        switch self {
        case .bounce: return Self.bounceSizes.last!.at
        case .pulse:  return 2
        }
    }

    /// How the image is drawn `t` seconds into a play. A pure function, at rest
    /// (1, 1) at both ends, so a still frame and the live play cannot differ.
    func pose(at t: TimeInterval) -> (scale: Double, opacity: Double) {
        func eased(_ p: Double) -> Double { (1 - cos(.pi * p)) / 2 }
        switch self {
        case .bounce:
            for (from, to) in zip(Self.bounceSizes, Self.bounceSizes.dropFirst()) where t >= from.at && t < to.at {
                return (from.scale + (to.scale - from.scale) * eased((t - from.at) / (to.at - from.at)), 1)
            }
            return (1, 1)
        case .pulse:
            guard t > 0, t < duration else { return (1, 1) }
            return (1, 1 - 0.7 * eased(2 * t / duration))
        }
    }
}

/// Plays `effect` once each time `isPointed` turns on. The image keeps its layout:
/// a swelling glyph moves nothing beside it.
struct IconEffectPlayer: ViewModifier {
    let effect: ListIconEffect
    let isPointed: Bool
    /// Hold this frame of the play instead (a preview's still).
    let frozen: FrozenFrame?

    @ViewState private var plays = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        if let frozen {
            content.posed(effect.pose(at: frozen.clock(run: effect.duration)))
        } else {
            content
                .keyframeAnimator(initialValue: 0.0, trigger: plays) { image, t in
                    image.posed(effect.pose(at: t))
                } keyframes: { _ in
                    // A play cut off by the next one starts over.
                    MoveKeyframe(0.0)
                    LinearKeyframe(effect.duration, duration: effect.duration)
                }
                .onChange(of: isPointed) { _, on in
                    if on, !reduceMotion { plays += 1 }
                }
        }
    }
}

private extension View {
    nonisolated func posed(_ pose: (scale: Double, opacity: Double)) -> some View {
        scaleEffect(pose.scale).opacity(pose.opacity)
    }
}
