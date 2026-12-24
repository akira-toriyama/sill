// ThemeKitUI — the per-row SwiftUI subview for `ThemedListView` (#17b M2). Reproduces
// the AppKit `ThemedList`'s per-row draw 1:1 from `ResolvedPalette` roles + `ListMetrics`
// (mirror of `ThemedList.swift` drawRow :1145-1300). Background decorations
// (zebra/tint/selection/hover/outline) + leading image column live here; the trailing
// cluster (badges/shortcut/chevron) lands in Task 6, section-header chrome in Task 7.
// All fills are FULL-BLEED (x=0) — only content indents (the MUI tree model).

import SwiftUI
import AppKit
import Palette          // TypeRole — the fixed type scale `rowFont` bumps the weight on
import PaletteKit
import ThemeKit
import ListCore

struct ThemedListRow<ID: Hashable & Sendable>: View {
    let item: ListItem<ID>
    let metrics: ListMetrics
    let style: ThemedListStyle
    let palette: ResolvedPalette
    let isSelected: Bool
    let isHighlighted: Bool
    var isHovered: Bool = false        // wired in Task 8; drives the wash-mode pointer veil
    var zebraOdd: Bool = false         // parity from ThemedListView (resets per section)
    var surfaceOpaque: Bool = true     // zebra only paints on an opaque surface
    var dividerInset: CGFloat? = nil   // per-row divider leading x (nil = none; 0 = full-bleed above a header)
    var isCollapsed: Bool = false      // collapsible-header caret state (binding- or Kind-driven)
    var dimmed: Bool = false           // lifted drag source / chunk member (M2c)
    var drop: RowDrop? = nil           // drop affordance this row draws (M2c)
    var frozenIconEffect: FrozenFrame? = nil   // a preview's still of `item.iconEffect`

    private var rowSurface: NSColor? { style.surfaceColor ?? palette.background }
    /// The list's palette with `item.accent` in the place of `primary`, and of the
    /// `selection` wash at the theme's strength. The drop affordances read `palette`:
    /// they mark a place in the LIST, and a band runs across rows.
    private var rowPalette: ResolvedPalette {
        if let tint = contentTint {
            // A strength of its own: the title is in the tint too, and a theme may
            // give its `selection` any strength.
            return palette.with(primary: tint, selection: tint.withAlphaComponent(0.16))
        }
        guard let accent = item.accent.map({ NSColor($0) }) else { return palette }
        return palette.with(primary: accent,
                            selection: accent.withAlphaComponent(palette.selection.alphaComponent))
    }
    /// The colour of `item.tint`. `.primary` is the row's own accent when it has one.
    private var tint: NSColor? {
        if item.tint == .primary, let accent = item.accent { return NSColor(accent) }
        return item.tint.color(in: palette)
    }
    /// The colour the whole row is drawn in (`item.tintsContent`), nil for none.
    private var contentTint: NSColor? { item.tintsContent ? tint : nil }
    /// This row's content text x (for a depth-aligned insertion line).
    private var contentTextX: CGFloat {
        metrics.rowTextX(style) + indentWidth
    }

    // MARK: draw decisions (mirror ThemedList.highlightFillAndAccent :1261)

    private var fillsHighlight: Bool { isHighlighted && style.highlightStyle == .fill }
    private var drawsFill: Bool { isSelected || fillsHighlight }
    private var onAccent: Bool { drawsFill && style.selectionInk == .solidAccent }
    private var paintsZebra: Bool {
        style.zebra && surfaceOpaque && !isSelected && !fillsHighlight && zebraOdd
    }
    private var showsTintBar: Bool { tint != nil && !item.tintsContent && !onAccent }

    private var indentWidth: CGFloat { CGFloat(max(0, item.indentLevel)) * metrics.indentStep }

    private var rowHeight: CGFloat { item.laidOutHeight(metrics) }

    private var isCollapsibleHeader: Bool {
        if case let .sectionHeader(_, collapsed) = item.kind { return !item.isDisabled && collapsed != nil }
        return false
    }

    private func secondaryFont() -> Font {
        item.secondaryMono ? Font(metrics.monoSecondaryFont as CTFont) : font(.secondaryBody)
    }
    /// The ink on this row's accent fill, at `strength`.
    private func onFill(_ strength: CGFloat = 1) -> NSColor {
        guard let ink = item.accentInk else { return rowPalette.onPrimary(strength) }
        return NSColor(ink).withAlphaComponent(ink.alpha * strength)
    }
    /// NB `disabledInk` (== `muted`), NOT `tertiary`. This row used to resolve
    /// disabled to `tertiary` while every themed CONTROL resolved it to
    /// `muted` — two greys for one state, visible the moment a disabled button
    /// and a disabled row shared a surface. `tertiary` means the third
    /// EMPHASIS tier, which is a different concept from unavailable.
    private var disabledInk: NSColor { item.disabledInk.map { NSColor($0) } ?? palette.disabledInk }
    private var primaryColor: Color {
        if onAccent { return Color(nsColor: onFill()) }
        if item.isDisabled { return Color(nsColor: disabledInk) }
        if let contentTint { return Color(nsColor: contentTint) }
        // `isEmphasized` = "this is the active one" → the accent, the same word
        // every other surface uses for active. Loses to `onAccent`/disabled,
        // which are states of this row rather than statements about it.
        return Color(nsColor: item.isEmphasized ? rowPalette.primary : palette.foreground)
    }

    private func font(_ role: TypeRole, weight: NSFont.Weight? = nil) -> Font {
        Font(metrics.font(role, weight: weight, in: palette) as CTFont)
    }

    /// This row's font for a type role, one weight notch up when the row is
    /// emphasized. Only the weight moves: emphasis must not reflow a row.
    private func rowFont(_ role: TypeRole) -> Font {
        font(role, weight: item.isEmphasized ? .semibold : nil)
    }
    /// A row that draws a selection/highlight WASH has to re-check its
    /// secondary line against the wash, not against the background: `muted` on
    /// a flattened `selection` lands under the 3:1 supplementary-text floor on
    /// 16 of the 34 fixed presets (dracula worst, 2.18). `secondaryInk(on:)`
    /// returns `muted` unchanged wherever it is already legible, so themes that
    /// were fine are untouched.
    private var secondaryColor: Color {
        if onAccent { return Color(nsColor: onFill(style.accentSecondaryStrength)) }
        if item.isDisabled { return Color(nsColor: disabledInk) }
        if drawsFill { return Color(nsColor: rowPalette.secondaryInk(on: flattenedSelection)) }
        return Color(nsColor: palette.muted)
    }

    /// The opaque colour a selection/highlight wash actually resolves to on
    /// this row's surface — what the secondary line is really drawn on.
    private var flattenedSelection: NSColor {
        palette.flatten(rowPalette.selection, over: rowSurface ?? .textBackgroundColor)
    }
    /// The ink of a section header's title and glyph; `plain` is the header kind's own.
    private func headerInk(_ plain: NSColor) -> Color {
        Color(nsColor: contentTint ?? (item.isEmphasized ? rowPalette.primary : plain))
    }

    var body: some View {
        rowContent
            .frame(height: rowHeight, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(rowBackground)
            .overlay(alignment: .bottom) { bottomRule }
            .overlay(outlineRing)
            // One veil, two voices: the transient drag lift and the host's
            // standing `isDimmed` (parked rows) share the fade — same weight,
            // so the two never disagree about what "faded" looks like.
            .opacity((dimmed || item.isDimmed) ? 0.4 : 1)
            .overlay { dropOverlay }       // drop affordance at full opacity, above the dim
            .modifier(RowAX(vends: style.vendsRowAXElements && item.asRow.isSelectable,
                            flattens: style.flattensRowAXChildren,
                            label: axLabel))
            .modifier(OptionalHelp(text: helpText))
    }

    /// The full text a hover tooltip restores under `style.showsTitleTooltips`
    /// — the read-the-whole-title affordance that replaced the retired
    /// horizontal content scroll. Everything the row truncates joins in:
    /// the title line plus the secondary (row) or the sub-line (header).
    /// Internal so the rule is testable without hovering (@testable).
    var helpText: String? {
        guard style.showsTitleTooltips else { return nil }
        let parts: [String]
        switch item.kind {
        case .separator: return nil
        case let .sectionHeader(subtitle, _): parts = [item.primary, subtitle ?? ""]
        case .row: parts = [item.primary, item.secondary ?? ""]
        }
        let joined = parts.filter { !$0.isEmpty }
        guard !joined.isEmpty else { return nil }
        return joined.joined(separator: " — ")
    }

    /// The label VoiceOver reads for an actionable row (opt-in via `vendsRowAXElements`,
    /// the menu's per-row `.menuItem` parity) — the primary text, with a spoken
    /// "checked" marker folded in for a checked (toggle) row.
    private var axLabel: String { item.axChecked ? "\(item.primary), checked" : item.primary }

    // MARK: drop affordance (drawn relative to this row — ThemedList :1872-1911)

    @ViewBuilder private var dropOverlay: some View {
        switch drop {
        case .onto:
            RoundedRectangle(cornerRadius: metrics.roundedRadius).inset(by: 1.5)
                .fill(Color(nsColor: palette.primary).opacity(0.12))
                .overlay(RoundedRectangle(cornerRadius: metrics.roundedRadius).inset(by: 1.5)
                    .stroke(Color(nsColor: palette.primary), lineWidth: 2))
        case .betweenAbove:  insertionLine(.top)
        case .betweenBelow:  insertionLine(.bottom)
        case .sectionBarAbove: sectionBar(.top)
        case .sectionBarBelow: sectionBar(.bottom)
        case .bandTop:       dropBand(top: true, bottom: false)
        case .bandBody:      dropBand(top: false, bottom: false)
        case .bandBottom:    dropBand(top: false, bottom: true)
        case .bandSolo:      dropBand(top: true, bottom: true)
        case .none:          EmptyView()
        }
    }

    /// One row's slice of a host-declared drop BAND (`ThemedListView.dropBand`):
    /// the destination AREA a coarse-granularity drop really lands in, rather
    /// than a 2pt line promising a placement between two specific rows. Fill +
    /// side edges on every slice; the end slices close the outline.
    ///
    /// 0.28 is the band's own fill weight (a drop affordance, not a pointer
    /// state) — deliberately heavier than the `.onto` ring's 0.12 wash, because
    /// this reads as a REGION at a glance rather than as a highlighted row.
    @ViewBuilder private func dropBand(top: Bool, bottom: Bool) -> some View {
        let accent = Color(nsColor: palette.primary)
        ZStack {
            Rectangle().fill(accent.opacity(0.28))
            VStack(spacing: 0) {
                if top { Rectangle().fill(accent).frame(height: 2) }
                Spacer(minLength: 0)
                if bottom { Rectangle().fill(accent).frame(height: 2) }
            }
            HStack(spacing: 0) {
                Rectangle().fill(accent).frame(width: 2)
                Spacer(minLength: 0)
                Rectangle().fill(accent).frame(width: 2)
            }
        }
        .allowsHitTesting(false)
    }

    @ViewBuilder private func insertionLine(_ edge: Alignment) -> some View {
        Group {
            if let inset = style.insertionLineInset {
                Capsule().fill(Color(nsColor: palette.primary)).frame(height: 2)
                    .padding(.horizontal, inset)
            } else {
                Rectangle().fill(Color(nsColor: palette.primary)).frame(height: 2)
                    .padding(.leading, contentTextX)
                    .overlay(alignment: .leading) {
                        Circle().fill(Color(nsColor: palette.primary)).frame(width: 6, height: 6)
                            .offset(x: contentTextX - 3)
                    }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: edge)
    }

    @ViewBuilder private func sectionBar(_ edge: Alignment) -> some View {
        Rectangle().fill(Color(nsColor: palette.primary)).frame(height: 3)   // coarse full-bleed chunk bar
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: edge)
    }

    @ViewBuilder private var rowContent: some View {
        switch item.kind {
        case .separator:
            Color.clear.overlay(Rectangle().fill(Color(nsColor: palette.border)).frame(height: 1))
        case let .sectionHeader(subtitle, _):
            HStack(spacing: 0) {
                if isCollapsibleHeader {
                    disclosureCaret
                    Color.clear.frame(width: metrics.disclosureGap)
                }
                if item.image != nil {
                    headerGlyph(hasSubtitle: subtitle != nil)
                    Color.clear.frame(width: metrics.gapImageToText)
                }
                headerContent(subtitle: subtitle)
                Spacer(minLength: 0)
                if showsGrip { reorderGrip }
            }
            .padding(.leading, metrics.headerInset + indentWidth)
            .padding(.trailing, metrics.trailingInset)
            // One heading, named by the title. SwiftUI's own pick is the header's
            // first element, and a leading glyph or caret has no name.
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(subtitle.map { "\(item.primary), \($0)" } ?? item.primary)
            .accessibilityAddTraits(.isHeader)
        case .row:
            HStack(spacing: 0) {
                Color.clear.frame(width: metrics.leadingInset + indentWidth)
                if style.showsCheckColumn {
                    checkmark.frame(width: metrics.checkColumn, alignment: .leading)
                }
                if style.reservesLeadingImageColumn {
                    leadingImage
                    Color.clear.frame(width: metrics.gapImageToText)
                }
                textStack
                Spacer(minLength: metrics.budgetMargin)
                trailingCluster
            }
            .padding(.trailing, metrics.trailingInset)
        }
    }

    // MARK: trailing cluster (badges in order, then the accessory rightmost — ThemedList :1397-1439)

    @ViewBuilder private var trailingCluster: some View {
        HStack(spacing: 0) {
            ForEach(Array(item.badges.enumerated()), id: \.offset) { idx, badge in
                badgeView(badge).padding(.leading, idx == 0 ? 0 : metrics.badgeGap)
            }
            accessoryView
        }
        .fixedSize()          // never compress the cluster; the text budget yields instead
    }

    @ViewBuilder private var accessoryView: some View {
        let leadGap: CGFloat = item.badges.isEmpty ? 0 : metrics.clusterGap
        switch item.trailing {
        case .none:
            EmptyView()
        case .chevron:
            templateGlyph("caret-right", pt: metrics.chevronPt,
                          color: Color(nsColor: onAccent ? onFill(0.55) : palette.tertiary))
                .padding(.leading, leadGap)
        case let .shortcut(text):
            shortcutLozenge(text).padding(.leading, leadGap)
        case let .custom(img):
            customAccessory(img).padding(.leading, leadGap)
        }
    }

    @ViewBuilder private func badgeView(_ badge: Badge) -> some View {
        let (fill, ink) = badgeColors(badge.role)
        HStack(spacing: 3) {
            if let sym = badge.symbol {
                Image(nsImage: sym).renderingMode(.template).resizable().scaledToFit()
                    .frame(width: metrics.badgeSymbolPt, height: metrics.badgeSymbolPt)
                    .foregroundColor(ink)
            }
            Text(badge.text)
                .font(font(.badge))
                .foregroundColor(ink)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: metrics.badgeMaxText, alignment: .leading)
        }
        .padding(.horizontal, metrics.badgeHPad)
        .frame(height: metrics.badgeHeight)
        .background(Capsule().fill(fill))
    }

    /// Badge fill (a @0.16 wash of the role) + ink (the full role color); onAccent flips
    /// to onPrimary (ThemedList :1508-1516).
    private func badgeColors(_ role: BadgeRole) -> (fill: Color, ink: Color) {
        if onAccent { return (Color(nsColor: onFill(0.18)), Color(nsColor: onFill())) }
        let base: NSColor
        switch role {
        case .neutral:   base = palette.muted
        case .primary:   base = rowPalette.primary
        case .secondary: base = palette.secondary
        case .error:     base = palette.error
        }
        return (Color(nsColor: base).opacity(0.16), Color(nsColor: base))
    }

    private func shortcutLozenge(_ text: String) -> some View {
        Text(text)
            .font(font(.shortcut))
            .foregroundColor(Color(nsColor: onAccent ? onFill() : palette.muted))
            .padding(.horizontal, metrics.shortcutHPad)
            .frame(height: metrics.shortcutHeight)
            .overlay(RoundedRectangle(cornerRadius: metrics.shortcutRadius)
                .stroke(Color(nsColor: onAccent ? onFill(0.4) : palette.border), lineWidth: 1))
    }

    @ViewBuilder private func customAccessory(_ img: NSImage) -> some View {
        let w = metrics.badgeHeight * (img.size.width / max(img.size.height, 1))
        if img.isTemplate {
            Image(nsImage: img).renderingMode(.template).resizable().scaledToFit()
                .frame(width: w, height: metrics.badgeHeight)
                .foregroundColor(Color(nsColor: onAccent ? onFill() : palette.foreground))
        } else {
            Image(nsImage: img).renderingMode(.original).resizable().scaledToFit()
                .frame(width: w, height: metrics.badgeHeight)
        }
    }

    @ViewBuilder private func templateGlyph(_ name: String, pt: CGFloat, weight: PhosphorWeight = .regular,
                                            color: Color) -> some View {
        if let img = phosphorImage(name, pt: pt, weight: weight) {
            Image(nsImage: img).renderingMode(.template).resizable().scaledToFit()
                .frame(width: pt, height: pt)
                .foregroundColor(color)
        }
    }

    /// The 2×3 reorder grip on a draggable header — the KitCatalog has claimed
    /// this drawing since the drag layer shipped, but no draw code existed
    /// (t-avbj: a catalog asserting behaviour that isn't there is how a blind
    /// spot stays blind). Same liftability rule as `ThemedListView.isDragSource`:
    /// any non-disabled header, collapsible or not.
    private var showsGrip: Bool {
        style.draggable && style.showsReorderGrip && !item.isDisabled
    }

    private var reorderGrip: some View {
        let dot = 2 * metrics.scale, gap = 2.5 * metrics.scale
        return VStack(spacing: gap) {
            ForEach(0..<3, id: \.self) { _ in
                HStack(spacing: gap) {
                    ForEach(0..<2, id: \.self) { _ in
                        Circle().fill(Color(nsColor: palette.muted))
                            .frame(width: dot, height: dot)
                    }
                }
            }
        }
        .opacity(0.8)
        .accessibilityHidden(true)     // pure affordance; the header row itself carries AX
    }

    /// Reduce Motion snaps the caret rather than rotating it (see below).
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// A single caret-down glyph that ROTATES to ▸ when collapsed (the M2 improvement
    /// over the AppKit widget's static two-glyph swap).
    private var disclosureCaret: some View {
        templateGlyph("caret-down", pt: metrics.disclosurePt, color: Color(nsColor: palette.muted))
            .rotationEffect(.degrees(isCollapsed ? -90 : 0))
            // Reduce Motion snaps the caret instead of rotating it. The glyph
            // still ENDS in the right orientation — the state is conveyed, the
            // travel between the two states is not.
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: isCollapsed)
    }

    /// A section header's KIND glyph (facet: funnel = matched / tray =
    /// holding), drawn from the same `ListItem.image` seam the `.row` branch
    /// reads — the header branch used to drop the image on the floor, so a
    /// host declaring a header glyph got silence (the design doc's §4.3 gap).
    /// Templates tint to the header's own title ink (emphasis included);
    /// nothing reserves a column — a glyphless header is untouched.
    @ViewBuilder private func headerGlyph(hasSubtitle: Bool) -> some View {
        if let image = item.image {
            let side = image.isTemplate ? metrics.iconGlyph : metrics.imageBox
            if image.isTemplate {
                Image(nsImage: image).renderingMode(.template).resizable().scaledToFit()
                    .frame(width: side, height: side)
                    .foregroundColor(headerInk(hasSubtitle ? palette.foreground : palette.muted))
            } else {
                Image(nsImage: image).renderingMode(.original).interpolation(.high)
                    .resizable().scaledToFit()
                    .frame(width: side, height: side)
            }
        }
    }

    /// `style.showsCheckColumn`'s mark, in the theme's own `primary` whatever the row's
    /// tint is: it says which row is current, not what kind of row it is.
    @ViewBuilder private var checkmark: some View {
        if item.axChecked {
            templateGlyph("check", pt: metrics.checkPt, weight: .bold,
                          color: Color(nsColor: onAccent ? onFill() : palette.primary))
        } else {
            Color.clear.frame(width: metrics.checkPt, height: metrics.checkPt)
        }
    }

    // MARK: leading image (template tint via .template render == AppKit .sourceAtop; colour favicon as-is)

    @ViewBuilder private var leadingImage: some View {
        Group {
            if let image = item.image {
                let side = image.isTemplate ? metrics.iconGlyph : metrics.imageBox
                if image.isTemplate {
                    Image(nsImage: image).renderingMode(.template).resizable().scaledToFit()
                        .frame(width: side, height: side)
                        .foregroundColor(Color(nsColor: leadingImageInk))
                } else {
                    Image(nsImage: image).renderingMode(.original).interpolation(.high)
                        .resizable().scaledToFit()
                        .frame(width: side, height: side)
                }
            } else {
                Color.clear      // keep the column reserved even when this row has no image
            }
        }
        .modifier(OptionalIconEffect(effect: item.iconEffect, isPointed: isPointed, frozen: frozenIconEffect))
        .frame(width: metrics.imageBox, height: metrics.imageBox)
    }

    private var leadingImageInk: NSColor {
        if onAccent { return onFill() }
        guard let contentTint else { return palette.foreground }
        return item.isDisabled ? disabledInk : contentTint
    }

    /// Whether the pointer is on this row, for `iconEffect`. A `hosted` list gets no
    /// hover of its own: there the highlight that follows the pointer stands for it.
    private var isPointed: Bool {
        isHovered || (style.hosted && style.highlightFollowsHover && isHighlighted)
    }

    @ViewBuilder private var textStack: some View {
        if item.secondary != nil, let top = style.sizes[\.twoLineTop] {
            textLines.padding(.top, top).frame(height: rowHeight, alignment: .top)
        } else {
            textLines
        }
    }

    private var textLines: some View {
        VStack(alignment: .leading, spacing: metrics.lineGap) {
            Text(item.primary)
                .font(rowFont(TypeRole.body))
                .foregroundColor(primaryColor)
                .lineLimit(1)
            if let secondary = item.secondary {
                Text(secondary)
                    .font(secondaryFont())
                    .foregroundColor(secondaryColor)
                    .lineLimit(1)
            }
        }
    }

    @ViewBuilder private func headerContent(subtitle: String?) -> some View {
        if let subtitle {
            VStack(alignment: .leading, spacing: metrics.lineGap) {
                Text(item.primary)
                    .font(rowFont(TypeRole.sectionTitle))
                    .foregroundColor(headerInk(palette.foreground))
                    .lineLimit(1)
                Text(subtitle)
                    .font(font(.caption))
                    .foregroundColor(Color(nsColor: palette.muted))
                    .lineLimit(1)
            }
        } else {
            Text(item.primary.uppercased())
                .font(rowFont(TypeRole.sectionHeader))
                .tracking(metrics.headerTracking)
                .foregroundColor(headerInk(palette.muted))
                .lineLimit(1)
        }
    }

    // MARK: background decorations (full-bleed, .row only — headers/separators self-draw)

    @ViewBuilder private var rowBackground: some View {
        switch item.kind {
        case .row:
            ZStack(alignment: .leading) {
                if paintsZebra {
                    Rectangle().fill(Color(nsColor: palette.hover).opacity(0.4))
                }
                if showsTintBar, let tint {
                    Rectangle().fill(Color(nsColor: tint))
                        .frame(width: metrics.accentBar)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if drawsFill {
                    selectionFill
                }
                if fillsHighlight, style.ringsHighlightFill {
                    RoundedRectangle(cornerRadius: style.roundedSelection ? metrics.roundedRadius : 0)
                        .strokeBorder(Color(nsColor: rowPalette.primary), lineWidth: 1.5)
                        .padding(.horizontal, style.roundedSelection ? metrics.roundedHInset : 0)
                }
                if style.selectionInk == .wash, isSelected, isHovered {
                    selectionShape(Color(nsColor: palette.hover))
                }
                // The flat per-row hover (facet tree): only where no fill
                // already owns the row, so a selected/highlight-filled row
                // renders byte-identically with the flag on or off.
                if style.showsHoverFill, isHovered, !drawsFill, !item.isDisabled {
                    selectionShape(Color(nsColor: palette.hover))
                }
            }
        case .sectionHeader:
            // Opaque "punch" so a PINNED header occludes the rows scrolling under it;
            // skipped on a nil/vibrancy surface (rows show through, by design).
            if surfaceOpaque, let surface = rowSurface {
                Color(nsColor: surface)
            }
        case .separator:
            EmptyView()
        }
    }

    /// Bottom rule: a full-bleed 1pt underline under a section header, or the per-row
    /// divider (leading-inset to the row's text, or full-bleed above a header).
    @ViewBuilder private var bottomRule: some View {
        switch item.kind {
        case .sectionHeader:
            Rectangle().fill(Color(nsColor: palette.border)).frame(height: 1)
        case .row:
            if let inset = dividerInset {
                Rectangle().fill(Color(nsColor: palette.border)).frame(height: 1)
                    .padding(.leading, inset)
                    .padding(.trailing, inset == 0 ? 0 : metrics.trailingInset)
            }
        case .separator:
            EmptyView()
        }
    }

    @ViewBuilder private var selectionFill: some View {
        if onAccent {
            selectionShape(Color(nsColor: rowPalette.primary))       // opaque accent (wand's tome)
        } else {
            ZStack(alignment: .leading) {
                selectionShape(Color(nsColor: rowPalette.selection))  // wash
                if style.showsSelectionAccentBar {                 // 3pt primary accent bar (combo's)
                    Rectangle().fill(Color(nsColor: rowPalette.primary))
                        .frame(width: metrics.accentBar)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    /// The selection/hover shape: a horizontally-inset rounded pill, or a full-bleed rect.
    @ViewBuilder private func selectionShape(_ color: Color) -> some View {
        if style.roundedSelection {
            RoundedRectangle(cornerRadius: metrics.roundedRadius).fill(color)
                .padding(.horizontal, metrics.roundedHInset)
        } else {
            Rectangle().fill(color)
        }
    }

    /// The keyboard cursor ring (highlightStyle == .outline): a 1.5pt primary stroke ON
    /// TOP of any fill, inset so the stroke isn't clipped at the row edges. Drawn on
    /// rows AND section headers: the cursor WALKS headers (it seeds on the first row,
    /// which is a header whenever the list has sections; a section jump parks on an
    /// empty group's header), so a `.row`-only ring made the cursor vanish there while
    /// Enter still acted on the invisible row (facet #448). A separator is never a
    /// cursor stop, so it keeps no ring.
    @ViewBuilder private var outlineRing: some View {
        if isHighlighted, style.highlightStyle == .outline, !isSeparator {
            RoundedRectangle(cornerRadius: metrics.roundedRadius)
                .inset(by: 1.5)
                .stroke(Color(nsColor: rowPalette.primary), lineWidth: 1.5)
        }
    }

    private var isSeparator: Bool {
        if case .separator = item.kind { return true }
        return false
    }
}

/// `IconEffectPlayer` on a row that has an effect; nothing at all on one that has none.
private struct OptionalIconEffect: ViewModifier {
    let effect: ListIconEffect?
    let isPointed: Bool
    let frozen: FrozenFrame?
    func body(content: Content) -> some View {
        if let effect {
            content.modifier(IconEffectPlayer(effect: effect, isPointed: isPointed, frozen: frozen))
        } else {
            content
        }
    }
}

/// Opt-in per-row accessibility (the menu's `vendsRowAXElements`): expose an
/// actionable row as ONE button-trait element whose label is the menu-item text
/// (VoiceOver reads it as a menu row + activates on press). Default (off / a
/// non-actionable row) leaves SwiftUI's automatic per-view AX untouched.
///
/// `flattens` (`style.flattensRowAXChildren`) is a SEPARATE decision from vending:
/// `.ignore` discards the row's inner elements, which is right for a menu item
/// (one utterance) and wrong for a content row whose badges and secondary line
/// carry meaning. They were one switch, so asking for row AX silently deleted
/// the contents.
private struct RowAX: ViewModifier {
    let vends: Bool
    let flattens: Bool
    let label: String
    func body(content: Content) -> some View {
        if vends {
            content
                .accessibilityElement(children: flattens ? .ignore : .contain)
                .accessibilityLabel(label)
                .accessibilityAddTraits(.isButton)
        } else {
            content
        }
    }
}
