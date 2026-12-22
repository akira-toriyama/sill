// ThemeKitUI — the themed backdrop surface (#17c, blur t-b0qv).
//
// The surface that panels, pills and cards sit on: a `Shape` filled with the
// theme's surface colour, with an optional hairline border. The palette decides
// what is behind the fill:
//
//   * no `vibrancyMaterial` (every theme with its own background) — nothing. The
//     fill is opaque, or translucent at the palette's `backgroundAlpha`: what is
//     behind shows through DIMMED, not blurred.
//   * a `vibrancyMaterial` (`system`) — that material, blurring what is behind the
//     WINDOW and cut to the shape. It is `BackdropMaterial`, part of the window
//     shell's AppKit floor; everything else here is SwiftUI.
//
// An app that wants a material its theme does not carry adds it to the palette:
// `p.with(background: .some(nil), vibrancyMaterial: .some(.hudWindow))`.
//
// GENERAL by design: the mask is any `Shape` (default a continuous rounded rect),
// the fill is `.auto` from the palette (or explicit), and the border is opt-in.
// Apps pass their corner radius / pill shape; prism shows the same pixels in
// every theme. Re-themes by reassigning `palette`.

import SwiftUI
import AppKit
import PaletteKit

/// How a ``ThemedBackdropView`` fills its shape.
public enum BackdropFill: Sendable, Equatable {
    /// Derive from the palette: a concrete `background` fills opaque, or at the
    /// palette's `backgroundAlpha` (the panel/pill knob) if set. A palette with a
    /// `vibrancyMaterial` blurs what is behind the window, wherever the fill does
    /// not cover it: with a nil `background` the material shows bare, or tinted
    /// with the system surface at `backgroundAlpha`. A nil `background` with no
    /// material is a translucent system surface.
    ///
    /// The material replaces the window's own pixels under the shape, so it is for
    /// a surface that IS the window's background. Over other content of the same
    /// window, use ``scrim(opacity:)``.
    case auto
    /// Opaque themed fill.
    case solid
    /// Translucent tint at `opacity` (0…1) — content/desktop behind shows
    /// through DIMMED, never blurred, whatever the palette's material.
    case scrim(opacity: Double)
    /// No fill — border-only (or a pure spacer).
    case clear
}

/// A themed backdrop surface: a `Shape` filled per ``BackdropFill`` with an
/// optional hairline. The general surface panels/pills/cards sit on.
public struct ThemedBackdropView<S: Shape>: View {
    @Environment(\.sillPalette) private var ambientPalette
    private let explicitPalette: ResolvedPalette?
    /// Explicit argument > ambient `.sillTheme(_:)` > the process default.
    public var palette: ResolvedPalette { explicitPalette ?? ambientPalette ?? pal }
    /// The mask. Default = a continuous rounded rect (r = 10).
    public var shape: S
    public var fill: BackdropFill
    /// Draw a 1pt hairline in `palette.border` around the shape.
    public var bordered: Bool

    public init(palette: ResolvedPalette? = nil,
                in shape: S = RoundedRectangle(cornerRadius: 10, style: .continuous),
                fill: BackdropFill = .auto,
                bordered: Bool = false) {
        self.explicitPalette = palette
        self.shape = shape
        self.fill = fill
        self.bordered = bordered
    }

    public var body: some View {
        let plan = ThemedBackdropView.plan(fill: fill,
                                           hasBackground: palette.background != nil,
                                           backgroundAlpha: palette.backgroundAlpha,
                                           hasMaterial: palette.vibrancyMaterial != nil)
        shape
            .fill(fillColor.opacity(plan.draws ? plan.opacity : 0))
            .background { if plan.blurs { materialLayer } }
            .overlay { borderOverlay }
    }

    /// The blur under the fill. The content shape keeps the surface clickable
    /// where the fill is clear, as a filled one is.
    @ViewBuilder
    private var materialLayer: some View {
        if let material = palette.vibrancyMaterial {
            BackdropMaterial(material: material, shape: shape)
                .contentShape(shape)
        }
    }

    @ViewBuilder
    private var borderOverlay: some View {
        if bordered {
            shape.stroke(Color(nsColor: palette.border), lineWidth: 1)
        }
    }

    /// The surface colour: the theme's `background`, or the dynamic system
    /// surface for a theme that left `background` nil.
    private var fillColor: Color {
        Color(nsColor: palette.background ?? .windowBackgroundColor)
    }

    // MARK: - Pure fill plan (no AppKit; reviewable in isolation)

    /// The decision ``body`` makes, as plain values — does it draw a fill, at what
    /// opacity, and does the material show under it. Kept free of
    /// `NSColor`/SwiftUI so the policy reads clearly.
    struct FillPlan: Equatable { var draws: Bool; var opacity: Double; var blurs = false }

    static func plan(fill: BackdropFill, hasBackground: Bool,
                     backgroundAlpha: CGFloat?, hasMaterial: Bool) -> FillPlan {
        func clamp(_ x: Double) -> Double { max(0, min(1, x)) }
        switch fill {
        case .clear:
            return FillPlan(draws: false, opacity: 0)
        case .solid:
            return FillPlan(draws: true, opacity: 1)
        case .scrim(let o):
            return FillPlan(draws: true, opacity: clamp(o))
        case .auto:
            // Concrete surface ⇒ opaque, or the panel/pill alpha knob if set.
            // Nil background ⇒ the bare material, or a translucent system scrim
            // where there is none. An opaque fill hides the material: skip it.
            let fallback: Double = hasBackground ? 1 : hasMaterial ? 0 : 0.85
            let a = backgroundAlpha.map { clamp(Double($0)) } ?? fallback
            return FillPlan(draws: a > 0, opacity: a, blurs: hasMaterial && a < 1)
        }
    }
}

public extension View {
    /// Place a ``ThemedBackdropView`` behind this view (DRY ergonomic for
    /// `.background(ThemedBackdropView(...))`).
    func themedBackdrop<S: Shape>(
        _ palette: ResolvedPalette,
        in shape: S = RoundedRectangle(cornerRadius: 10, style: .continuous),
        fill: BackdropFill = .auto,
        bordered: Bool = false
    ) -> some View {
        background(ThemedBackdropView(palette: palette, in: shape, fill: fill, bordered: bordered))
    }
}
