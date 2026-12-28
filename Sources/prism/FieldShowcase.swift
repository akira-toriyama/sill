// prism — ThemeKit text-field bench. Hosts the REAL shared `ThemedTextField`
// (ThemeKit) inside the SwiftUI gallery, both as the mock search fields
// (facet tree / wand tome) and a dedicated variant/state showcase, so the
// component can be evaluated live in every theme.

import SwiftUI
import PaletteKit
import ThemeKit
import ThemeKitUI

// MARK: - Showcase: every variant + state in the current theme

struct MockField: View, ShowcaseBench {
    let p: ResolvedPalette

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("ThemeKit · text field — the real shared component (live, editable)")
                .font(sysFont(9, weight: .semibold, design: .monospaced))
                .foregroundColor(Color(nsColor: p.muted))

            HStack(alignment: .top, spacing: 16) {
                cell("outlined · resting", h: 50) {
                    ThemedTextFieldView(palette: p, label: "Filter",
                                    placeholder: "type to filter…",
                                    leading: "magnifying-glass", surface: p.background)
                }
                cell("outlined · focused", h: 50) {
                    ThemedTextFieldView(palette: p, label: "Filter",
                                    placeholder: "type to filter…",
                                    leading: "magnifying-glass", surface: p.background,
                                    previewFocused: true)
                }
                cell("outlined · filled + clear", h: 50) {
                    ThemedTextFieldView(palette: p, label: "Filter", text: "kernel",
                                    leading: "magnifying-glass",
                                    trailing: "x-circle", surface: p.background)
                }
            }
            HStack(alignment: .top, spacing: 16) {
                cell("filled variant", h: 50) {
                    ThemedTextFieldView(palette: p, variant: .filled, label: "Name",
                                    text: "facet", surface: p.background)
                }
                cell("standard variant", h: 50) {
                    ThemedTextFieldView(palette: p, variant: .standard, label: "Tag",
                                    text: "web", surface: p.background)
                }
                cell("error + helper", h: 68) {
                    ThemedTextFieldView(palette: p, label: "Filter", text: "zzz",
                                    leading: "magnifying-glass",
                                    error: "no matches", surface: p.background)
                }
            }
            HStack(alignment: .top, spacing: 16) {
                cell("controlled · binding + key seams (T1)", h: 72, w: 480) {
                    ControlledFieldDemo(p: p)
                }
            }
            HStack(alignment: .top, spacing: 16) {
                cell("handle · the host rewrites a FOCUSED field (prefill + select-all · clear)", h: 104, w: 480) {
                    HandleFieldDemo(p: p)
                }
            }
        }
        .showcasePanel(p)
    }
}

/// The T1 controlled surface, live: the bound model + last key seam are echoed
/// below the field, so typing / Return / Esc(clear) / ↑↓ visibly round-trip
/// through the `Binding<String>` (the facet-3 live-filter wiring).
private struct ControlledFieldDemo: View {
    let p: ResolvedPalette
    @ViewState private var query = "ker"
    @ViewState private var focused = false
    @ViewState private var lastKey = "—"

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            ThemedTextFieldView(palette: p, label: "Search",
                            placeholder: "live filter…",
                            text: $query, focused: $focused,
                            leading: "magnifying-glass", trailing: "x-circle",
                            surface: p.background,
                            onReturn: { lastKey = "⏎"; return true },
                            onEscape: { query = ""; lastKey = "esc·cleared"; return true },
                            onMoveUp: { lastKey = "↑"; return true },
                            onMoveDown: { lastKey = "↓"; return true })
                .frame(height: 46)
            Text("bound: \"\(query)\" · key: \(lastKey) · focus: \(focused ? "on" : "off")")
                .font(sysFont(8, design: .monospaced))
                .foregroundColor(Color(nsColor: p.muted))
        }
    }
}

/// The imperative handle, live: focus the field and type, then press a button —
/// the host rewrites the text WHILE the field keeps focus (the controlled binding
/// alone never does), "Rename" re-selects the whole value like a rename prefill.
/// Start a Japanese conversion and press a button mid-conversion: the handle
/// refuses, and the status line says so — the marked text is the IME's.
private struct HandleFieldDemo: View {
    let p: ResolvedPalette
    @ViewState private var text = "office"
    @ViewState private var handle = ThemedTextFieldHandle()
    @ViewState private var status = "—"

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ThemedTextFieldView(palette: p, label: "Name", text: $text,
                                leading: "pencil", surface: p.background)
                .handle(handle)
                .frame(height: 46)
            HStack(spacing: 8) {
                ThemedButtonView(palette: p, variant: .outlined, size: .small,
                                 title: "Rename") {
                    let ok = handle.setText("renamed", notifying: true)
                    handle.focus(selectingAll: true)
                    status = ok ? "rewrote + selected all" : "refused — the IME is composing"
                }
                ThemedButtonView(palette: p, variant: .outlined, size: .small,
                                 title: "Clear") {
                    let ok = handle.setText("", notifying: true)
                    status = ok ? "cleared, focus kept" : "refused — the IME is composing"
                }
            }
            Text("bound: \"\(text)\" · focused: \(handle.isFocused ? "yes" : "no") · \(status)")
                .font(sysFont(8, design: .monospaced))
                .foregroundColor(Color(nsColor: p.muted))
        }
    }
}
