// ThemeKitUI — the render-bearing row model for the SwiftUI-native `ThemedListView`
// (#17b M2). It carries an `NSImage`, so it can't live in the pure/Sendable
// `ListCore`; instead it PROJECTS to `ListCore.ListRow` (`asRow`) — the pure shadow
// every selection / collapse / DnD core reasons over. The `Badge` /
// `TrailingAccessory` / `ListTint` value types live beside it in
// `ListAccessories.swift` (rescued at the #17b M5 retire of the AppKit widget).
// Generic over `ID` per the spec.

import AppKit
import ListCore
import Palette

/// What a click on a row resolves to. Three INDEPENDENT decisions, so none of
/// them can quietly acquire a gate on another — which is exactly how tapping a
/// section header came to require the header be collapsible, and how a
/// `.none` list stopped reporting activation at all.
struct RowTapOutcome: Equatable {
    var togglesSection = false
    var selects = false
    var activates = false
}

public struct ListItem<ID: Hashable & Sendable> {
    public enum Kind: Equatable {
        case row
        case sectionHeader(subtitle: String? = nil, collapsed: Bool? = nil)
        case separator
    }

    /// Pure tap resolution — the decision half of `ThemedListView.handleTap`,
    /// lifted out so it is testable without a click and so each outcome is
    /// derived from only the input that legitimately governs it:
    /// collapsibility governs COLLAPSING, `selectionMode` governs SELECTING,
    /// and neither governs whether an enabled row reports ACTIVATION.
    static func tapOutcome(kind: Kind, isDisabled: Bool, selectionMode: SelectionMode) -> RowTapOutcome {
        guard !isDisabled else { return RowTapOutcome() }
        switch kind {
        case let .sectionHeader(_, collapsed):
            return RowTapOutcome(togglesSection: collapsed != nil, activates: true)
        case .row:
            return RowTapOutcome(selects: selectionMode != .none, activates: true)
        case .separator:
            return RowTapOutcome()
        }
    }

    public let id: ID
    public var image: NSImage?
    public var primary: String
    public var secondary: String?
    public var secondaryMono: Bool
    public var badges: [Badge]
    public var trailing: TrailingAccessory
    public var tint: ListTint
    public var kind: Kind
    public var isDisabled: Bool
    public var indentLevel: Int
    public var axChecked: Bool

    /// This row reads as the ACTIVE one: its primary line paints in `primary`
    /// at one weight notch up. The "you are here" mark a section-header list
    /// needs (facet's active workspace), which hosts previously had to fake by
    /// appending a glyph to the TITLE STRING — a workaround that loses first to
    /// tail truncation and splits the vocabulary from every other surface that
    /// says "active" in the accent colour.
    ///
    /// Set post-construction (`item.isEmphasized = true`) or with
    /// ``emphasized(_:)``. It is deliberately NOT an `init` parameter: the API
    /// differ reads any change to that label list as the old initialiser being
    /// REMOVED, which would force a major rating on a purely additive field
    /// (measured 2026-08-12 with `swift package diagnose-api-breaking-changes`).
    public var isEmphasized: Bool = false

    public init(id: ID, image: NSImage? = nil, primary: String,
                secondary: String? = nil, secondaryMono: Bool = false,
                badges: [Badge] = [], trailing: TrailingAccessory = .none,
                tint: ListTint = .none, kind: Kind = .row, isDisabled: Bool = false,
                indentLevel: Int = 0, axChecked: Bool = false) {
        self.id = id; self.image = image; self.primary = primary
        self.secondary = secondary; self.secondaryMono = secondaryMono
        self.badges = badges; self.trailing = trailing; self.tint = tint
        self.kind = kind; self.isDisabled = isDisabled
        self.indentLevel = indentLevel; self.axChecked = axChecked
    }

    /// A copy that reads as the active row (see ``isEmphasized``). Same
    /// API-differ-safe copy-method shape as `ListPreview.hovering(_:)`.
    public func emphasized(_ on: Bool = true) -> ListItem {
        var c = self; c.isEmphasized = on; return c
    }

    /// This row reads FADED — present but parked (facet's hidden windows).
    /// `isDisabled` cannot spell it: that flag is the first thing
    /// `tapOutcome` consults, so it takes the row's click, hover, selection,
    /// drag and AX element down with the ink. A dimmed row keeps ALL of those
    /// — only its content opacity drops (the same veil a lifted drag source
    /// wears). Like `isEmphasized` it is a statement ABOUT the row, not a row
    /// state: it never enters the pure `asRow` projection, and it is
    /// deliberately NOT an `init` parameter (the API differ reads a changed
    /// label list as the old initialiser being removed — measured 2026-08-12).
    public var isDimmed: Bool = false

    /// A copy that reads faded (see ``isDimmed``). Same API-differ-safe
    /// copy-method shape as `emphasized(_:)`.
    public func dimmed(_ on: Bool = true) -> ListItem {
        var c = self; c.isDimmed = on; return c
    }

    /// This row's own accent, in the place of the theme's `primary`: its
    /// selection/highlight fill (with the ink on it, and the wash), accent bar,
    /// cursor ring, emphasized title, and `.primary` tint and badges. nil (default)
    /// = the theme's. For a list whose rows are told apart by colour (wand's
    /// `splatoon` tome rolls an ink per row). A drop affordance keeps the theme's
    /// `primary`: it marks a place in the list, not this row.
    ///
    /// Like `isEmphasized` it is deliberately NOT an `init` parameter.
    public var accent: HexColor?

    /// A copy that paints in its own accent (see ``accent``).
    public func accented(_ color: HexColor?) -> ListItem {
        var c = self; c.accent = color; return c
    }

    /// The ink on this row's `.solidAccent` fill, in the place of black or white,
    /// whichever contrasts more with the fill. For a look that puts white on a fill
    /// where the rule picks black, as a macOS menu does on the system blue. It also
    /// counts on a row without an `accent` of its own. nil (default) = the rule.
    ///
    /// Like `isEmphasized` it is deliberately NOT an `init` parameter.
    public var accentInk: HexColor?

    /// A copy that paints in its own accent, with `ink` on it (see ``accentInk``).
    public func accented(_ color: HexColor?, ink: HexColor?) -> ListItem {
        var c = accented(color); c.accentInk = ink; return c
    }

    /// The ink of this row's text while it is disabled, in the place of the theme's:
    /// a "(no items)" row is quieter than a row that cannot be used now, and a section
    /// title may be quieter than a second line. nil (default) = the theme's `disabledInk`,
    /// and on a section header the header's own ink.
    ///
    /// Like `isEmphasized` it is deliberately NOT an `init` parameter.
    public var disabledInk: HexColor?

    /// A disabled copy with its text in `ink` (see ``disabledInk``).
    public func disabled(ink: HexColor?) -> ListItem {
        var c = self; c.isDisabled = true; c.disabledInk = ink; return c
    }

    /// The colour of a template `image`, in the place of the title's: a menu's icons are
    /// greyer than its titles. As with an image that has colours of its own, it stays on
    /// the accent fill. nil (default) = the title's.
    ///
    /// Like `isEmphasized` it is deliberately NOT an `init` parameter.
    public var imageInk: HexColor?

    /// The colour of a template image in `trailing` (`.custom`), in the place of the
    /// title's, and on the accent fill too. nil (default) = the title's.
    ///
    /// Like `isEmphasized` it is deliberately NOT an `init` parameter.
    public var trailingInk: HexColor?

    /// A copy with its template images in inks of their own (see ``imageInk`` and
    /// ``trailingInk``).
    public func inkingImages(leading: HexColor? = nil, trailing: HexColor? = nil) -> ListItem {
        var c = self; c.imageInk = leading; c.trailingInk = trailing; return c
    }

    /// `tint` colours the whole row in the place of the 3pt bar: the title, a template
    /// leading image, and the fill, wash and ring of a selected or highlighted row. A
    /// section header takes it for its title and glyph. Badges, the trailing accessory
    /// and the second line keep their own colours. No effect while `tint` is `.none`.
    ///
    /// Like `isEmphasized` it is deliberately NOT an `init` parameter.
    public var tintsContent: Bool = false

    /// A copy whose `tint` colours the whole row (see ``tintsContent``).
    public func tintingContent(_ on: Bool = true) -> ListItem {
        var c = self; c.tintsContent = on; return c
    }

    /// What the leading image does each time the pointer comes onto the row — once
    /// per visit, whatever the image is (a Phosphor glyph, a favicon, an app icon).
    /// nil (default) = nothing. In a `hosted` list whose highlight follows the
    /// pointer, the highlight's arrival plays it. Not played under Reduce Motion.
    ///
    /// Like `isEmphasized` it is deliberately NOT an `init` parameter.
    public var iconEffect: ListIconEffect?

    /// A copy whose leading image plays `effect` (see ``iconEffect``).
    public func animatingIcon(_ effect: ListIconEffect?) -> ListItem {
        var c = self; c.iconEffect = effect; return c
    }

    /// The pure shadow the cores see — no NSImage crosses into `ListCore`.
    public var asRow: ListRow<ID> {
        let rowKind: RowKind
        switch kind {
        case .row:
            rowKind = .row
        case let .sectionHeader(subtitle, collapsed):
            rowKind = .sectionHeader(subtitle: subtitle, collapsed: collapsed)
        case .separator:
            rowKind = .separator
        }
        return ListRow(id: id, kind: rowKind, isDisabled: isDisabled, indentLevel: indentLevel)
    }

    /// The rows the renderer + every core treat as "visible": a collapsed section
    /// keeps its header and drops its body rows. Delegates to the single canonical
    /// `ListCore.flattenVisible` so renderer / DnD / chunk / sticky share one truth.
    public static func visibleRows(_ items: [ListItem<ID>], collapsed: Set<ID>) -> [ListItem<ID>] {
        let visibleIDs = Set(flattenVisible(rows: items.map(\.asRow), collapsed: collapsed).map(\.id))
        return items.filter { visibleIDs.contains($0.id) }
    }

    /// Selectable id order (headers / separators / disabled excluded) — the ordered
    /// domain every `MultiSelection` / `nextHighlight` call operates on.
    public static func selectableIDs(_ items: [ListItem<ID>]) -> [ID] {
        items.filter { $0.asRow.isSelectable }.map(\.id)
    }

    /// The row's laid-out height under `metrics` — the ONE M2 height rule, shared by
    /// the SwiftUI row (`ThemedListRow.body`), the synchronous measurer
    /// (`ListController.contentHeight` / row rects) and ``contentHeight(of:collapsed:metrics:)``.
    public func laidOutHeight(_ metrics: ListMetrics) -> CGFloat {
        switch kind {
        case .separator:                       return metrics.separatorBand
        case let .sectionHeader(subtitle, _):  return subtitle == nil ? metrics.header1 : metrics.header2
        case .row:                             return secondary == nil ? metrics.singleRow : metrics.twoLineRow
        }
    }

    /// The height of all the rows `ThemedListView` lays out for `items`, 0 for none.
    /// The view is a `ScrollView`, which takes the height it is offered and reports
    /// none of its own, so a host that sizes its window to the rows reads it here.
    public static func contentHeight(of items: [ListItem<ID>], collapsed: Set<ID>,
                                     metrics: ListMetrics) -> CGFloat {
        visibleRows(items, collapsed: collapsed).reduce(0) { $0 + $1.laidOutHeight(metrics) }
    }
}
