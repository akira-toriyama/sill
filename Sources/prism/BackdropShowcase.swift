// prism — ThemeKitUI backdrop bench. Renders the SwiftUI-native
// `ThemedBackdropView` (#17c) live in every theme: fill modes (auto / scrim /
// solid / clear), an arbitrary `Shape` (Capsule pill, uneven corners), the
// `.themedBackdrop` modifier, and a scrim over a vivid pattern so the "dimmed but
// NOT blurred" translucency reads. The `auto` cells blur what is behind prism's
// window in a theme that carries a material (`system`) and are opaque in the
// others. A blur over other windows needs a shell of its own: the WindowShell
// bench's "blurred backdrop" trigger.

import SwiftUI
import AppKit
import PaletteKit
import ThemeKitUI

struct MockBackdrop: View {
    let p: ResolvedPalette

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("ThemeKitUI · backdrop — themed surface for panels/pills/cards (solid, alpha scrim, or the theme's behind-window material; any Shape)")
                .font(sysFont(9, weight: .semibold, design: .monospaced))
                .foregroundColor(Color(nsColor: p.muted))

            HStack(alignment: .top, spacing: 16) {
                cell("auto · theme surface") {
                    ThemedBackdropView(palette: p, bordered: true)
                        .overlay { label("Aa surface") }
                }
                cell("scrim 0.6 · over pattern") {
                    ZStack {
                        pattern
                        ThemedBackdropView(palette: p, fill: .scrim(opacity: 0.6), bordered: true)
                        label("dimmed, not blurred")
                    }
                }
                cell("solid · opaque") {
                    ZStack {
                        pattern
                        ThemedBackdropView(palette: p, fill: .solid, bordered: true)
                        label("opaque")
                    }
                }
            }
            HStack(alignment: .top, spacing: 16) {
                cell("pill · Capsule + border") {
                    ThemedBackdropView(palette: p, in: Capsule(), bordered: true)
                        .overlay { label("⌘K  pill") }
                }
                cell(".themedBackdrop modifier") {
                    label("content")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .themedBackdrop(p, in: RoundedRectangle(cornerRadius: 14, style: .continuous),
                                        bordered: true)
                }
                cell("auto · uneven corners") {
                    ThemedBackdropView(palette: p,
                                       in: UnevenRoundedRectangle(topLeadingRadius: 28,
                                                                  bottomTrailingRadius: 28),
                                       bordered: true)
                        .overlay { label("any Shape") }
                }
                cell("clear · border only") {
                    ThemedBackdropView(palette: p, fill: .clear, bordered: true)
                        .overlay { label("border only") }
                }
            }
        }
        .showcasePanel(p)
    }

    /// A vivid gradient so a scrim's translucency is visible in a static card.
    private var pattern: some View {
        LinearGradient(colors: [Color(nsColor: p.primary),
                                Color(nsColor: p.secondary),
                                Color(nsColor: p.error)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    private func label(_ s: String) -> some View {
        Text(s)
            .font(sysFont(9, weight: .semibold, design: .monospaced))
            .foregroundColor(Color(nsColor: p.foreground))
    }

    @ViewBuilder
    private func cell<V: View>(_ caption: String, @ViewBuilder _ field: () -> V) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(caption)
                .font(sysFont(8, design: .monospaced))
                .foregroundColor(Color(nsColor: p.tertiary))
            field().frame(width: 150, height: 64)
        }
    }
}
