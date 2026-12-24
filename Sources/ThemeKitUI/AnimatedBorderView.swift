// ThemeKitUI — SwiftUI-native animated surface border (#17d).
//
// The family's ONE themed surface outline: a `Shape` stroked in the theme's
// `primary` (static, calm default), or — given an `EffectSpec` with effects ON —
// the LIVE rim: a glowing, breathing, colour-cycling neon / rainbow / chomp
// stroke. Every app outlines its signature surface (a panel, a full-screen
// overlay, a launcher, a ring around a window, a card); this is the ONE shared
// part (rule-of-three).
//
// SwiftUI-NATIVE (#17d). This REPLACES the #17a AppKit path — the AppKit
// `ThemeKit.ThemedBorder` (a 30 Hz `Timer` + two `CAShapeLayer`s) wrapped by the
// `NSViewRepresentable` bridge `ThemedBorderView`. Same remediation as #17h/#17c:
// the DRAW moves to a SwiftUI `Canvas` driven by `TimelineView(.animation)`, with
// the two-stop neon bloom rebuilt from Canvas `.shadow` filters — so `ThemeKitUI`
// keeps AppKit only at the 2 floors. The PURE engine (`Effects.resolveBorder` &
// friends) is unchanged and reused verbatim; this view is just its SwiftUI front.
// Design: docs/superpowers/specs/2026-06-29-17d-animated-border-design.md
//
// GENERAL by design (mirrors `ThemedBackdropView`): the stroked mask is any
// `Shape` (default a continuous rounded rect), so an r=8 launcher, an r=12
// panel, a square screen edge, and a circular ring all use the same part.
// Apps pass their corner radius / shape; prism shows the same pixels in every
// theme. Re-themes by reassigning `palette`.
//
// CLOCK: live = `TimelineView(.animation)` with a birth-relative reference-date
// `@State var start`, like `ParticleBurstView`. The `Canvas` closure is a PURE
// derivation of `now` — NO `@State` is written during render. The clock runs only
// while the rim moves: an effect that neither cycles its colour nor breathes
// (halo's default ring) gets ticks for the length of a flash and none between
// flashes. Static (no effect / master off), `previewFrozen`, and reduce-motion
// render a single static `Canvas` (no clock at all); reduce-motion rests on the
// effect's steady hue (phase 0) and shows no flash.

import SwiftUI
import AppKit
import PaletteKit
import Effects

/// Glow under the effect rim. `.none` = a flat stroke; `.bloom` = the two-stop
/// neon-tube halo scaled by the breathing width. The static `primary` border
/// stays flat under `.bloom` unless `glowsWithoutEffect` is set.
public enum AnimatedBorderGlow: Sendable { case none, bloom }

/// A themed surface border: a `Shape` stroked in `palette.primary` (static) or
/// lit by an `EffectSpec` as a glowing / breathing / cycling rim.
public struct AnimatedBorderView<S: Shape>: View {
    @Environment(\.sillPalette) private var ambientPalette
    private let explicitPalette: ResolvedPalette?
    /// Explicit argument > ambient `.sillTheme(_:)` > the process default.
    public var palette: ResolvedPalette { explicitPalette ?? ambientPalette ?? pal }
    /// The effect to animate, or `nil` for a static `primary` stroke. Resolve it
    /// from a theme name via `borderEffectFor(_:)` (Effects).
    public var effect: EffectSpec?
    /// Master switch: `false` rests to the static `primary` stroke even with an
    /// effect set (派手好き ON / 静か OFF) — the same flag a host passes to
    /// `ResolvedPalette.animated(forTheme:at:enabled:)` so the theme rests together.
    public var effectsEnabled: Bool
    /// The stroked mask. Default = a continuous rounded rect (r = 10).
    public var shape: S
    /// Resting / minimum stroke width.
    public var lineWidth: CGFloat
    /// Maximum breathing width. `nil` ⇒ `lineWidth × 2.5` (breathes); pass a value
    /// `== lineWidth` for a fixed-width stroke (no breathing, e.g. wand / perch).
    public var breathTo: CGFloat?
    /// Seconds for one full colour cycle (wand uses 4).
    public var cycleSeconds: Double
    /// Glow style for the effect rim. The static `primary` stroke takes it only
    /// with `glowsWithoutEffect`.
    public var glow: AnimatedBorderGlow
    /// Bump this to roll a focus / workspace-switch blink burst. The burst
    /// is rolled INTERNALLY from the effect's flash palette on the view's OWN clock,
    /// so its epoch matches the sample epoch (a host-supplied `FlashState` rolled in
    /// `CACurrentMediaTime` would mismatch the reference-date Timeline clock).
    /// A view BORN with a non-zero token rolls the burst at entrance — hosts set
    /// up config and flash in the same turn, so the first bump can predate the
    /// view. The entrance burst is anchored at ATTACH (not struct init), so a
    /// cold summon that spends longer than the burst before its first frame
    /// still shows it. A bump right after the view appeared, in the same turn,
    /// is an entrance burst too. `0` means "never flashed": no entrance blink.
    public var flashToken: Int
    /// Hold the live cycle at a FIXED phase WITHOUT a running clock — previews /
    /// screenshots (a moving border captures non-deterministically).
    public var previewFrozen: Bool
    /// The phase held when `previewFrozen` (a recognizable mid-cycle colour).
    public var previewPhase: CGFloat
    /// Whether a NON-`cycles` effect loops its colour through its own flash
    /// palette (`resolveBorder`'s `cycleColors`). `true` (the default) keeps the
    /// shipped continuously-cycling rim; `false` rests such an effect on its
    /// STEADY colour, for a host whose config makes colour cycling an explicit
    /// opt-in and lets a bare effect hold its hue.
    /// A `cycles` effect (rainbow) rotates regardless, exactly like the engine.
    /// A `var` outside the init — the API differ reads a changed init label set
    /// as a removal (the `GridPreview` rule), so the knob rides on a default.
    public var cyclesColors: Bool = true
    /// Whether `glow` also lights the static `primary` stroke — the one drawn
    /// with no effect, or with `effectsEnabled` off. `false` (the default) keeps
    /// that stroke flat; `true` is halo's `effect = "off"` with `glow = true`.
    /// The glow is drawn inside the view's own frame, so a host that wants it
    /// outside the line insets the line with `shape`, not with the frame.
    /// A `var` outside the init for the same reason as `cyclesColors`.
    public var glowsWithoutEffect: Bool = false
    /// What a pill sets on its rim.
    var paint = RimPaint()
    /// How far inside the frame the middle of the line runs, `nil` = half its width.
    /// Not a padding around the view: SwiftUI rounds a view's place to whole pixels.
    var inset: CGFloat?
    /// How many blinks a token bump rolls. A test rolls a long flash, because a
    /// loaded host can stall through a whole one of 5 (0.17 s).
    var flashBlinks = 5

    public init(palette: ResolvedPalette? = nil,
                effect: EffectSpec? = nil,
                effectsEnabled: Bool = true,
                in shape: S = RoundedRectangle(cornerRadius: 10, style: .continuous),
                lineWidth: CGFloat = 1.5,
                breathTo: CGFloat? = nil,
                cycleSeconds: Double = 5,
                glow: AnimatedBorderGlow = .bloom,
                flashToken: Int = 0,
                previewFrozen: Bool = false,
                previewPhase: CGFloat = 0.35) {
        self.explicitPalette = palette
        self.effect = effect
        self.effectsEnabled = effectsEnabled
        self.shape = shape
        self.lineWidth = lineWidth
        self.breathTo = breathTo
        self.cycleSeconds = cycleSeconds
        self.glow = glow
        self.flashToken = flashToken
        self.previewFrozen = previewFrozen
        self.previewPhase = previewPhase
        // A host may bump its token in the same turn it CREATES the view
        // (config and flash applied together), so the view can be BORN with
        // a non-zero token (t-e2bn). Pre-roll that entrance burst as the state's
        // INITIAL value at epoch 0 — an `onChange(initial:)` roll at attach is
        // dropped (measured: the `@State` write lands before storage installs).
        // Epoch 0 is the CLOCK ORIGIN, which `onAppear` re-anchors to attach:
        // anchoring it at struct init expires the ~167 ms burst invisibly when
        // a cold summon spends longer than that between init and the first
        // composited frame (t-5hx8 — the old BorderFX was frame-counted and
        // immune). 0 is the "never flashed" rest state: no entrance blink.
        if flashToken != 0, let fx = effect, effectsEnabled, !fx.flash.isEmpty {
            _flash = State(initialValue: rollFlash(fx.flash, now: 0))
            _flashIsPlaying = State(initialValue: true)
        }
    }

    /// Birth time — READ only inside the render closure so the live clock is
    /// birth-relative (the reference-date epoch the flash roll also stamps in).
    @State private var start = Date()
    /// The pre-rolled focus/WS-switch blink, rolled on `flashToken` change.
    @State private var flash: FlashState?
    /// Whether the clock has to run for `flash`. Apart from `flash` itself, which
    /// outlives its burst: a re-attach replays the entrance burst from it.
    @State private var flashIsPlaying = false
    /// reduce-motion rests the rim on its steady hue (no running clock).
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The live effect rim runs only for an enabled effect, not frozen, not
    /// reduce-motion. Everything else is a single static frame.
    private var isLive: Bool {
        effect != nil && effectsEnabled && !previewFrozen && !reduceMotion
    }

    /// Whether a live rim changes from frame to frame with no flash playing: it
    /// breathes, or `resolveBorder` moves its colour. Has to agree with
    /// `resolveBorder` — an animation it misses here stands still on screen.
    var movesBetweenFlashes: Bool {
        guard let fx = effect else { return false }
        return maxBreath > lineWidth || fx.cycles || (cyclesColors && fx.flash.count > 1)
    }

    private var clockRuns: Bool { movesBetweenFlashes || flashIsPlaying }

    /// When the rolled burst is over, on the wall clock.
    private var flashEnd: Date? { flash.map { start.addingTimeInterval($0.endsAt()) } }

    /// The fattest breathing width — the upper bound `resolveBorder` breathes to
    /// (the lower bound is `lineWidth`).
    private var maxBreath: CGFloat { max(lineWidth, breathTo ?? lineWidth * 2.5) }

    public var body: some View {
        // Change-only — the ENTRANCE burst (born with a non-zero token) is
        // pre-rolled in `init` as the state's initial value.
        content
            .onAppear {
                // Re-anchor the clock at attach: a cold summon can spend longer
                // than the whole burst between struct init and the first
                // composited frame, silently expiring the epoch-0 entrance
                // pre-roll (t-5hx8). The cycle is phase-offset invariant, so
                // shifting `start` only moves the flash window. The hop is
                // load-bearing: `onAppear` fires synchronously INSIDE the
                // attach, where a direct `@State` write is dropped exactly like
                // the `onChange(initial:)` roll (measured in the CLT dry-run of
                // AnimatedBorderEntranceFlashTests) — the re-anchor must land
                // on the next main-actor turn, right where the first frame can
                // composite. A stale POST-birth burst (`startedAt > 0`) must
                // not ride the reset into a zombie replay on re-attach — drop
                // it; the entrance pre-roll at 0 replays, matching the
                // imperative old BorderFX summon flash. A burst rolled between
                // here and the hop is not stale: the host bumped its token in
                // the turn that attached the view. It becomes the entrance
                // burst, so bumping before or after the attach looks the same.
                let stale = flash
                Task { @MainActor in
                    start = Date()
                    if let f = flash, f.startedAt > 0 {
                        flash = f == stale ? nil : FlashState(seq: f.seq, startedAt: 0)
                    }
                    flashIsPlaying = flash != nil
                }
            }
            .onChange(of: flashToken) { rollFlashBurst() }
    }

    @ViewBuilder
    private var content: some View {
        if !isLive {
            // Only a frozen preview shows a flash here. Under reduce-motion the
            // clock stands at 0, the very instant an entrance burst starts, so
            // passing `flash` would hold its first blink forever.
            canvas(now: previewFrozen ? Double(previewPhase) * cycleSeconds : 0,
                   flash: previewFrozen ? flash : nil)
        } else {
            // Paused, not given a schedule that ends with the burst: once a
            // `TimelineView(.explicit(…))` runs out of dates, SwiftUI lays the
            // window out in a loop and holds a whole core without drawing
            // (measured on macOS 26, 2026-12-22).
            TimelineView(.animation(paused: !clockRuns)) { timeline in
                canvas(now: timeline.date.timeIntervalSince(start),
                       flash: clockRuns ? flash : nil)
                    // The frame past the burst ends it, so no timer has to
                    // agree with the clock. The value is the end itself, not a
                    // flag, so that a burst that is over by its first frame,
                    // right after another one, still changes it.
                    // `initial` ends a burst that ran out while no live frame
                    // was drawn: under reduce-motion, or with effects off.
                    .onChange(of: flashEnd.flatMap { $0 < timeline.date ? $0 : nil },
                              initial: true) { _, over in
                        if over != nil { flashIsPlaying = false }
                    }
            }
        }
    }

    private func canvas(now: Double, flash: FlashState?) -> some View {
        Canvas { ctx, size in
            paint(into: &ctx, size: size, now: now, flash: flash)
        }
    }

    /// Roll a fresh blink burst from the effect's flash palette, stamped on the
    /// view's own clock so the sample epoch matches.
    private func rollFlashBurst() {
        guard let fx = effect, effectsEnabled, !fx.flash.isEmpty else {
            flash = nil
            flashIsPlaying = false
            return
        }
        flash = rollFlash(fx.flash, now: Date().timeIntervalSince(start), count: flashBlinks)
        flashIsPlaying = true
    }

    // MARK: - Render (a pure f(now) — no @State write here)

    private func paint(into ctx: inout GraphicsContext, size: CGSize, now: Double,
                       flash: FlashState?) {
        let bounds = CGRect(origin: .zero, size: size)
        // Inset by half the RESTING width so the stroke sits flush inside the
        // surface edge without clipping (a fat breath's slight overflow is masked
        // by the bloom, or absent when breathing is off). Kept small so a
        // fixed-radius rounded-rect mask stays ~concentric with the surface.
        let inset = self.inset ?? lineWidth / 2
        let rect = bounds.insetBy(dx: inset, dy: inset)
        guard rect.width > 0, rect.height > 0 else { return }
        let path = shape.path(in: rect)

        let frame = resolveBorder(
            spec: effectsEnabled ? effect : nil,   // master off ⇒ static primary
            baseWidth: Double(lineWidth),
            minWidth: Double(lineWidth),
            maxWidth: Double(maxBreath),
            cycleSeconds: cycleSeconds,
            cycleColors: cyclesColors,
            now: now,
            flash: effectsEnabled ? flash : nil)

        strokeRim(path, frame: frame, glow: glow, paint: paint,
                  glowsWithoutEffect: glowsWithoutEffect, palette: palette, in: ctx)
    }
}

/// The parts of a rim's look that only a pill sets.
struct RimPaint: Equatable {
    /// The width that the bloom is sized for, `nil` = the stroke's own.
    var glowWidth: CGFloat?
    /// One glow in the place of the bloom's two.
    var glow: PillStyle.Glow?
    var alpha: Double = 1
}

/// Stroke one resolved frame of the rim along `path`: the drawing that
/// `AnimatedBorderView` and `ThemedPillCanvasView` share.
@MainActor
func strokeRim(_ path: Path, frame: BorderFrame, glow: AnimatedBorderGlow,
               paint: RimPaint = RimPaint(), glowsWithoutEffect: Bool = false,
               palette: ResolvedPalette, in ctx: GraphicsContext) {
    let hue = rimColor(frame.color, palette: palette), color = hue.opacity(paint.alpha)
    let w = CGFloat(frame.width)

    // The effect rim glows when `.bloom`; the static `primary` stroke (`.off`)
    // only when the host asked for that too. Two-stop neon tube + a crisp
    // centerline, both the stroke colour, scaled by the breathing width (the
    // retired AppKit AnimatedCardBorder look, rebuilt in Canvas).
    guard glow == .bloom, frame.color != .off || glowsWithoutEffect else {
        ctx.stroke(path, with: .color(color), lineWidth: w)
        return
    }
    if let own = paint.glow {
        var ctx = ctx
        ctx.addFilter(.shadow(color: own.color(of: hue), radius: max(0, own.radius)))
        ctx.stroke(path, with: .color(color), lineWidth: w)
        return
    }
    let g = paint.glowWidth ?? w
    // Wide soft wash (behind) + tight bright halo, each a stroke that casts
    // its own scoped shadow.
    ctx.drawLayer { layer in
        layer.addFilter(.shadow(color: color.opacity(0.45), radius: g * 4.8))
        layer.stroke(path, with: .color(color), lineWidth: w)
    }
    ctx.drawLayer { layer in
        layer.addFilter(.shadow(color: color.opacity(0.85), radius: g * 2.2))
        layer.stroke(path, with: .color(color), lineWidth: w)
    }
    // The crisp bright centerline on top (no shadow filter), free of glow
    // bleed — the AppKit strokeLayer's own sharp stroke.
    ctx.stroke(path, with: .color(color), lineWidth: w)
}

/// Materialize a resolved `BorderColor` into a SwiftUI `Color`. `.rainbowHue`
/// goes through the CALIBRATED `NSColor(hue:…)` space the apps use for
/// their own hues — pre-converting to sRGB would shift the rainbow's gamut
/// (`BorderColor`). `.off` is the palette-side fallback.
@MainActor
private func rimColor(_ bc: BorderColor, palette: ResolvedPalette) -> Color {
    switch bc {
    case .off:
        return Color(nsColor: palette.primary)
    case .rgb(let r, let g, let b):
        return Color(.sRGB, red: r, green: g, blue: b, opacity: 1)
    case .rainbowHue(let h):
        return Color(nsColor: NSColor(hue: h, saturation: 0.9, brightness: 1, alpha: 1))
    }
}

public extension View {
    /// Overlay an ``AnimatedBorderView`` rim on this view (DRY ergonomic for
    /// `.overlay(AnimatedBorderView(...))`).
    func animatedBorder<S: Shape>(
        _ palette: ResolvedPalette,
        effect: EffectSpec? = nil,
        effectsEnabled: Bool = true,
        in shape: S = RoundedRectangle(cornerRadius: 10, style: .continuous),
        lineWidth: CGFloat = 1.5,
        breathTo: CGFloat? = nil,
        cycleSeconds: Double = 5,
        glow: AnimatedBorderGlow = .bloom,
        flashToken: Int = 0,
        previewFrozen: Bool = false,
        previewPhase: CGFloat = 0.35
    ) -> some View {
        overlay(AnimatedBorderView(
            palette: palette, effect: effect, effectsEnabled: effectsEnabled,
            in: shape, lineWidth: lineWidth, breathTo: breathTo,
            cycleSeconds: cycleSeconds, glow: glow, flashToken: flashToken,
            previewFrozen: previewFrozen, previewPhase: previewPhase))
    }
}
