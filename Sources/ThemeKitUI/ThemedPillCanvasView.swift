// ThemeKitUI — hundreds of themed pills in one `Canvas` (t-rwkp).
//
// For an overlay that labels everything on screen, as perch's hints do.
// `ThemedPillView` is one view per pill: 200 of them cost a layout and a render
// pass each on every key press, and every animated rim runs a clock of its own.
// Here one `Canvas` draws them all and one clock drives every rim. The look is
// `PillLook`, the same as `ThemedPillView`'s.
//
// A pill here has no blur of its own. `outline(of:…)` gives the shape of all the
// surfaces as one path, for the app to cut a single blur to and put behind.

import Effects
import PaletteKit
import SwiftUI

/// Many non-interactive themed pills, each placed at a point of the view.
///
/// Later pills are drawn over earlier ones. The settings that are not on
/// ``Pill`` apply to all of them, and mean the same as on ``ThemedPillView``.
public struct ThemedPillCanvasView: View {

    /// One pill: where it is and what it says.
    public struct Pill: Equatable, Sendable {
        public var label: String
        /// The point of the view where `anchor` of the pill goes.
        public var position: CGPoint
        /// `.topLeading` puts the pill's corner at `position`, `.center` its middle.
        public var anchor: UnitPoint
        /// The first characters of the label that are already typed.
        public var typedCount: Int
        public var state: ThemedPillView.State
        public var badge: String?
        /// The animated rim in place of the idle or matched border. `nil` = none.
        public var borderEffect: EffectSpec?
        /// Motion, about the pill's centre. (``ThemedPillView`` applies its
        /// `transform` from the top-left corner.)
        public var transform: CGAffineTransform
        public var opacity: Double

        public init(label: String,
                    position: CGPoint,
                    anchor: UnitPoint = .topLeading,
                    typedCount: Int = 0,
                    state: ThemedPillView.State = .idle,
                    badge: String? = nil,
                    borderEffect: EffectSpec? = nil,
                    transform: CGAffineTransform = .identity,
                    opacity: Double = 1) {
            self.label = label
            self.position = position
            self.anchor = anchor
            self.typedCount = typedCount
            self.state = state
            self.badge = badge
            self.borderEffect = borderEffect
            self.transform = transform
            self.opacity = opacity
        }
    }

    @Environment(\.sillPalette) private var ambientPalette
    private let explicitPalette: ResolvedPalette?
    /// Explicit argument > ambient `.sillTheme(_:)` > the process default.
    public var palette: ResolvedPalette { explicitPalette ?? ambientPalette ?? pal }
    public var pills: [Pill]
    /// `.circle` is a circle for a one-character label, a `.pill` for the rest.
    public var shape: ThemedPillView.Shape
    public var style: PillStyle
    public var accent: Color?
    public var surfaceAlpha: Double?
    public var elevated: Bool
    public var borderGlow: AnimatedBorderGlow
    /// Seconds for one full colour cycle of the rims.
    public var borderCycleSeconds: Double
    /// `false` rests a rim on its effect's steady colour. An effect that is a
    /// cycle by itself (rainbow) turns regardless.
    public var cyclesColors: Bool
    /// Hold the rims at `previewPhase`, with no clock (screenshots).
    public var previewFrozen: Bool
    public var previewPhase: CGFloat

    @ViewState private var start = Date()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(palette: ResolvedPalette? = nil,
                pills: [Pill],
                shape: ThemedPillView.Shape = .pill,
                style: PillStyle = PillStyle(),
                accent: Color? = nil,
                surfaceAlpha: Double? = nil,
                elevated: Bool = true,
                borderGlow: AnimatedBorderGlow = .bloom,
                borderCycleSeconds: Double = 5,
                cyclesColors: Bool = true,
                previewFrozen: Bool = false,
                previewPhase: CGFloat = 0.35) {
        self.explicitPalette = palette
        self.pills = pills
        self.shape = shape
        self.style = style
        self.accent = accent
        self.surfaceAlpha = surfaceAlpha
        self.elevated = elevated
        self.borderGlow = borderGlow
        self.borderCycleSeconds = borderCycleSeconds
        self.cyclesColors = cyclesColors
        self.previewFrozen = previewFrozen
        self.previewPhase = previewPhase
    }

    /// The pills as they stand, without their motion and their colours.
    private struct Picture: Hashable {
        let pills: [Pill], isMoving: Bool, shape: ThemedPillView.Shape, style: PillStyle

        init(_ view: ThemedPillCanvasView) {
            pills = view.pills.map { pill in
                var pill = pill
                pill.transform = .identity
                pill.opacity = 1
                return pill
            }
            isMoving = view.pills.contains { !$0.transform.isIdentity || $0.opacity < 1 }
            shape = view.shape
            style = view.style
        }

        func hash(into hasher: inout Hasher) { hasher.combine(pills.count) }
    }

    /// Each picture gets a view of its own, and with it a new layer. In a VM whose
    /// window server was at 100% CPU, the layer of a `Canvas` kept the old pills when
    /// they changed, and drawing into it again did not help (measured with perch on
    /// macOS 26.5, 2026-12-24). Pills in motion stay in one layer: a frame that is lost
    /// is followed by another, and at rest they are a new picture.
    public var body: some View {
        // The stack holds the transition in. Without it the transition is this view's
        // own too: a host's `if` takes the canvas away at once, whatever animation or
        // transition the host sets on it.
        ZStack {
            canvas
                // Or an app's `withAnimation` fades from one picture to the next. Before
                // `id`: after it, the transition does not reach the view that is replaced.
                .transition(.identity)
                .id(Picture(self))
        }
    }

    @ViewBuilder
    private var canvas: some View {
        if isLive {
            TimelineView(.animation) { timeline in
                Canvas { ctx, _ in
                    paint(into: ctx, now: timeline.date.timeIntervalSince(start))
                }
            }
        } else {
            Canvas { ctx, _ in
                paint(into: ctx, now: previewFrozen ? Double(previewPhase) * borderCycleSeconds : 0)
            }
        }
    }

    private var isLive: Bool {
        !previewFrozen && !reduceMotion && Self.hasMovingRim(pills, cyclesColors: cyclesColors)
    }

    /// Whether a rim on screen changes with time. Without one there is no clock,
    /// and the canvas draws only when its input changes.
    static func hasMovingRim(_ pills: [Pill], cyclesColors: Bool) -> Bool {
        pills.contains { pill in
            guard let effect = pill.borderEffect, pill.opacity > 0,
                  PillLogic.showsEffectRim(hasEffect: true, state: pill.state) else { return false }
            return effect.cycles || (cyclesColors && !effect.flash.isEmpty)
        }
    }

    // MARK: - Geometry, without drawing

    /// Where `pill` is drawn before its `transform`: to keep one inside an edge,
    /// or to start a particle burst from its centre.
    public static func frame(of pill: Pill,
                             shape: ThemedPillView.Shape = .pill,
                             style: PillStyle = PillStyle(),
                             palette: ResolvedPalette) -> CGRect {
        frame(of: pill, kind: PillLogic.resolvedShape(shape, label: pill.label),
              look: PillLook(palette: palette, style: style, accent: nil, surfaceAlpha: nil))
    }

    /// The outline of every pill's surface as one path, `transform` included: what
    /// a blur behind the pills is cut to. A pill at opacity 0 is left out, and so
    /// is an `.underline`, which has no surface.
    public static func outline(of pills: [Pill],
                               shape: ThemedPillView.Shape = .pill,
                               style: PillStyle = PillStyle(),
                               palette: ResolvedPalette) -> Path {
        var all = Path()
        guard shape != .underline else { return all }
        let look = PillLook(palette: palette, style: style, accent: nil, surfaceAlpha: nil)
        for pill in pills where pill.opacity > 0 {
            let kind = PillLogic.resolvedShape(shape, label: pill.label)
            let frame = frame(of: pill, kind: kind, look: look)
            all.addPath(look.outline(kind).path(in: frame),
                        transform: motion(of: pill, about: frame))
        }
        return all
    }

    private static func frame(of pill: Pill, kind: ThemedPillView.Shape, look: PillLook) -> CGRect {
        let size = look.size(of: pill.label, kind: kind)
        return CGRect(x: pill.position.x - pill.anchor.x * size.width,
                      y: pill.position.y - pill.anchor.y * size.height,
                      width: size.width, height: size.height)
    }

    private static func motion(of pill: Pill, about frame: CGRect) -> CGAffineTransform {
        guard !pill.transform.isIdentity else { return .identity }
        return CGAffineTransform(translationX: -frame.midX, y: -frame.midY)
            .concatenating(pill.transform)
            .concatenating(CGAffineTransform(translationX: frame.midX, y: frame.midY))
    }

    // MARK: - Drawing (a pure f(now) — no @ViewState write here)

    private func paint(into ctx: GraphicsContext, now: Double) {
        let look = PillLook(palette: palette, style: style, accent: accent, surfaceAlpha: surfaceAlpha)
        for pill in pills where pill.opacity > 0 {
            let kind = PillLogic.resolvedShape(shape, label: pill.label)
            let frame = Self.frame(of: pill, kind: kind, look: look)
            var ctx = ctx
            ctx.concatenate(Self.motion(of: pill, about: frame))
            ctx.opacity *= pill.opacity
            let shadowed = elevated && kind != .underline
            if shadowed {
                let s = look.shadow
                ctx.addFilter(.shadow(color: s.color, radius: s.radius, x: 0, y: s.y))
            }
            // The shadow and the opacity are the whole pill's, not each part's.
            if shadowed || pill.opacity < 1 {
                ctx.drawLayer { draw(pill, kind: kind, frame: frame, look: look, now: now, in: $0) }
            } else {
                draw(pill, kind: kind, frame: frame, look: look, now: now, in: ctx)
            }
        }
    }

    private func draw(_ pill: Pill, kind: ThemedPillView.Shape, frame: CGRect,
                      look: PillLook, now: Double, in ctx: GraphicsContext) {
        if kind != .underline {
            let outline = look.outline(kind).path(in: frame)
            ctx.fill(outline, with: .color(look.surface(pill.state)))
            if let wash = look.wash(pill.state) { ctx.fill(outline, with: .color(wash)) }
        }
        if look.labelAboveRim {
            drawEdge(pill, kind: kind, frame: frame, look: look, now: now, in: ctx)
        }
        drawLabel(pill, kind: kind, frame: frame, look: look, in: ctx)
        if !look.labelAboveRim {
            drawEdge(pill, kind: kind, frame: frame, look: look, now: now, in: ctx)
        }
        if let badge = pill.badge {
            let pad = PillLook.badgePadding, offset = look.badgeOffset
            ctx.draw(PillLook.resolved(badge, font: look.badgeFont, color: look.badgeColor, in: ctx),
                     at: CGPoint(x: frame.maxX - pad.width + offset.width,
                                 y: frame.minY + pad.height + offset.height),
                     anchor: .topTrailing)
        }
    }

    /// Each colour of the label is a text of its own, because one text in two
    /// colours takes five times as long to resolve as one in a single colour: 8.2 ms
    /// against 1.6 ms for 200 labels (measured 2026-12-22).
    private func drawLabel(_ pill: Pill, kind: ThemedPillView.Shape, frame: CGRect,
                           look: PillLook, in ctx: GraphicsContext) {
        let pad = look.padding(kind)
        let middle = (frame.minY + pad.top + frame.maxY - pad.bottom) / 2
        let parts = look.labelParts(pill.label, typedCount: pill.typedCount, state: pill.state)
        for (i, part) in parts.enumerated() {
            // The second part starts where the whole label puts it, kerning included.
            let dx = i == 0 ? 0 : look.textWidth(pill.label) - look.textWidth(part.text)
            ctx.draw(PillLook.resolved(part.text, font: look.labelFont, color: part.color, in: ctx),
                     at: CGPoint(x: frame.minX + pad.leading + dx, y: middle),
                     anchor: .leading)
        }
    }

    private func drawEdge(_ pill: Pill, kind: ThemedPillView.Shape, frame: CGRect,
                          look: PillLook, now: Double, in ctx: GraphicsContext) {
        if PillLogic.showsEffectRim(hasEffect: pill.borderEffect != nil, state: pill.state) {
            let isBar = kind == .underline
            let rect = (isBar ? barFrame(frame, height: PillLook.rimBarHeight) : frame)
                .insetBy(dx: look.rimInset, dy: look.rimInset)
            guard rect.width > 0, rect.height > 0 else { return }
            let path = isBar ? HBarShape().path(in: rect) : look.outline(kind).path(in: rect)
            let width = Double(look.rimWidth)
            let rim = resolveBorder(spec: pill.borderEffect, baseWidth: width,
                                    minWidth: nil, maxWidth: nil,
                                    cycleSeconds: borderCycleSeconds, cycleColors: cyclesColors,
                                    now: now, flash: nil)
            strokeRim(path, frame: rim, glow: borderGlow, paint: look.rimPaint,
                      palette: palette, in: ctx)
        } else if kind == .underline {
            ctx.fill(Path(barFrame(frame, height: PillLook.barHeight)),
                     with: .color(look.bar(pill.state)))
        } else {
            let border = look.border(pill.state)
            let outline = look.outline(kind).path(in: frame)
            var ctx = ctx
            if let glow = border.glow {
                ctx.addFilter(.shadow(color: glow.color, radius: glow.radius))
            }
            ctx.stroke(outline, with: .color(border.color), lineWidth: border.width)
        }
    }

    private func barFrame(_ frame: CGRect, height: CGFloat) -> CGRect {
        CGRect(x: frame.minX + PillLook.barInset, y: frame.maxY - height,
               width: frame.width - PillLook.barInset * 2, height: height)
    }
}
