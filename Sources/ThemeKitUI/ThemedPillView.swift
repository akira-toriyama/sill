import SwiftUI
import AppKit
import Palette
import PaletteKit
import Effects   // EffectSpec — the animated border-effect knob (#17k)

// MARK: - Pure logic (deterministic XCTest surface; no SwiftUI/AppKit)

/// Palette-free, SwiftUI-free helpers for ThemedPill. The whole point is that
/// these are unit-testable in CI without a window or a resolved palette.
enum PillLogic {
    /// Split `label` into a typed prefix (first `typedCount` chars, clamped to
    /// `0...count`) and the remaining suffix.
    static func splitLabel(_ label: String, typedCount: Int) -> (prefix: String, suffix: String) {
        let n = max(0, min(typedCount, label.count))
        let cut = label.index(label.startIndex, offsetBy: n)
        return (String(label[label.startIndex..<cut]), String(label[cut...]))
    }

    /// A `.circle` pill is only drawn as a circle for a single glyph.
    static func isCircleEligible(_ label: String) -> Bool { label.count <= 1 }

    /// `.circle` degrades to `.pill` for multi-glyph labels; every other shape is
    /// returned unchanged.
    static func resolvedShape(_ requested: ThemedPillView.Shape,
                              label: String) -> ThemedPillView.Shape {
        (requested == .circle && !isCircleEligible(label)) ? .pill : requested
    }

    /// The typed prefix is drawn in the error colour on a miss, else the accent.
    static func prefixUsesError(_ state: ThemedPillView.State) -> Bool { state == .miss }

    /// The animated effect rim shows on idle/matched but NEVER on a miss — the red
    /// error stroke is a semantic signal the rim must not eat. No effect ⇒ no rim
    /// (the pill keeps its static tri-state border). Applies to every shape,
    /// including the underline bar.
    static func showsEffectRim(hasEffect: Bool, state: ThemedPillView.State) -> Bool {
        hasEffect && state != .miss
    }
}

// MARK: - ThemedPillView (display / indicator pill; pure SwiftUI)

/// A non-interactive themed pill — the display/indicator counterpart to the
/// interactive `ThemedChip`: 5 shape presets, a two-color typed-prefix label,
/// idle/matched/miss result states, frost, a drop shadow, and an optional corner
/// badge. Clickable tokens stay `ThemedChip`'s job — this widget renders, it does
/// not interact. No app draws with it: perch has hundreds of hints on screen, and
/// draws the same look with `ThemedPillCanvasView`.
public struct ThemedPillView: View {
    public enum Shape: Equatable, Sendable { case pill, square, circle, underline, tag }
    public enum State: Equatable, Sendable { case idle, matched, miss }

    @Environment(\.sillPalette) private var ambientPalette
    private let explicitPalette: ResolvedPalette?
    /// Explicit argument > ambient `.sillTheme(_:)` > the process default.
    public var palette: ResolvedPalette { explicitPalette ?? ambientPalette ?? pal }
    public var label: String
    public var shape: Shape
    public var state: State
    public var typedCount: Int
    public var badge: String?
    public var accent: Color?
    public var surfaceAlpha: Double?
    public var frosted: Bool
    public var elevated: Bool
    public var transform: CGAffineTransform
    public var opacity: Double
    /// Non-nil ⇒ the pill carries an animated neon/effect rim (stroked along its
    /// own shape via `AnimatedBorderView`), replacing the static idle/matched
    /// border; nil ⇒ the current tri-state border, byte-identical. A miss always
    /// keeps the error stroke. 派手/静か is the app's call (pass nil to rest).
    public var borderEffect: EffectSpec?
    /// Glow style for the effect rim (`.none` flat / `.bloom` neon-tube halo).
    public var borderGlow: AnimatedBorderGlow
    /// Seconds for one full colour cycle of the effect rim.
    public var borderCycleSeconds: Double
    /// Bump to roll a focus/match blink burst on the effect rim. No-op when
    /// `borderEffect == nil`.
    public var flashToken: Int
    /// Hold the rim's live cycle at a fixed phase (prism deterministic capture).
    public var previewFrozen: Bool
    /// The phase held when `previewFrozen`.
    public var previewPhase: CGFloat
    /// The sizes, the corners, the miss fill and the badge's place. A `var` outside
    /// the init: the API differ reads a changed init label set as a removal.
    public var style = PillStyle()

    public init(palette: ResolvedPalette? = nil,
                label: String,
                shape: Shape = .pill,
                state: State = .idle,
                typedCount: Int = 0,
                badge: String? = nil,
                accent: Color? = nil,
                surfaceAlpha: Double? = nil,
                frosted: Bool = false,
                elevated: Bool = true,
                transform: CGAffineTransform = .identity,
                opacity: Double = 1,
                borderEffect: EffectSpec? = nil,
                borderGlow: AnimatedBorderGlow = .bloom,
                borderCycleSeconds: Double = 5,
                flashToken: Int = 0,
                previewFrozen: Bool = false,
                previewPhase: CGFloat = 0.35) {
        self.explicitPalette = palette
        self.label = label
        self.shape = shape
        self.state = state
        self.typedCount = typedCount
        self.badge = badge
        self.accent = accent
        self.surfaceAlpha = surfaceAlpha
        self.frosted = frosted
        self.elevated = elevated
        self.transform = transform
        self.opacity = opacity
        self.borderEffect = borderEffect
        self.borderGlow = borderGlow
        self.borderCycleSeconds = borderCycleSeconds
        self.flashToken = flashToken
        self.previewFrozen = previewFrozen
        self.previewPhase = previewPhase
    }

    private var look: PillLook {
        PillLook(palette: palette, style: style, accent: accent, surfaceAlpha: surfaceAlpha)
    }

    /// The shape actually drawn (`.circle` degrades to `.pill` for multi-glyph).
    private var kind: Shape { PillLogic.resolvedShape(shape, label: label) }

    public var body: some View {
        let look = look
        content(look)
            .compositingGroup()
            .modifier(PillShadow(look: look, enabled: elevated && kind != .underline))
            .transformEffect(transform)
            .opacity(opacity)
    }

    private func labelView(_ look: PillLook) -> some View {
        var text = AttributedString()
        for part in look.labelParts(label, typedCount: typedCount, state: state) {
            var run = AttributedString(part.text)
            run.foregroundColor = part.color
            text.append(run)
        }
        return Text(text)
            .font(look.labelFont)
            .lineLimit(1)
            .fixedSize()
            .frame(height: look.labelBoxHeight)
            .padding(look.padding(kind))
    }

    /// Filled shapes: a scrim surface (+ optional Material frost) under the
    /// two-color label and a state-driven border. Underline: no surface and no
    /// border — an accent bar under the label. Either with an optional badge.
    private func content(_ look: PillLook) -> some View {
        labelView(look)
            .background { if look.labelAboveRim { edge(look) } }
            .background { if kind != .underline { surface(look) } }
            .overlay { if !look.labelAboveRim { edge(look) } }
            .overlay(alignment: .topTrailing) { badgeView(look) }
    }

    private func surface(_ look: PillLook) -> some View {
        let outline = look.outline(kind)
        return ZStack {
            if frosted { outline.fill(.ultraThinMaterial) }
            outline.fill(look.surface(state))
            if let wash = look.wash(state) { outline.fill(wash) }
        }
    }

    /// The border, or the underline's bar. With an effect set (and not a miss)
    /// the animated rim REPLACES either — it already glows, so the idle hairline
    /// and the matched glow would only double it.
    @ViewBuilder
    private func edge(_ look: PillLook) -> some View {
        let rim = PillLogic.showsEffectRim(hasEffect: borderEffect != nil, state: state)
        if kind == .underline {
            ZStack(alignment: .bottom) {
                Color.clear
                if rim {
                    // The underline has no closed surface to stroke, so it
                    // borrows the rim engine as a glowing bar.
                    effectRim(look, in: HBarShape())
                        .frame(height: PillLook.rimBarHeight)
                } else {
                    Rectangle().fill(look.bar(state)).frame(height: PillLook.barHeight)
                }
            }
            .padding(.horizontal, PillLook.barInset)
        } else if rim {
            effectRim(look, in: look.outline(kind))
        } else {
            let border = look.border(state)
            look.outline(kind).stroke(border.color, lineWidth: border.width)
                .shadow(color: border.glow?.color ?? .clear, radius: border.glow?.radius ?? 0)
        }
    }

    /// The animated neon/effect rim stroked along `shape`, built on the
    /// SwiftUI-native `AnimatedBorderView` (#17d). Fixed-width (no breathing) on a
    /// tight pill: the liveliness is the colour cycle + bloom, not a fattening
    /// stroke.
    private func effectRim<SH: SwiftUI.Shape>(_ look: PillLook, in shape: SH) -> some View {
        var rim = AnimatedBorderView(palette: palette,
                                     effect: borderEffect,
                                     in: shape,
                                     lineWidth: look.rimWidth,
                                     breathTo: look.rimWidth,
                                     cycleSeconds: borderCycleSeconds,
                                     glow: borderGlow,
                                     flashToken: flashToken,
                                     previewFrozen: previewFrozen,
                                     previewPhase: previewPhase)
        rim.paint = look.rimPaint
        // A window cuts a `Canvas` at its frame, so the rim's canvas grows by what of
        // the line lies outside the pill. By whole points: SwiftUI rounds a view's place
        // to whole pixels, and the line has to stay where `rimInset` puts it.
        let room = look.rimRoom
        rim.inset = look.rimInset + room
        return rim.padding(-room)
    }

    @ViewBuilder
    private func badgeView(_ look: PillLook) -> some View {
        if let badge {
            look.badge(badge)
                .padding(.horizontal, PillLook.badgePadding.width)
                .padding(.vertical, PillLook.badgePadding.height)
                .offset(look.badgeOffset)
        }
    }
}

// MARK: - Themed drop shadow (Elevation.dp2 token)

private struct PillShadow: ViewModifier {
    let look: PillLook
    let enabled: Bool
    @ViewBuilder
    func body(content: Content) -> some View {
        if enabled {
            let s = look.shadow
            content.shadow(color: s.color, radius: s.radius, x: 0, y: s.y)
        } else {
            content
        }
    }
}

// MARK: - Underline bar shape: a flat horizontal line (stroked = a glowing bar)

/// A single horizontal line across the vertical centre. Stroked by
/// `AnimatedBorderView` it reads as a bar — the underline shape's effect rim,
/// reusing the neon engine instead of a bespoke fill path.
struct HBarShape: SwiftUI.Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.midY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        return p
    }
}

// MARK: - Tag shape: rounded rect + left-pointing triangle (one path)

struct TagShape: SwiftUI.Shape {
    var radius: CGFloat = 10
    var notch: CGFloat = 6        // how far the point pokes left of the body
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let body = CGRect(x: rect.minX + notch, y: rect.minY,
                          width: max(0, rect.width - notch), height: rect.height)
        p.addRoundedRect(in: body, cornerSize: CGSize(width: radius, height: radius))
        var tri = Path()
        // The body's direction: against it, the point cuts a hole in a pill under it.
        tri.move(to: CGPoint(x: body.minX, y: rect.midY + 4))
        tri.addLine(to: CGPoint(x: rect.minX, y: rect.midY))
        tri.addLine(to: CGPoint(x: body.minX, y: rect.midY - 4))
        tri.closeSubpath()
        p.addPath(tri)
        return p
    }
}
