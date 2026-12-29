// ThemeKitUI — value-type configuration for the SwiftUI-native `ThemedListView`
// (#17b M2). `ThemedListStyle` is the assign-once config surface (density, selection mode,
// decorations, drag). `ListMetrics` is the pure, density-keyed constant table carried
// over 1:1 from the retired AppKit `ThemedList`'s fixed metrics — the fidelity source
// of truth (see the M2 plan's Metrics section).
//
// The enums are ThemeKitUI module-level types; the `ThemedList`-nested ThemeKit
// originals died at the M5 retire, so ThemeKitUI carries no coupling to the AppKit
// widget it replaced.

import AppKit
import ListCore
import Palette
import PaletteKit

public enum Density: Equatable { case comfortable, compact }
public enum SelectionMode: Equatable { case none, single, multiple }   // .multiple is NEW (M2b)
/// How a row that draws a fill (selected, or highlighted under `.fill`) is inked:
/// a translucent `selection` wash, or an opaque `primary` slab whose contents flip
/// to `onPrimary`. Named for what it governs — it was `hoverStyle`, whose only two
/// uses were both this decision, so the name sent consumers looking for a hover
/// knob and hid the one they were actually setting.
public enum SelectionInk: Equatable { case wash, solidAccent }
public enum HighlightStyle: Equatable { case fill, outline }

public struct ThemedListStyle {
    public var density: Density = .comfortable
    /// Draws the rows larger or smaller as one piece: type, row heights, icons,
    /// badges, insets and gaps are the density's own × this, on whole points. For
    /// a list whose text size the user picks: pass
    /// `size / TypeRole.body.token.pt`, the title's size at 1. Strokes, the
    /// accent bar and corner radii keep their size.
    public var rowScale: CGFloat = 1
    /// Sizes to use in the place of the density's, in points as drawn: `rowScale` does
    /// not change them. For a list that has to match a look the density table does not
    /// hold: `[\.twoLineRow: 38, \.header1: 22]`.
    public var sizes: [WritableKeyPath<ListMetrics, CGFloat>: CGFloat] = [:]
    /// The size and weight of a text of the rows, in the place of its role's own;
    /// `rowScale` does not change it either. `.body` is the title, `.secondaryBody` the
    /// second line, `.sectionHeader` a section header without a subtitle.
    public var types: [TypeRole: TypeToken] = [:]
    public var selectionMode: SelectionMode = .single
    public var selectionInk: SelectionInk = .wash
    /// How strong the second line of a row is on a `.solidAccent` fill: the alpha of
    /// the ink that the title has there.
    public var accentSecondaryStrength: CGFloat = 0.65
    public var highlightStyle: HighlightStyle = .fill
    public var roundedSelection: Bool = false
    /// Draw a 1.5pt ring in the accent around the highlighted row's fill, for a wash too
    /// faint to find on its own. `.fill` only: `.outline` is a ring without the fill.
    public var ringsHighlightFill: Bool = false
    /// Draw the 3pt `primary` bar down the leading edge of a wash-inked fill
    /// (the combo's affordance). Independent of `roundedSelection`, which picks
    /// the fill's SHAPE: choosing the pill used to delete the bar with no way to
    /// ask for both. Not consulted under `.solidAccent`, which has no wash to mark.
    public var showsSelectionAccentBar: Bool = true
    public var showsDividers: Bool = false
    /// Draw the theme-painted overlay scroll indicator(s) — a `muted` pill that
    /// appears while the viewport moves and fades out at rest, on each axis
    /// whose content overflows. Replaces the native `NSScroller`, which is
    /// suppressed unconditionally: the system knob ignores the palette, and
    /// `.scrollIndicators(.hidden)` proved to be a no-op on the AppKit-backed
    /// `ScrollView` (measured 2026-08-08, t-8649), so OFF here means "no
    /// indicator at all", not "the native one".
    public var showsScrollIndicators: Bool = true
    public var zebra: Bool = false                     // AppKit widget's `alternatingRowBackground`
    /// Paint `hover` under an ENABLED `.row` the pointer is over, whether or
    /// not it is selected. Off (default) keeps the kit's menu/combo reading —
    /// the pointer veil only tints a SELECTED wash, because a menu's hover is
    /// the moving highlight fill instead. A tree whose rows are click targets
    /// (facet) turns this on for the flat per-row hover its AppKit
    /// predecessor drew on every window row. A row already drawing a
    /// selection/highlight fill keeps that fill — this never paints over one.
    public var showsHoverFill: Bool = false
    /// Vend pointer-shape affordances: every enabled row AND section header
    /// shows the link (pointing-hand) pointer — one hover shape for every
    /// actionable row (the header's old draggable-only open-hand grab was
    /// retired, t-1y9q) — and a live pointer lift holds the closed hand
    /// (`.grabActive`) across the whole list until the drop. Off (default):
    /// the system arrow everywhere, the menu/combo reading. Note macOS only
    /// honours a pointer style while the app is ACTIVE — over a
    /// non-activating panel at rest this is a no-op, the same OS limit the
    /// AppKit predecessor accepted.
    public var showsPointerAffordances: Bool = false
    /// Hover tooltips carrying each row's FULL text (title + secondary/sub-line)
    /// — the read-the-whole-title affordance for a list whose long titles
    /// truncate and whose horizontal content scroll is off (facet retired it:
    /// the two-axis ScrollView centres short content). Off (default): no tips.
    public var showsTitleTooltips: Bool = false
    public var horizontalContentScroll: Bool = false
    public var reservesLeadingImageColumn: Bool = true
    /// Reserve a column ahead of the leading image, and draw a `primary` checkmark in it
    /// on every `axChecked` row — for a list whose checked rows also have an image.
    public var showsCheckColumn: Bool = false
    public var wrapsHighlight: Bool = false
    public var highlightFollowsHover: Bool = false
    /// Hosted in a non-key AppKit popup (combo/menu): the SwiftUI rows do NOT own
    /// activation — the host's AppKit `mouseUp` fires the synchronous commit, and
    /// hover comes from an AppKit tracking area (a non-key panel's `.onHover`/tap
    /// can slip a tick or miss). `false` (default) = standalone (facet inline): rows
    /// own tap-select + `.onHover` as in M2.
    ///
    /// This flag governs THAT and nothing else. Per-row viewport rects
    /// (`RowRectPreference` → `onRowRects`) are published for every list, hosted or
    /// not: a hosted popup hit-tests a click with them, a standalone list anchors to
    /// them, and gating them here made choosing one capability silently forfeit the
    /// other.
    public var hosted: Bool = false
    /// Take keyboard focus (`.onKeyPress` nav, type-select, keyboard drag).
    /// Independent of `selectionMode`: a list that selects nothing still navigates
    /// and activates by keyboard, and gating focus on `.none` made picking the
    /// selection semantics silently forfeit every key. A list embedded in a
    /// non-key host (menu/combo, where AppKit owns the keys) sets this false.
    public var takesKeyboardFocus: Bool = true
    public var vendsRowAXElements: Bool = false
    /// Collapse a vended row to ONE AX element, hiding its inner labels/badges.
    /// Only consulted when `vendsRowAXElements` is on. Splitting it out is what
    /// lets a list vend rows for VoiceOver WITHOUT silently swallowing the row's
    /// contents — the two used to be the same switch.
    public var flattensRowAXChildren: Bool = true
    /// The ground of the list, painted where it is opaque. nil (default): the palette's
    /// `background`. A see-through list of a palette with a `vibrancyMaterial` belongs over
    /// the palette's ``ThemedBackdropView``: each section header has one behind it, which
    /// shows as a band over any other ground. Name that ground here.
    public var surfaceColor: NSColor? = nil
    /// Draw the greys as macOS draws them on a blur: added to what is behind the window,
    /// so that they keep their distance from it over a bright window, where a grey laid
    /// over the blur sinks into it. That is the second line, a section title, a disabled
    /// row, the chevron and the shortcut, the neutral badge, the rules, and the inks of
    /// `ListItem.imageInk` and `ListItem.trailingInk`. The title, an accent and what else
    /// stands on the accent fill stay laid over it. A dynamic system colour is resolved in
    /// the vibrant appearance, where macOS has another value for it.
    ///
    /// Only for a list whose palette has a `vibrancyMaterial` and that has no opaque surface
    /// of its own: any other draws as with `false`. What draws the list as one picture, without
    /// the blur in it, stops the adding: a `compositingGroup()`, a `mask`, and a rounded
    /// `clipShape` around the list with less room at its sides than the corners take, which
    /// SwiftUI draws as a mask. Clip the list to its own bounds, and let the backdrop have
    /// the corners.
    public var usesVibrantInks: Bool = false
    public var backgroundAlpha: CGFloat = 1            // parity-PLUS (design decision ⑤)
    // drag config (M2c)
    public var draggable: Bool = false
    public var dragMode: DragMode = .both
    public var showsReorderGrip: Bool = true
    /// Draw the lifted rows under the pointer as the highlight draws a row, in the
    /// place of rows at rest on a card with an accent border.
    public var highlightsDragGhost: Bool = false
    /// Lean the lifted rows into the sideways motion of the pointer.
    public var tiltsDragGhost: Bool = true
    /// How far the lifted rows under the pointer stay from both edges of the list, before
    /// `dragGhostScale`. With 0 they are as wide as in the list. They are never narrower
    /// than 120 pt.
    public var dragGhostInset: CGFloat = 12
    /// The size of the lifted rows under the pointer, as a multiple of their size in the list.
    public var dragGhostScale: CGFloat = 1
    /// The opacity of the lifted rows under the pointer, as one picture.
    public var dragGhostOpacity: CGFloat = 1
    /// Hold the lifted rows at the point of them that the pointer was on when the drag
    /// began, in the place of their middle. They then follow the pointer past the edges of
    /// the list too, which cuts them off there.
    public var holdsDragGhostWhereGrabbed: Bool = false
    /// The opacity of a lifted row in its place in the list, where the row is one picture:
    /// its text and its fill let the same share of the list through. `usesVibrantInks`
    /// does not add the greys of such a row to the blur. nil (default): each part of the
    /// row is drawn at 0.4 on its own.
    public var liftedRowOpacity: CGFloat? = nil
    /// How far the insertion line stays from both edges of the list. nil (default): the
    /// line runs from the text of the row, where it starts with a dot, to the edge.
    public var insertionLineInset: CGFloat? = nil
    /// Draw the insertion line in the row that the pointer is on: a pointer in its lower
    /// half has the line along the lower edge of that row. false (default): the line is
    /// along the upper edge of the row below the gap, wherever the pointer is.
    public var insertionLineStaysInPointedRow: Bool = false

    public init() {}

    /// The metrics a list with this style lays its rows out by. A host that sizes
    /// its window to the rows measures with these
    /// (``ListItem/contentHeight(of:collapsed:metrics:)``).
    public var metrics: ListMetrics {
        var m = ListMetrics.forDensity(density, scale: rowScale)
        for (size, value) in sizes { m[keyPath: size] = value }
        m.types = types
        return m
    }
}

public struct ListMetrics {
    public var singleRow, twoLineRow, header1, header2: CGFloat
    /// Where a section header starts, before its indent.
    public var headerInset: CGFloat
    /// The letter spacing of a section header without a subtitle.
    public var headerTracking: CGFloat
    public var leadingInset, trailingInset, imageBox, iconGlyph, gapImageToText: CGFloat
    /// Where the title of a row with a second line starts, from the top of the row, once
    /// `ThemedListStyle.sizes` sets it. Until then the two lines are in the row's middle.
    public var twoLineTop: CGFloat
    /// The gap between the two lines of a row or of a section header.
    public var lineGap: CGFloat
    public var accentBar, roundedHInset: CGFloat
    /// The corners of the rounded fill (`roundedSelection`), of the cursor ring and of
    /// the drop ring.
    public var roundedRadius: CGFloat
    public var badgeHeight, badgeHPad, badgeSymbolPt, badgeGap: CGFloat
    /// Cap on a badge's TEXT width; past it the label truncates (tail) instead
    /// of pushing the row's title out. The cluster is `.fixedSize()` — it never
    /// compresses, the text budget yields — so without a cap one long mark name
    /// eats the whole primary line, and a host that wants readable words is
    /// forced to drop the words. Measured by `ListController.badgeWidth` under
    /// the same cap, so layout and draw agree.
    public var badgeMaxText: CGFloat
    /// The column of `ThemedListStyle.showsCheckColumn`, its gap to the text included, and
    /// the size of the checkmark at its leading edge.
    public var checkColumn, checkPt: CGFloat
    public var chevronPt, shortcutHeight, shortcutHPad, clusterGap, budgetMargin: CGFloat
    public var separatorBand, indentStep, disclosurePt, disclosureGap: CGFloat
    /// What the row's type is multiplied by. The sizes above already hold it.
    public let scale: CGFloat
    /// `ThemedListStyle.types`.
    fileprivate(set) var types: [TypeRole: TypeToken] = [:]

    public var shortcutRadius: CGFloat { 4 }           // Radius.sm
    /// Text x when the leading image column is reserved (leadingInset + imageBox + gap).
    public var textXOrigin: CGFloat { leadingInset + imageBox + gapImageToText }
    /// Where the text of a row starts under `style`, before the row's indent.
    func rowTextX(_ style: ThemedListStyle) -> CGFloat {
        (style.reservesLeadingImageColumn ? textXOrigin : leadingInset)
            + (style.showsCheckColumn ? checkColumn : 0)
    }
    /// Header title left-shift when the header is collapsible (disclosurePt + disclosureGap).
    public var disclosureGutter: CGFloat { disclosurePt + disclosureGap }

    /// The table for `d` with every row size × `scale`, on whole points
    /// (`ThemedListStyle.rowScale`). An overload, not a default argument: the API
    /// differ reads a changed label list as the old function being removed.
    public static func forDensity(_ d: Density, scale: CGFloat) -> ListMetrics {
        let m = forDensity(d)
        func s(_ v: CGFloat) -> CGFloat { (v * scale).rounded() }
        return ListMetrics(
            singleRow: s(m.singleRow), twoLineRow: s(m.twoLineRow), header1: s(m.header1), header2: s(m.header2),
            headerInset: s(m.headerInset), headerTracking: m.headerTracking * scale,
            leadingInset: s(m.leadingInset), trailingInset: s(m.trailingInset), imageBox: s(m.imageBox),
            iconGlyph: s(m.iconGlyph), gapImageToText: s(m.gapImageToText),
            twoLineTop: s(m.twoLineTop), lineGap: s(m.lineGap), accentBar: m.accentBar, roundedHInset: m.roundedHInset,
            roundedRadius: m.roundedRadius,
            badgeHeight: s(m.badgeHeight), badgeHPad: s(m.badgeHPad), badgeSymbolPt: s(m.badgeSymbolPt),
            badgeGap: s(m.badgeGap), badgeMaxText: s(m.badgeMaxText),
            checkColumn: s(m.checkColumn), checkPt: s(m.checkPt),
            chevronPt: s(m.chevronPt), shortcutHeight: s(m.shortcutHeight), shortcutHPad: s(m.shortcutHPad),
            clusterGap: s(m.clusterGap), budgetMargin: s(m.budgetMargin),
            separatorBand: s(m.separatorBand), indentStep: s(m.indentStep), disclosurePt: s(m.disclosurePt),
            disclosureGap: s(m.disclosureGap), scale: scale)
    }

    public static func forDensity(_ d: Density) -> ListMetrics {
        switch d {
        case .comfortable:
            return ListMetrics(
                singleRow: 30, twoLineRow: 46, header1: 28, header2: 40,
                headerInset: 12, headerTracking: 0.5,
                leadingInset: 12, trailingInset: 12, imageBox: 24, iconGlyph: 18, gapImageToText: 8,
                twoLineTop: 8, lineGap: 2, accentBar: 3, roundedHInset: 3, roundedRadius: 6,
                badgeHeight: 16, badgeHPad: 6, badgeSymbolPt: 11, badgeGap: 4, badgeMaxText: 96,
                checkColumn: 18, checkPt: 12,
                chevronPt: 11, shortcutHeight: 16, shortcutHPad: 5, clusterGap: 6, budgetMargin: 8,
                separatorBand: 9, indentStep: 16, disclosurePt: 11, disclosureGap: 5, scale: 1)
        case .compact:
            return ListMetrics(
                singleRow: 26, twoLineRow: 40, header1: 24, header2: 40,   // header2 NOT shrunk in compact
                headerInset: 10, headerTracking: 0.5,
                leadingInset: 10, trailingInset: 10, imageBox: 20, iconGlyph: 16, gapImageToText: 6,
                twoLineTop: 6, lineGap: 2, accentBar: 3, roundedHInset: 3, roundedRadius: 6,
                badgeHeight: 14, badgeHPad: 6, badgeSymbolPt: 11, badgeGap: 4, badgeMaxText: 88,
                checkColumn: 18, checkPt: 12,
                chevronPt: 10, shortcutHeight: 14, shortcutHPad: 5, clusterGap: 6, budgetMargin: 8,
                separatorBand: 7, indentStep: 14, disclosurePt: 10, disclosureGap: 5, scale: 1)
        }
    }
}

// The type of a row, for the drawing (`ThemedListRow`) and the measuring
// (`ListController`) alike.
extension ListMetrics {
    /// The size and weight `role` has in a row.
    private func type(of role: TypeRole) -> (pt: CGFloat, weight: NSFont.Weight) {
        if let own = types[role] { return (CGFloat(own.pt), own.weight.nsWeight) }
        return (CGFloat(role.token.pt) * scale, role.token.weight.nsWeight)
    }
    /// `role`'s font in a row, in `weight` instead of the role's own when given.
    @MainActor func font(_ role: TypeRole, weight: NSFont.Weight? = nil, in palette: ResolvedPalette) -> NSFont {
        let type = type(of: role)
        return palette.uiFont(type.pt, weight ?? type.weight)
    }
    /// The font of a `secondaryMono` line: the second line's, monospaced in every theme.
    var monoSecondaryFont: NSFont {
        let type = type(of: .secondaryBody)
        return .monospacedSystemFont(ofSize: type.pt, weight: type.weight)
    }
}
