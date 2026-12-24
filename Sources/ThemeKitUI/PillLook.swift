// ThemeKitUI — the look of one pill (t-rwkp).
//
// Two views draw a pill: `ThemedPillView`, one SwiftUI view per pill, and
// `ThemedPillCanvasView`, hundreds of pills in one `Canvas`. Every size, colour
// and stroke they share is here, so that a change reaches both; each view keeps
// only how it puts them on screen. `ThemedPillCanvasTests` compares their pixels.

import AppKit
import Effects
import PaletteKit
import SwiftUI

/// The parts of a pill's look that an app can set, for ``ThemedPillView`` and
/// ``ThemedPillCanvasView`` alike. The shadow is not here: both views have
/// `elevated`.
public struct PillStyle: Equatable, Sendable {
    /// Point size of the label. `nil` = the theme's body size.
    public var fontSize: CGFloat?
    /// Width of the animated effect rim. The static borders keep their own
    /// widths. A rim wider than the standard 1.5 pt grows as much outward as
    /// inward, under the label, and its glow stays as large as at 1.5 pt.
    public var rimWidth: CGFloat

    // Not in the init: the API differ reads a changed init label set as a removal.

    /// Space around the label. `nil` = the shape's own: 10 pt at the sides and 4 pt
    /// above and below, or 4 and 2 pt for an `.underline`. The point of a `.tag`
    /// takes the first 6 pt of the leading side.
    public var padding: EdgeInsets?
    /// Makes the pill as tall as the font's bounding box, which holds the tallest
    /// glyph of the font, with the label in the middle. `false` = as tall as the
    /// label's line. `padding` is added to either.
    public var fitsFontBox = false
    /// Corner radius of a `.pill` and of the body of a `.tag`. `nil` = a capsule,
    /// and 10 pt.
    public var cornerRadius: CGFloat?
    /// Opacity of the error colour that fills the pill on a miss, in place of the
    /// surface. `nil` = the surface, with a 20% wash of the error colour over it.
    public var missAlpha: Double?
    /// Moves the badge from its place inside the top-right corner, 3 pt from the
    /// side and 1 pt from the top. The default makes it poke out of the corner.
    public var badgeOffset = CGSize(width: 4, height: -4)
    /// Font of the badge. `nil` = the theme's font at its caption size, in semibold.
    public var badgeFont: Font?
    /// The glow of the border of a matched pill.
    public var matchedGlow = Glow(radius: 7, alpha: 0.5)
    /// Opacity of what calls for the eye: the border of a match and of a miss, the
    /// effect rim, and the badge.
    public var signalAlpha: Double = 1
    /// Opacity of the bar of an idle `.underline`. On a match and on a miss it is 1.
    public var idleBarAlpha: Double = 1
    /// How far inside the pill's outline the middle of the effect rim runs, 0 = on the
    /// outline, as the static borders. `nil` = half the rim's width, and 0.75 pt at
    /// most.
    public var rimInset: CGFloat?
    /// The glow of the effect rim. `nil` = the two-stop bloom of
    /// ``AnimatedBorderView``. The views' `borderGlow: .none` turns off either.
    public var rimGlow: Glow?

    public init(fontSize: CGFloat? = nil, rimWidth: CGFloat = 1.5) {
        self.fontSize = fontSize
        self.rimWidth = rimWidth
    }

    /// A soft light around a line, in the colour of the line.
    public struct Glow: Equatable, Sendable {
        /// As SwiftUI's `shadow` takes it: half of an `NSShadow`'s `shadowBlurRadius`.
        public var radius: CGFloat
        public var alpha: Double

        public init(radius: CGFloat, alpha: Double) {
            self.radius = radius
            self.alpha = alpha
        }

        func color(of line: Color) -> Color { line.opacity(max(0, min(1, alpha))) }
    }
}

/// What is worth keeping from one drawing to the next. It lets go of everything once
/// it holds `limit` values: a screen of labels is some hundreds, but every step of a
/// font size or of a colour makes new ones.
struct Kept<Key: Hashable, Value> {
    var limit = 4096
    private(set) var values: [Key: Value] = [:]

    mutating func value(for key: Key, make: () -> Value) -> Value {
        if let value = values[key] { return value }
        if values.count >= limit { values = [:] }
        let value = make()
        values[key] = value
        return value
    }
}

/// A pill's look, resolved from the theme and the app's settings: what the two
/// views read. Resolving costs a few fonts, so a view does it once per drawing.
@MainActor
struct PillLook {
    typealias Shape = ThemedPillView.Shape
    typealias State = ThemedPillView.State

    let palette: ResolvedPalette
    let accent: Color
    let foreground: Color
    let error: Color
    /// The fill under the label, at the pill's own opacity.
    private let restingSurface: Color
    let labelFont: Font
    let badgeFont: Font
    private let measuringFont: NSFont
    /// The height that the label is centred in. `nil` = its own line.
    let labelBoxHeight: CGFloat?

    private let style: PillStyle
    let rimWidth: CGFloat
    private static let standardRimWidth: CGFloat = 1.5

    init(palette: ResolvedPalette, style: PillStyle, accent: Color?, surfaceAlpha: Double?) {
        self.palette = palette
        self.accent = accent ?? Color(nsColor: palette.primary)
        foreground = Color(nsColor: palette.foreground)
        error = Color(nsColor: palette.error)
        restingSurface = Color(nsColor: palette.background ?? .windowBackgroundColor)
            .opacity(Self.unit(surfaceAlpha ?? 1))
        measuringFont = Self.semibold(palette, style.fontSize ?? palette.uiFont(.body).pointSize)
        labelFont = Font(measuringFont as CTFont)
        badgeFont = style.badgeFont
            ?? Font(Self.semibold(palette, palette.uiFont(.caption).pointSize) as CTFont)
        labelBoxHeight = style.fitsFontBox ? measuringFont.boundingRectForFont.height.rounded(.up) : nil
        self.style = style
        rimWidth = max(0, style.rimWidth)
    }

    /// The theme's font in semibold. Not SwiftUI's `Font.weight`, which leaves a
    /// monospaced or a rounded `CTFont` regular (measured on macOS 26.7.3). The menu
    /// font has no weights, so it becomes the system font.
    private static func semibold(_ palette: ResolvedPalette, _ size: CGFloat) -> NSFont {
        palette.font == .menu ? .systemFont(ofSize: size, weight: .semibold) : palette.uiFont(size, .semibold)
    }

    // MARK: Fill

    func surface(_ state: State) -> Color {
        guard state == .miss, let alpha = style.missAlpha else { return restingSurface }
        return error.opacity(Self.unit(alpha))
    }

    /// What goes over the surface, `nil` for nothing.
    func wash(_ state: State) -> Color? {
        state == .miss && style.missAlpha == nil ? error.opacity(0.20) : nil
    }

    // MARK: Label

    /// The label in two colours: the first `typedCount` characters in the accent
    /// (the error colour on a miss), the rest in the foreground. Never an empty
    /// part, so an untyped label is one.
    func labelParts(_ label: String, typedCount: Int, state: State) -> [(text: String, color: Color)] {
        let parts = PillLogic.splitLabel(label, typedCount: typedCount)
        return [(parts.prefix, PillLogic.prefixUsesError(state) ? error : accent),
                (parts.suffix, foreground)].filter { !$0.0.isEmpty }
    }

    var badgeColor: Color { signal(accent) }

    func badge(_ badge: String) -> Text { Self.text(badge, badgeFont, badgeColor) }

    private static func text(_ text: String, _ font: Font, _ color: Color) -> Text {
        Text(verbatim: text).font(font).foregroundColor(color)
    }

    // Both are shared by every canvas of the app: an overlay that comes up again finds
    // its labels ready.
    private struct Measured: Hashable { let text: String, font: NSFont }
    private static var sizes = Kept<Measured, CGSize>()

    private struct Inked: Hashable {
        let text: String, font: Font
        /// As it is now, not the `Color`: one from the system changes with the
        /// appearance and with the user's accent colour, and stays equal to itself.
        let color: Color.Resolved
        let displayScale: CGFloat
    }
    private static var texts = Kept<Inked, GraphicsContext.ResolvedText>()

    /// `text`, ready to draw. Resolving it anew each time is a third of the work of a
    /// drawing of 200 pills (125 against 87 million instructions, 2026-12-24).
    static func resolved(_ text: String, font: Font, color: Color,
                         in ctx: GraphicsContext) -> GraphicsContext.ResolvedText {
        let key = Inked(text: text, font: font, color: color.resolve(in: ctx.environment),
                        displayScale: ctx.environment.displayScale)
        return texts.value(for: key) { ctx.resolve(Self.text(text, font, color)) }
    }

    /// `color` at the style's `signalAlpha`; itself at 1, where the default look is.
    private func signal(_ color: Color) -> Color { color.opacity(Self.unit(style.signalAlpha)) }
    private static func unit(_ alpha: Double) -> Double { max(0, min(1, alpha)) }

    static let badgePadding = CGSize(width: 3, height: 1)
    var badgeOffset: CGSize { style.badgeOffset }

    // MARK: Geometry

    func padding(_ kind: Shape) -> EdgeInsets {
        style.padding ?? (kind == .underline
            ? EdgeInsets(top: 2, leading: 4, bottom: 2, trailing: 4)
            : EdgeInsets(top: 4, leading: 10, bottom: 4, trailing: 10))
    }

    /// The outline of the surface and its border.
    func outline(_ kind: Shape) -> AnyShape {
        let radius = style.cornerRadius.map { max(0, $0) }
        switch kind {
        case .pill:
            guard let radius else { return AnyShape(Capsule()) }
            return AnyShape(RoundedRectangle(cornerRadius: radius, style: .circular))
        case .square:    return AnyShape(RoundedRectangle(cornerRadius: 1, style: .continuous))
        case .circle:    return AnyShape(Circle())
        case .tag:       return AnyShape(TagShape(radius: radius ?? 10))
        case .underline: return AnyShape(Rectangle())   // never drawn as a surface
        }
    }

    /// The width of `text` set in the label's font.
    func textWidth(_ text: String) -> CGFloat { textSize(text).width }

    private func textSize(_ text: String) -> CGSize {
        Self.sizes.value(for: Measured(text: text, font: measuringFont)) {
            NSAttributedString(string: text, attributes: [.font: measuringFont]).size()
        }
    }

    /// The size `ThemedPillView` lays the pill out at, to the whole point.
    func size(of label: String, kind: Shape) -> CGSize {
        let text = textSize(label), pad = padding(kind)
        return CGSize(width: text.width.rounded(.up) + pad.leading + pad.trailing,
                      height: (labelBoxHeight ?? text.height.rounded(.up)) + pad.top + pad.bottom)
    }

    // MARK: Static border

    struct Stroke {
        var color: Color
        var width: CGFloat
        /// The glow behind the stroke, `nil` for none.
        var glow: (color: Color, radius: CGFloat)?
    }

    func border(_ state: State) -> Stroke {
        switch state {
        case .idle:    return Stroke(color: accent.opacity(0.55), width: 1)
        case .matched: return Stroke(color: signal(accent), width: 2,
                                     glow: (style.matchedGlow.color(of: accent), max(0, style.matchedGlow.radius)))
        case .miss:    return Stroke(color: signal(error), width: 2)
        }
    }

    // MARK: Underline bar

    static let barInset: CGFloat = 4
    static let barHeight: CGFloat = 2
    /// The bar as an effect rim is a stroked line in a taller frame, so that its
    /// bloom has room.
    static let rimBarHeight: CGFloat = 8

    func bar(_ state: State) -> Color {
        switch state {
        case .idle:    return accent.opacity(Self.unit(style.idleBarAlpha))
        case .matched: return accent
        case .miss:    return error
        }
    }

    // MARK: Effect rim

    /// How far inside the pill's outline the middle of the rim runs.
    var rimInset: CGFloat { style.rimInset ?? min(rimWidth, Self.standardRimWidth) / 2 }
    /// How far the rim's line reaches out of the pill's outline, up to the whole point.
    var rimRoom: CGFloat { max(0, rimWidth / 2 - rimInset).rounded(.up) }
    /// What the style asks of the rim's stroke. The glow of a wide rim is sized for
    /// the standard width.
    var rimPaint: RimPaint {
        RimPaint(glowWidth: min(rimWidth, Self.standardRimWidth),
                 glow: style.rimGlow, alpha: Self.unit(style.signalAlpha))
    }
    /// A wide rim reaches the label, which then goes on top of it.
    var labelAboveRim: Bool { rimWidth > Self.standardRimWidth }

    // MARK: Shadow

    /// The drop shadow under the pill, in the values SwiftUI's `shadow` takes: its
    /// y points down, and that of `palette.shadow` up.
    var shadow: (color: Color, radius: CGFloat, y: CGFloat) {
        let s = palette.shadow(.dp2)
        return (.black.opacity(Double(s.opacity)), s.radius, -s.offsetY)
    }
}
