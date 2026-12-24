import SwiftUI
import Palette
import PaletteKit
import ThemeKitUI
import Effects   // borderEffectFor, EffectSpec — the #17k effect-border row

/// prism showcase for `ThemedPill` (display / indicator). Named `MockThemedPill`
/// to avoid colliding with the perch app-specimen `MockPerchOverlay`
/// (PerchShowcase.swift), which rebuilds the whole overlay scene from this widget.
/// prism imports `ThemeKitUI` only — never an app's View, so there's no drift.
struct MockThemedPill: View {
    let p: ResolvedPalette
    let themeName: String

    private let shapes: [(ThemedPillView.Shape, String)] = [
        (.pill, "pill"), (.square, "square"), (.circle, "circle"),
        (.underline, "underline"), (.tag, "tag"),
    ]
    private let states: [(ThemedPillView.State, String)] = [
        (.idle, "idle"), (.matched, "matched"), (.miss, "miss"),
    ]

    private func cap(_ s: String) -> some View {
        Text(s).font(sysFont(8, design: .monospaced))
            .foregroundColor(Color(nsColor: p.tertiary))
            .frame(width: 64, alignment: .leading)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(states, id: \.1) { state, sname in
                HStack(spacing: 10) {
                    cap(sname)
                    ForEach(shapes, id: \.1) { shape, _ in
                        ThemedPillView(palette: p,
                                       label: shape == .circle ? "G" : "GH",
                                       shape: shape, state: state, typedCount: 1)
                    }
                }
            }
            // two-color typed-prefix progression (pill, idle)
            HStack(spacing: 10) {
                cap("typed 0→3")
                ForEach(0..<4, id: \.self) { n in
                    ThemedPillView(palette: p, label: "ABC",
                                   shape: .pill, state: .idle, typedCount: n)
                }
            }
            HStack(spacing: 10) {
                cap("frost/badge")
                ThemedPillView(palette: p, label: "F", shape: .pill,
                               surfaceAlpha: 0.3, frosted: true)
                ThemedPillView(palette: p, label: "GH", shape: .pill,
                               state: .matched, badge: "⌘")
                ThemedPillView(palette: p, label: "GH", shape: .tag, badge: "⌥")
            }
            // effect border (#17k) — the animated neon rim on every shape (incl.
            // the neon underline bar); `.neon` fallback so non-animatable themes
            // still show it. Lights live; rests to the static border on master-off.
            HStack(spacing: 10) {
                cap("effect")
                ForEach(shapes, id: \.1) { shape, _ in
                    ThemedPillView(palette: p,
                                   label: shape == .circle ? "G" : "GH",
                                   shape: shape, state: .idle, typedCount: 1,
                                   borderEffect: borderEffectFor(themeName) ?? .neon)
                }
            }
        }
        .padding(10)
    }
}

/// prism showcase for `ThemedPillCanvas`: 200 pills in one canvas over a striped
/// backdrop, with one blur cut to the outline of all of them behind it.
struct MockThemedPillCanvas: View, ShowcaseBench {
    let p: ResolvedPalette
    let themeName: String

    private static let columns = 16
    private static let step = CGSize(width: 44, height: 30)

    /// Two-letter labels, as a hint overlay has. The first row is matched and half
    /// typed, the second carries effect rims, and one pill each shows a miss, a
    /// badge and a transform.
    private var pills: [ThemedPillCanvasView.Pill] {
        let letters = Array("ASDFGHJKLQWERTYUIOP")
        return (0..<200).map { i in
            let row = i / Self.columns
            var pill = ThemedPillCanvasView.Pill(
                label: String([letters[i / letters.count], letters[i % letters.count]]),
                position: CGPoint(x: (CGFloat(i % Self.columns) + 0.5) * Self.step.width,
                                  y: (CGFloat(row) + 0.5) * Self.step.height),
                anchor: .center)
            switch row {
            case 0: pill.state = .matched; pill.typedCount = 1
            case 1: pill.borderEffect = borderEffectFor(themeName) ?? .neon
            default: break
            }
            switch i {
            case 40: pill.state = .miss; pill.typedCount = 1
            case 43: pill.badge = "⌘"
            case 46: pill.transform = CGAffineTransform(scaleX: 1.4, y: 1.4); pill.opacity = 0.5
            default: break
            }
            return pill
        }
    }

    /// The baseline pill of perch's `docs/capabilities.md`, §3.
    private var perchStyle: PillStyle {
        var style = PillStyle(fontSize: 15)
        style.padding = EdgeInsets(top: 9, leading: 12, bottom: 9, trailing: 12)
        style.fitsFontBox = true
        style.cornerRadius = 10
        style.missAlpha = 0.55
        style.badgeOffset = .zero
        style.badgeFont = .system(size: 10, weight: .semibold)
        style.matchedGlow.radius = 3.5
        style.signalAlpha = 0.95
        style.idleBarAlpha = 0.55
        style.rimInset = 0
        style.rimGlow = .init(radius: 3, alpha: 0.7)
        return style
    }

    /// One pill for each part of the look.
    private var statePills: [ThemedPillCanvasView.Pill] {
        var pills = (0..<5).map { i in
            ThemedPillCanvasView.Pill(label: "SD", position: CGPoint(x: 60 + CGFloat(i) * 110, y: 30), anchor: .center)
        }
        pills[1].state = .matched; pills[1].typedCount = 1
        pills[2].state = .miss; pills[2].typedCount = 1
        pills[3].badge = "⌘K"
        pills[4].borderEffect = borderEffectFor(themeName) ?? .neon
        return pills
    }

    private var stripes: some View {
        Canvas { ctx, size in
            for x in stride(from: 0, to: size.width, by: 12) {
                ctx.fill(Path(CGRect(x: x, y: 0, width: 6, height: size.height)),
                         with: .color(Color(nsColor: p.foreground).opacity(0.6)))
            }
        }
        .background(Color(nsColor: p.background ?? .windowBackgroundColor))
    }

    private func field(shape: ThemedPillView.Shape, style: PillStyle, pills: [ThemedPillCanvasView.Pill],
                       elevated: Bool = true, height: CGFloat) -> some View {
        let outline = ThemedPillCanvasView.outline(of: pills, shape: shape, style: style, palette: p)
        return ZStack {
            stripes
            Rectangle().fill(.ultraThinMaterial).clipShape(outline)
            ThemedPillCanvasView(palette: p, pills: pills, shape: shape, style: style, surfaceAlpha: 0.3,
                                 elevated: elevated)
        }
        .frame(width: CGFloat(Self.columns) * Self.step.width, height: height)
    }

    var body: some View {
        let rows = (200 + Self.columns - 1) / Self.columns
        VStack(alignment: .leading, spacing: 14) {
            cell("200 pills, one canvas, one blur cut to outline(of:)") {
                field(shape: .pill, style: PillStyle(), pills: pills,
                      height: CGFloat(rows) * Self.step.height)
            }
            cell("PillStyle: fontSize 20, rimWidth 6 · tag") {
                field(shape: .tag, style: PillStyle(fontSize: 20, rimWidth: 6),
                      pills: ["AS", "DF", "GH", "JK"].enumerated().map { i, label in
                          .init(label: label, position: CGPoint(x: 60 + CGFloat(i) * 110, y: 30),
                                anchor: .center, typedCount: i,
                                borderEffect: i > 1 ? borderEffectFor(themeName) ?? .neon : nil)
                      }, height: 60)
            }
            // Each look with the same pills, to tell the glows, the rim's place, the
            // badge's font and the idle bar apart.
            ForEach([("the kit's look", PillStyle(fontSize: 15)), ("PillStyle with perch's values", perchStyle)],
                    id: \.0) { name, style in
                cell("\(name) · not elevated · idle, matched, miss, badge, effect rim") {
                    VStack(spacing: 0) {
                        ForEach([ThemedPillView.Shape.pill, .underline], id: \.self) { shape in
                            field(shape: shape, style: style, pills: statePills, elevated: false, height: 60)
                        }
                    }
                }
            }
        }
        .padding(10)
    }
}
