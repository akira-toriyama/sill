// prism — skeleton bench. Shows the REAL shared `ThemedSkeletonView`
// (ThemeKitUI, SwiftUI-native), one cell per variant / animation, so the
// loading placeholder can be evaluated live in every theme. The shimmer runs
// LIVE here (the bench is where the pulse / wave 演出 is demonstrated and
// felt); `PRISM_SKELETON_FROZEN=1` wires `previewFrozen` on EVERY cell so a
// screenshot lands on the deterministic mid-cycle phase (the same seam style
// as `PRISM_CHOMP_T` / `PRISM_PARTICLE_T`).

import SwiftUI
import PaletteKit
import ThemeKit
import ThemeKitUI

/// `PRISM_SKELETON_FROZEN=1` holds every skeleton at the fixed mid-cycle phase
/// for a deterministic still capture.
private let skeletonFrozen: Bool =
    ProcessInfo.processInfo.environment["PRISM_SKELETON_FROZEN"] == "1"

// MARK: - Showcase: every variant + animation in the current theme

struct MockSkeleton: View, ShowcaseBench {
    let p: ResolvedPalette

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("ThemeKitUI · skeleton — the real shared placeholder (live pulse / wave)")
                .font(sysFont(9, weight: .semibold, design: .monospaced))
                .foregroundColor(Color(nsColor: p.muted))

            // Each cell sizes its skeleton explicitly with `.frame` + left-
            // aligns it — a circle stays square.
            HStack(alignment: .top, spacing: 16) {
                cell("text · pulse", h: 14) {
                    lead { ThemedSkeletonView(palette: p, variant: .text, previewFrozen: skeletonFrozen)
                        .frame(width: 180, height: 12) }
                }
                cell("rounded · wave", h: 18) {
                    lead { ThemedSkeletonView(palette: p, variant: .rounded, animation: .wave, previewFrozen: skeletonFrozen)
                        .frame(width: 180, height: 16) }
                }
                cell("text · none", h: 14) {
                    lead { ThemedSkeletonView(palette: p, variant: .text, animation: .none, previewFrozen: skeletonFrozen)
                        .frame(width: 120, height: 12) }
                }
            }
            HStack(alignment: .top, spacing: 16) {
                cell("circular", h: 44) {
                    lead { ThemedSkeletonView(palette: p, variant: .circular, previewFrozen: skeletonFrozen)
                        .frame(width: 40, height: 40) }
                }
                cell("rectangular", h: 44) {
                    lead { ThemedSkeletonView(palette: p, variant: .rectangular, previewFrozen: skeletonFrozen)
                        .frame(width: 120, height: 40) }
                }
                cell("card row", h: 44) {
                    lead {
                        HStack(spacing: 8) {
                            ThemedSkeletonView(palette: p, variant: .circular, previewFrozen: skeletonFrozen)
                                .frame(width: 32, height: 32)
                            VStack(alignment: .leading, spacing: 6) {
                                ThemedSkeletonView(palette: p, variant: .text, previewFrozen: skeletonFrozen)
                                    .frame(width: 120, height: 11)
                                ThemedSkeletonView(palette: p, variant: .text, previewFrozen: skeletonFrozen)
                                    .frame(width: 80, height: 11)
                            }
                        }
                    }
                }
            }
        }
        .showcasePanel(p)
    }

    /// Left-align an explicitly-sized skeleton within its 230-wide cell (so a
    /// circular / fixed-width specimen keeps its true shape instead of stretching).
    @ViewBuilder
    private func lead<V: View>(@ViewBuilder _ content: () -> V) -> some View {
        HStack(spacing: 0) { content(); Spacer(minLength: 0) }
    }
}
