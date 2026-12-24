// ThemeKitUI — SwiftUI-native ink-splatter decal bridge
// (`rollSplatter` → `alpha(now:)` → SwiftUI Canvas + Catmull-Rom Path).
//
// GENERAL by design: colours, the stamp `center`/`size` (bounds-relative
// closures), `seed`, `duration` and loop cadence are inputs — an app stamps a
// splat wherever a shot lands (wand decal). prism passes its showcase data and
// gets the same pixels. `frozen` (a `FrozenFrame`) holds one frame;
// when frozen without an explicit `seed` a stable default keeps it deterministic
// (prism's old fixed-seed capture).
//
// Live mode: a `TimelineView` on a `SplatterClock` drives the Canvas, and draws only
// when the splat changes: nothing is drawn while it holds, or once it is gone. The
// splat is a PURE derivation of `now` — the cadence index (`floor(now/loopPeriod)`)
// picks a deterministic per-cadence seed (`loopSeed`), so a new splat rolls each
// cadence and is stable within it, with NO state mutation during render (the
// f(now)/replayable contract). Frozen mode: no TimelineView — one static Canvas
// frame with the stable seed, at the frozen clock value.

import SwiftUI
import Effects

public struct InkSplatterView: View {
    /// Birth time — only ever READ, so the one-shot and loop branches are
    /// birth-anchored (mirrors ParticleBurstView).
    @State private var start = Date()
    public var colors: [UInt32]
    /// Where the splat stamps, from the view's bounds. Default = centre.
    public var center: (CGRect) -> CGPoint
    /// The splat extent in points, from the view's bounds. Default = 0.78·min side.
    public var size: (CGRect) -> Double
    /// Which splat is rolled: the same seed gives the same splat, live or frozen.
    /// With `loopPeriod`, each period rolls a splat of its own from it.
    ///
    /// nil = a fixed seed, so every one-shot splat looks the same. For a splat that
    /// differs each time, pass a new random seed per trigger and keep it while the
    /// splat shows: the view rolls the splat again each time it draws.
    public var seed: UInt64?
    public var duration: TimeInterval
    /// nil = stamp ONCE; non-nil = re-stamp every `loopPeriod` seconds.
    public var loopPeriod: Double?
    /// nil = live; non-nil = hold that ONE frame. A fraction is a share of `duration`.
    public var frozen: FrozenFrame?

    /// Stable seed used when a frozen view was given no explicit `seed`, so a
    /// capture is always deterministic (matches prism's old fixed-seed freeze).
    public static let frozenSeedDefault: UInt64 = 0xC0FFEE

    public init(colors: [UInt32],
                seed: UInt64? = nil,
                duration: TimeInterval = 1.4,
                loopPeriod: Double? = nil,
                frozen: FrozenFrame? = nil,
                center: @escaping (CGRect) -> CGPoint = { CGPoint(x: $0.midX, y: $0.midY) },
                size: @escaping (CGRect) -> Double = { Double(min($0.width, $0.height)) * 0.78 }) {
        self.colors = colors
        self.seed = seed
        self.duration = duration
        self.loopPeriod = loopPeriod
        self.frozen = frozen
        self.center = center
        self.size = size
    }


    /// Reduce Motion rests the effect on a still frame instead of running the
    /// clock — the same substitution `AnimatedBorderView` makes for its rim.
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The frame to hold, if any. An explicit `frozen:` still wins: an app that
    /// asked for a specific frame gets it, and Reduce Motion only supplies one
    /// when the caller supplied none.
    private var stillFrame: FrozenFrame? {
        frozen ?? (reduceMotion ? ReduceMotionStill.burst : nil)
    }

    public var body: some View {
        if let f = stillFrame {
            Canvas { ctx, size in
                let bounds = CGRect(origin: .zero, size: size)
                let c = center(bounds)
                let sz = self.size(bounds)
                let shape = rollSplatter(at: c, size: sz, colors: colors,
                                         seed: seed ?? InkSplatterView.frozenSeedDefault,
                                         now: 0, duration: duration)
                let frozenNow = f.clock(run: duration)
                drawSplat(shape, now: frozenNow, into: &ctx)
            }
        } else {
            // Live mode — the stamp is a PURE derivation of the clock's date (no @State
            // write during render — that's forbidden in SwiftUI). Each cadence rolls a
            // deterministic, replayable splat from a per-cadence seed; the index changes
            // per cadence so the shape varies, but it never re-rolls (and never flickers)
            // within a frame.
            let clock = SplatterClock(start: start, duration: duration, loopPeriod: loopPeriod)
            TimelineView(clock) { timeline in
                Canvas { ctx, size in
                    // Both branches are birth-anchored, so `now` and the landing are
                    // small in-range values.
                    let now = timeline.date.timeIntervalSince(start)
                    let cadence = clock.cadence(at: now)
                    let bounds = CGRect(origin: .zero, size: size)
                    let shape = rollSplatter(at: center(bounds), size: self.size(bounds), colors: colors,
                                             seed: loopSeed(seed, period: cadence.index),
                                             now: cadence.landed,
                                             duration: duration)
                    // alpha(now:) measures `now - landed`, so the fade is correct.
                    drawSplat(shape, now: now, into: &ctx)
                }
            }
        }
    }

    /// Paint one `SplatterShape` at wall-clock `now` into `ctx`.
    private func drawSplat(_ shape: SplatterShape, now: Double,
                           into ctx: inout GraphicsContext) {
        let a = max(0, min(1, shape.alpha(now: now)))
        guard a > 0 else { return }
        for unit in shape.units {
            // Rim: ink blended 45 % toward black (manual lerp matching AppKit ref
            // `NSColor.black.blended(withFraction: 0.45, of: ink)` — no AppKit).
            let inkR = Double((unit.color >> 16) & 0xFF) / 255
            let inkG = Double((unit.color >> 8)  & 0xFF) / 255
            let inkB = Double( unit.color        & 0xFF) / 255
            let rimColor = Color(.sRGB, red: inkR * 0.45, green: inkG * 0.45, blue: inkB * 0.45,
                                 opacity: 0.78 * a)
            ctx.fill(catmullRom(unit.rim), with: .color(rimColor))
            let inkColor = Color(.sRGB, red: inkR, green: inkG, blue: inkB, opacity: 0.96 * a)
            ctx.fill(catmullRom(unit.body), with: .color(inkColor))
            let dropColor = Color(.sRGB, red: inkR, green: inkG, blue: inkB, opacity: 0.88 * a)
            for speck in unit.droplets {
                ctx.fill(catmullRom(speck), with: .color(dropColor))
            }
        }
    }

    /// Build a closed, smooth `SwiftUI.Path` through `v` using Catmull-Rom →
    /// cubic-bézier (1/6 tension) — the same smoothing as the AppKit reference.
    private func catmullRom(_ v: [(x: Double, y: Double)]) -> Path {
        var p = Path(); let n = v.count; guard n > 1 else { return p }
        func cg(_ q: (x: Double, y: Double)) -> CGPoint { CGPoint(x: q.x, y: q.y) }
        p.move(to: cg(v[0]))
        for i in 0..<n {
            let p0 = v[(i-1+n)%n], p1 = v[i], p2 = v[(i+1)%n], p3 = v[(i+2)%n]
            let c1 = CGPoint(x: p1.x + (p2.x - p0.x)/6, y: p1.y + (p2.y - p0.y)/6)
            let c2 = CGPoint(x: p2.x - (p3.x - p1.x)/6, y: p2.y - (p3.y - p1.y)/6)
            p.addCurve(to: cg(p2), control1: c1, control2: c2)
        }
        p.closeSubpath(); return p
    }
}

/// The dates on which a live splat has to be drawn: when it lands, for every frame of its
/// fade, and once when it is gone. Between them nothing on it moves (`SplatterShape.alpha`).
struct SplatterClock: TimelineSchedule {
    let start: Date
    let duration: TimeInterval
    let loopPeriod: Double?

    /// The step of `TimelineView(.animation)`: 120 frames a second, also on a screen that
    /// refreshes 165 times (measured on macOS 26, 2026-12-24).
    private static let frame = 1.0 / 120

    /// The cadence that is running `now` seconds after `start`, counted from 0, and the
    /// second its splat landed.
    func cadence(at now: Double) -> (index: UInt64, landed: Double) {
        guard let loopPeriod, loopPeriod > 0 else { return (0, 0) }
        let index = UInt64(max(0, floor(now / loopPeriod)))
        return (index, Double(index) * loopPeriod)
    }

    /// Ends on `.distantFuture`: a schedule that runs out of dates with the fade holds most
    /// of a core from then on, and its last picture never shows (measured on macOS 26,
    /// 2026-12-24).
    func entries(from startDate: Date, mode: Mode) -> UnfoldFirstSequence<Date> {
        sequence(first: startDate) { date in
            guard date < .distantFuture else { return nil }
            return min(start.addingTimeInterval(next(after: date.timeIntervalSince(start))), .distantFuture)
        }
    }

    private func next(after now: Double) -> Double {
        let landed = cadence(at: now).landed, age = now - landed
        let landsAgain = loopPeriod.map { $0 > 0 ? landed + $0 : .infinity } ?? .infinity
        let change = if age < SplatterShape.holdFraction * duration {
            min(landed + SplatterShape.holdFraction * duration, landsAgain)
        } else if age < duration {
            now
        } else {
            landsAgain
        }
        // Never closer than a frame. That also corrects a `Date` that was rounded to just
        // before the change: the one after it draws the new picture.
        return max(change, now + Self.frame)
    }
}
