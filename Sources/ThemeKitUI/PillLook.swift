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

    public init(fontSize: CGFloat? = nil, rimWidth: CGFloat = 1.5) {
        self.fontSize = fontSize
        self.rimWidth = rimWidth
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
            .opacity(max(0, min(1, surfaceAlpha ?? 1)))
        let body = palette.uiFont(.body)
        let base = style.fontSize.map { palette.uiFont($0) } ?? body
        labelFont = Font(base as CTFont).weight(.semibold)
        badgeFont = Font(palette.uiFont(.caption) as CTFont).weight(.semibold)
        // The font `labelFont` really draws with: SwiftUI's `weight` turns the
        // menu font into the semibold system font and leaves a rounded one
        // regular (measured on macOS 26.7.3; `testFrameMatchesTheViewsOwnSize`).
        switch palette.font {
        case .rounded: measuringFont = base
        case .menu:    measuringFont = .systemFont(ofSize: base.pointSize, weight: .semibold)
        case .mono, .system: measuringFont = palette.uiFont(base.pointSize, .semibold)
        }
        labelBoxHeight = style.fitsFontBox ? measuringFont.boundingRectForFont.height.rounded(.up) : nil
        self.style = style
        rimWidth = max(0, style.rimWidth)
    }

    // MARK: Fill

    func surface(_ state: State) -> Color {
        guard state == .miss, let alpha = style.missAlpha else { return restingSurface }
        return error.opacity(max(0, min(1, alpha)))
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

    func badge(_ badge: String) -> Text {
        Text(verbatim: badge).font(badgeFont).foregroundColor(accent)
    }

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
        NSAttributedString(string: text, attributes: [.font: measuringFont]).size()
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
        case .matched: return Stroke(color: accent, width: 2, glow: (accent.opacity(0.5), 7))
        case .miss:    return Stroke(color: error, width: 2)
        }
    }

    // MARK: Underline bar

    static let barInset: CGFloat = 4
    static let barHeight: CGFloat = 2
    /// The bar as an effect rim is a stroked line in a taller frame, so that its
    /// bloom has room.
    static let rimBarHeight: CGFloat = 8

    func bar(_ state: State) -> Color { state == .miss ? error : accent }

    // MARK: Effect rim

    /// The part of the rim outside the pill's frame.
    var rimOverflow: CGFloat { max(0, (rimWidth - Self.standardRimWidth) / 2) }
    /// The width that the rim's glow is sized for.
    var rimGlowWidth: CGFloat { min(rimWidth, Self.standardRimWidth) }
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
