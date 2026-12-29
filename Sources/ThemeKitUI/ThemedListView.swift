// ThemeKitUI — the SwiftUI-native, generic `ThemedListView<ID>` (#17b M2): the new
// CANONICAL themed list/tree. Replaces the old 37-line `NSViewRepresentable` bridge
// over the AppKit `ThemedList`. Draws hand-built themed rows from `ResolvedPalette`
// roles and projects its image-bearing `ListItem<ID>` down to `ListCore.ListRow` so
// every selection / collapse / DnD decision routes through the pure M1 cores.
//
// M2 stages: M2a = rendering + single-select + hover (this file's initial form);
// M2b = animated collapse + multi-select + keyboard; M2c = drag + overlay ghost.
// The AppKit `ThemedList` was deleted at the M5 retire — this view is the only
// themed list now (combo/menu host it via `ListController`/`HostingListView`).

import SwiftUI
import AppKit
import PaletteKit
import ThemeKit          // shared value types (Badge/TrailingAccessory/ListTint) — NOT the AppKit widget
import ListCore
import Palette          // HexColor

/// Frozen state for a deterministic static screenshot (prism's per-cell capture).
/// When non-nil the view renders THIS instead of the live bindings.
public struct ListPreview<ID: Hashable & Sendable> {
    public var selection: Set<ID>
    public var highlight: ID?
    /// The row under the pointer. Every other widget in the kit freezes hover
    /// (`ThemedButton`/`Chip`/`FAB`/`Checkbox` take `previewHovered`, the button
    /// group takes `previewHoveredIndex`); the list was the lone holdout, so its
    /// pointer veil was the one row state a static bench shot could never show.
    public var hovered: ID?
    public var scrollX: CGFloat?
    public var scrollY: CGFloat?
    public var dragSource: ID?
    public var dropTarget: ListCore.DropTarget<ID>?
    public var dragChunk: [ID]?
    public init(selection: Set<ID> = [], highlight: ID? = nil,
                scrollX: CGFloat? = nil, scrollY: CGFloat? = nil,
                dragSource: ID? = nil, dropTarget: ListCore.DropTarget<ID>? = nil,
                dragChunk: [ID]? = nil) {
        self.selection = selection; self.highlight = highlight
        self.scrollX = scrollX; self.scrollY = scrollY
        self.dragSource = dragSource; self.dropTarget = dropTarget; self.dragChunk = dragChunk
    }

    /// Freeze the keyboard focus ring on. Live, the ring hangs off a
    /// `@FocusState` no host can reach from outside the view, so this was the
    /// one chrome layer a static bench shot could never show (t-avbj).
    public var focusRing: Bool = false

    /// Freeze the hovered row's `ListItem.iconEffect` on this frame of its play.
    public var iconEffect: FrozenFrame?

    /// A copy whose hovered row holds its icon effect on `frame` (same
    /// API-differ-safe method shape as `hovering`).
    public func holdingIconEffect(at frame: FrozenFrame) -> ListPreview {
        var c = self; c.iconEffect = frame; return c
    }

    /// A copy with the pointer parked on `id`. `hovered` arrives as a method
    /// rather than another initialiser parameter on purpose: the API differ reads
    /// any change to this label list as the old initialiser being REMOVED, which
    /// would force a major rating on a change that breaks no caller. Every future
    /// frozen state should land the same way.
    public func hovering(_ id: ID?) -> ListPreview {
        var c = self; c.hovered = id; return c
    }

    /// A copy with the keyboard focus ring frozen on/off (same API-differ-safe
    /// method shape as `hovering`).
    public func showingFocusRing(_ on: Bool = true) -> ListPreview {
        var c = self; c.focusRing = on; return c
    }
}

/// The pointer shape a row vends under `style.showsPointerAffordances`.
/// A package decision type (rather than SwiftUI's `PointerStyle` directly) so
/// the kind-to-shape rule is testable without a pointer. `link` = the click
/// finger (rows AND headers — one hover shape for every actionable row);
/// `grab` = the closed hand held for the whole live pointer lift.
package enum ListPointerAffordance { case link, grab }

public struct ThemedListView<ID: Hashable & Sendable>: View {
    var items: [ListItem<ID>]
    @Binding var selection: Set<ID>
    @Binding var collapsed: Set<ID>          // collapsed-section set: id ∈ set ⇒ that header is collapsed
    @Binding var highlight: ID?
    var style: ThemedListStyle
    @Environment(\.sillPalette) private var ambientPalette
    private let explicitPalette: ResolvedPalette?
    /// Explicit argument > ambient `.sillTheme(_:)` > the process default.
    var palette: ResolvedPalette { explicitPalette ?? ambientPalette ?? pal }
    var onActivate: (ID) -> Void
    var onSelectionChange: (Set<ID>) -> Void
    var onToggleSection: (ID) -> Void
    var onHover: (ID?) -> Void
    var onDrop: (ListCore.DragContext<ID>, ListCore.DropTarget<ID>) -> Void
    var onEmptyAction: (String) -> Void
    var onRowRects: ([ID: CGRect]) -> Void        // per-row viewport frames: hosted hit-test, standalone anchoring
    var emptyActionRow: ((String) -> String?)?
    var query: String
    var noOptionsText: String
    var preview: ListPreview<ID>?
    /// Host pre-validation for drag resolution — consulted by BOTH the pointer
    /// and the keyboard paths before a placement becomes a target. Set via
    /// `dropTargetValidator(_:)`; the default accepts every placement.
    var dropValidate: (ListCore.DragContext<ID>, ListCore.DropTarget<ID>) -> Bool = { _, _ in true }
    /// Host veto over BEGINNING a lift — consulted before a row becomes a drag
    /// source, on the pointer path and the keyboard path alike. Set via
    /// `dragSourceValidator(_:)`; the default lets every enabled row lift.
    var liftValidate: (ID) -> Bool = { _ in true }
    /// What travels with a lifted row. `nil` ⇒ the kit's rule (a section header
    /// carries its section, every other row travels alone). Set via
    /// `dragChunk(_:)`.
    var chunkProvider: ((ID) -> [ID])?
    /// The rows a resolved drop would actually affect, painted as a BAND.
    /// `nil` ⇒ no band (the line/ring affordances only). Set via `dropBand(_:)`.
    var bandProvider: ((ListCore.DropTarget<ID>) -> [ID])?
    /// The insertion line's colour, by row. `nil` ⇒ the theme's `primary`. Set via
    /// `insertionLineInk(_:)`.
    var insertionInkProvider: ((ID) -> HexColor?)?
    /// A right-click on a row or section header. `nil` ⇒ no monitor at all.
    /// Set via `onSecondaryClick(_:)`.
    var secondaryClickAction: ((ID, CGPoint) -> Void)?
    /// Tests only: a helper to use instead of the `@ViewState` one. Set via
    /// `secondaryClickProbe(_:)`.
    var injectedSecondaryClick: ListSecondaryClick<ID>?
    /// Tests only: takes the hover of the installed list. Set via `hoverProbe(_:)`.
    var injectedHover: ListHoverProbe<ID>?

    public init(items: [ListItem<ID>],
                selection: Binding<Set<ID>> = .constant([]),
                collapsed: Binding<Set<ID>> = .constant([]),
                highlight: Binding<ID?> = .constant(nil),
                style: ThemedListStyle = ThemedListStyle(),
                palette: ResolvedPalette? = nil,
                onActivate: @escaping (ID) -> Void = { _ in },
                onSelectionChange: @escaping (Set<ID>) -> Void = { _ in },
                onToggleSection: @escaping (ID) -> Void = { _ in },
                onHover: @escaping (ID?) -> Void = { _ in },
                onDrop: @escaping (ListCore.DragContext<ID>, ListCore.DropTarget<ID>) -> Void = { _, _ in },
                onEmptyAction: @escaping (String) -> Void = { _ in },
                onRowRects: @escaping ([ID: CGRect]) -> Void = { _ in },
                emptyActionRow: ((String) -> String?)? = nil,
                query: String = "",
                noOptionsText: String = "No options",
                preview: ListPreview<ID>? = nil) {
        self.items = items
        self._selection = selection
        self._collapsed = collapsed
        self._highlight = highlight
        self.style = style
        self.explicitPalette = palette
        self.onActivate = onActivate
        self.onSelectionChange = onSelectionChange
        self.onToggleSection = onToggleSection
        self.onHover = onHover
        self.onDrop = onDrop
        self.onEmptyAction = onEmptyAction
        self.onRowRects = onRowRects
        self.emptyActionRow = emptyActionRow
        self.query = query
        self.noOptionsText = noOptionsText
        self.preview = preview
    }

    /// A copy whose drag resolution consults `validate` before offering a
    /// placement — the host's pre-validation seam (e.g. facet's drop
    /// semantics). A rejected placement draws no affordance, joins no
    /// keyboard aim, and never reaches `onDrop`. (A copy-method rather than
    /// an init label: the API differ reads a changed label set as a removal.)
    public func dropTargetValidator(_ validate: @escaping (ListCore.DragContext<ID>, ListCore.DropTarget<ID>) -> Bool) -> Self {
        var copy = self
        copy.dropValidate = validate
        return copy
    }

    /// A copy whose rows may only BEGIN a drag when `validate` accepts their
    /// id — the "not grabbable" a host cannot spell with `isDisabled`, which
    /// is the first flag `ListItem.tapOutcome` consults and so takes the row's
    /// click, hover and selection down with the lift. A vetoed row stays a
    /// full citizen except as a drag source: no ghost, no dimming, no drop
    /// resolution — whether the lift comes from the pointer or from Space.
    /// (A copy-method rather than an init label: the API differ reads a
    /// changed label set as a removal.)
    public func dragSourceValidator(_ validate: @escaping (ID) -> Bool) -> Self {
        var copy = self
        copy.liftValidate = validate
        return copy
    }

    /// A copy whose lifts carry the ids `members` returns for the lifted row —
    /// the host's grouping seam, consulted by BOTH the pointer and the keyboard
    /// path. The default is the kit's rule: a section header carries its whole
    /// section (`ListCore.chunkMemberIDs`), any other row travels alone.
    ///
    /// Returning `[]` for a header lifts that header ALONE, which is the only
    /// way to aim a header at another ROW (`.onto`) — a chunk is forced to
    /// `.reorderBetween` by `resolveDropTarget`, so a host whose header drag
    /// means "trade these two sections' contents" (facet's workspace swap)
    /// could not express it at all. (A copy-method rather than an init label:
    /// the API differ reads a changed label set as a removal.)
    public func dragChunk(_ members: @escaping (ID) -> [ID]) -> Self {
        var copy = self
        copy.chunkProvider = members
        return copy
    }

    /// A copy that paints the rows `members` returns as a filled, outlined BAND
    /// while a drop is aimed at `target` — for a list whose commit is coarser
    /// than a row (facet drops a window into a WORKSPACE, never between two
    /// specific rows). Without it such a list can only draw a 2pt insertion
    /// line, which promises a row-level placement the commit will not honour,
    /// and shrinks "which section am I dropping into" from an area to a line.
    ///
    /// The band replaces the line/ring for its member rows; rows outside it
    /// draw nothing. Returning `[]` falls back to the normal affordance.
    public func dropBand(_ members: @escaping (ListCore.DropTarget<ID>) -> [ID]) -> Self {
        var copy = self
        copy.bandProvider = members
        return copy
    }

    /// A copy that draws the insertion line in the colour `ink` returns, for a list whose
    /// rows each have a colour (wand's `splatoon` tome). `row` is the row that the pointer
    /// is on: the line is at its upper or its lower edge. Where no pointer aims (a keyboard
    /// drag, a drop past the ends), it is the row below the line, or the last row. nil ⇒ the
    /// theme's `primary`. (A copy-method rather than an init label: the API differ reads a
    /// changed label set as a removal.)
    public func insertionLineInk(_ ink: @escaping (_ row: ID) -> HexColor?) -> Self {
        var copy = self
        copy.insertionInkProvider = ink
        return copy
    }

    /// A copy that reports a SECONDARY click (right mouse-down) on an enabled row
    /// or section header: `action(id, screenPoint)`, where `screenPoint` is the
    /// click in AppKit global screen coordinates — where a host opens its context
    /// menu. The target is the row the pointer is over: the one `onHover` last
    /// reported, or, while the rows have no hover (macOS 27 gives none while typing
    /// has hidden the cursor), the row that the click lands on. A right-click on
    /// empty list space, a separator or a disabled row reports nothing.
    /// Observe-only: the event still reaches everything else.
    /// Standalone lists only — a `hosted` list's AppKit host owns the mouse. The
    /// kit changes no state on its own; a host that wants the row highlighted sets
    /// `highlight` itself. (A copy-method rather than an init label: the API
    /// differ reads a changed label set as a removal.)
    public func onSecondaryClick(_ action: @escaping (ID, CGPoint) -> Void) -> Self {
        var copy = self
        copy.secondaryClickAction = action
        return copy
    }

    @ViewState private var selectionAnchor: ID?          // sticky anchor for shift-range
    @ViewState private var hoveredID: ID?                // pointer veil + highlightFollowsHover
    @ViewState private var reportedHoverID: ID?          // last id REPORTED via onHover (rows AND headers) — exit dedup
    /// The row that the last hover edge of the running pointer lift put the pointer over:
    /// `.some(nil)` is none, and nil is no edge yet. See `handleHover`.
    @ViewState private var hoverDuringLift: ID??
    @ViewState private var secondaryClickState = ListSecondaryClick<ID>()   // right-click seam (onSecondaryClick)
    /// The seam's helper: the view's own `@ViewState` instance, or the one a test
    /// injected (an uninstalled view's `@ViewState` hands out a FRESH instance on
    /// every read, so a test could never see the hover it fed).
    private var secondaryClick: ListSecondaryClick<ID> { injectedSecondaryClick ?? secondaryClickState }
    @ViewState private var scrollPos = ScrollPosition(edge: .top)   // frozen-preview + keyboard scroll
    @ViewState private var openedOnHighlight = false     // the first scroll to the highlight is done
    @FocusState private var focused: Bool            // standalone keyboard focus (.onKeyPress)

    // Drag/reorder (M2c) — the live lift + the per-row geometry the pure resolvers consume.
    private struct DragInfo {
        var source: ID; var chunkIDs: [ID]; var target: ListCore.DropTarget<ID>?; var location: CGPoint
        var isKeyboard: Bool = false; var tilt: CGFloat = 0
        /// Where the pointer was in the lifted rows when the drag began, from the leading
        /// edge of the list and the top of the first lifted row. nil for a keyboard lift.
        var grab: CGPoint? = nil
    }
    @ViewState private var dragState: DragInfo?
    /// Whether the drag gesture is running. SwiftUI resets it when the gesture ends,
    /// also when it reports no end: a gesture that is turned off stops without `onEnded`.
    @GestureState private var dragRuns = false
    @ViewState private var dragInputs = ListDragInputs<ID>()        // what the pointer drag reads (see `current`)
    @ViewState private var geomMap: [AnyHashable: CGRect] = [:]     // the rows that are laid out, in the content
    /// Content-space width — the sideways drag-abort boundary (see `pointerDragMoved`).
    @ViewState private var contentWidth: CGFloat = 0
    @ViewState private var dragAim: [ListCore.DropTarget<ID>] = []   // ordered keyboard-drag targets
    @ViewState private var dragAimIndex = 0

    // Themed scroll indicator (t-8649) — the live scroll geometry the knob is
    // computed from, and the show-then-fade activity state.
    private struct ScrollGeom: Equatable {
        var offset: CGPoint; var content: CGSize; var container: CGSize
    }
    @ViewState private var scrollGeom: ScrollGeom?
    @ViewState private var indicatorShown = false
    @ViewState private var indicatorFade: Task<Void, Never>?

    private var metrics: ListMetrics { style.metrics }
    private var visible: [ListItem<ID>] { ListItem.visibleRows(items, collapsed: collapsed) }
    private var effectiveSelection: Set<ID> { preview?.selection ?? selection }
    private var effectiveHighlight: ID? { preview?.highlight ?? highlight }
    /// A frozen `preview` OWNS hover — falling through to the live `hoveredID`
    /// would let a stray pointer contaminate a deterministic capture.
    private var effectiveHovered: ID? { preview != nil ? preview?.hovered : hoveredID }
    /// Same ownership rule for the focus ring: a frozen `preview` decides, live
    /// falls through to the real `@FocusState`.
    private var effectiveFocusRing: Bool { preview != nil ? (preview?.focusRing ?? false) : focused }

    private var scrollAxes: Axis.Set { style.horizontalContentScroll ? [.horizontal, .vertical] : .vertical }

    /// A preview that pins an explicit offset owns the viewport — the follow
    /// scrolls below must not move a deterministically framed capture.
    private var previewPinsScroll: Bool { preview?.scrollX != nil || preview?.scrollY != nil }

    /// The row a drop target is anchored to — what the viewport must show for
    /// the aim to be visible. End-of-list (`between(nil)`) anchors to the last
    /// visible row.
    private var dropTargetAnchor: ID? {
        guard let t = effDropTarget else { return nil }
        switch t.placement {
        case .onto(let id): return id
        case .between(let beforeID): return beforeID ?? visible.last?.id
        }
    }

    /// The effective surface — nil ⇒ vibrancy (host material shows through).
    private var effectiveSurface: NSColor? { style.surfaceColor ?? palette.background }
    private var surfaceIsOpaque: Bool { (effectiveSurface?.alphaComponent ?? 0) >= 1 }
    /// Whether a section header has the window's backdrop behind it (`headerBackdrop`).
    private var headersHaveBackdrop: Bool { !surfaceIsOpaque && palette.vibrancyMaterial != nil }
    /// Whether a pinned section header hides what is under it.
    private var headersHideRows: Bool { surfaceIsOpaque || headersHaveBackdrop }

    /// Zebra parity per row id — the pure `ListCore.zebraParity` rule over the
    /// visible rows (ordinal among `.row`s, resetting at each header).
    private var zebraParity: [ID: Bool] {
        ListCore.zebraParity(rows: visible.map(\.asRow))
    }

    /// Per-row divider leading x, keyed by id — the pure `ListCore.dividerInsets`
    /// rule (only after a `.row`, suppressed above a separator, full-bleed above
    /// a header, else text-x + indent), gated on `style.showsDividers`.
    private var dividerMap: [ID: CGFloat] {
        guard style.showsDividers else { return [:] }
        return dividerInsets(rows: visible.map(\.asRow),
                             textXBase: metrics.rowTextX(style),
                             indentStep: metrics.indentStep)
    }

    private struct RowSection: Identifiable {
        let header: ListItem<ID>?
        let rows: [ListItem<ID>]
        /// The section's header names it, not its position: SwiftUI rebuilds the
        /// rows of a section whose key changes, so a section added above would rebuild
        /// every row below it. Not the bare header id — the header view carries that one
        /// as its scroll target, and `scrollTo(id:)` must not find the section instead.
        enum Key: Hashable { case leading, header(ID) }
        var id: Key { header.map { .header($0.id) } ?? .leading }
    }

    /// Group `visible` into header-led sections (rows before the first header form a
    /// header-less section) so section headers can pin via `.sectionHeaders`.
    private var groupedSections: [RowSection] {
        var result: [RowSection] = []
        var header: ListItem<ID>? = nil
        var rows: [ListItem<ID>] = []
        for item in visible {
            if case .sectionHeader = item.kind {
                if header != nil || !rows.isEmpty { result.append(RowSection(header: header, rows: rows)) }
                header = item; rows = []
            } else {
                rows.append(item)
            }
        }
        if header != nil || !rows.isEmpty { result.append(RowSection(header: header, rows: rows)) }
        return result
    }

    @ViewBuilder private func rowView(_ item: ListItem<ID>, parity: [ID: Bool], opaque: Bool,
                                      dividers: [ID: CGFloat], band: DropBand? = nil) -> some View {
        ThemedListRow(item: item, metrics: metrics, style: style, palette: palette,
                      isSelected: effectiveSelection.contains(item.id),
                      isHighlighted: effectiveHighlight == item.id,
                      isHovered: effectiveHovered == item.id,
                      zebraOdd: parity[item.id] ?? false,
                      surfaceOpaque: opaque,
                      dividerInset: dividers[item.id],
                      isCollapsed: headerIsCollapsed(item),
                      dimmed: dimmedIDs.contains(item.id),
                      drop: rowDrop(item.id, band: band),
                      frozenIconEffect: preview?.hovered == item.id ? preview?.iconEffect : nil)
            .background { headerBackdrop(item) }
            .reportRowGeom(item.id)
            .reportRowRect(item.id)
            .contentShape(Rectangle())
            .modifier(RowPointer(kind: pointerAffordance(for: item)))
            .modifier(StandaloneRowInteraction(active: !style.hosted,
                                               onTap: { handleTap(item) },
                                               onHover: { handleHover(item, $0) }))
            .transition(.opacity.combined(with: .move(edge: .top)))
    }

    /// What a section header of a see-through list over a blur has behind it, so that a
    /// PINNED one hides the rows that scroll under it: the backdrop that the window has
    /// there. Its material takes the place of the window's own pixels under it, the rows
    /// among them, and what shows is the window's ground. On an opaque surface the row
    /// paints that surface. A see-through surface without a material has nothing that
    /// hides a row and looks like the ground: there the rows show through.
    ///
    /// Behind the row and not in it: a lifted header fades, and its ground does not.
    ///
    /// INVARIANT — only the part of the header that is in the viewport has it. A material
    /// that reaches past the window's edge changes the window's own blur near that edge,
    /// though the scroll view cuts it off: while a header pushed another out at the top of
    /// wand's tome, the ground there was up to 9 of 255 levels darker (macOS 27.3).
    @ViewBuilder private func headerBackdrop(_ item: ListItem<ID>) -> some View {
        if case .sectionHeader = item.kind, headersHaveBackdrop {
            GeometryReader { geo in
                let header = CGRect(origin: .zero, size: geo.size)
                let seen = geo.bounds(of: .scrollView).map(header.intersection) ?? header
                if !seen.isEmpty {
                    ThemedBackdropView(palette: palette, in: Rectangle())
                        .frame(width: seen.width, height: seen.height)
                        .offset(x: seen.minX, y: seen.minY)
                }
            }
            .allowsHitTesting(false)
        }
    }

    // MARK: interaction (inert under a frozen `preview` / constant bindings)

    /// A header is collapsed if the binding says so (view-managed) OR its declared Kind
    /// says so (host-managed / prism static). Drives the caret + row visibility.
    private func headerIsCollapsed(_ item: ListItem<ID>) -> Bool {
        if collapsed.contains(item.id) { return true }
        if case let .sectionHeader(_, c) = item.kind { return c == true }
        return false
    }

    /// Reduce Motion collapses sections without animating the row diff.
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// COLLAPSING needs a collapsible header; being TAPPABLE does not. Those were
    /// one guard, so a host that declared a plain header (`collapsed: nil`) lost
    /// the click entirely — while Enter on the same header still activated it,
    /// because `activateHighlight` never consulted the Kind. The decision now
    /// lives in `ListItem.tapOutcome`, which derives each outcome separately, and
    /// the mouse reaches exactly what the keyboard reaches.
    private func handleTap(_ item: ListItem<ID>) {
        let outcome = ListItem<ID>.tapOutcome(kind: item.kind,
                                              isDisabled: item.isDisabled,
                                              selectionMode: style.selectionMode)
        if outcome.togglesSection {
            // Reduce Motion applies the same state change with no row-diff
            // animation: the rows appear/disappear rather than sliding. A nil
            // animation is how SwiftUI spells "do it, don't animate it".
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
                collapsed = toggleSection(item.id, in: collapsed)          // ListCore — animates the row diff + caret
            }
            onToggleSection(item.id)
        }
        if outcome.selects {
            let r = ThemedListSelect.click(id: item.id, current: selection, anchor: selectionAnchor,
                                           mods: currentSelectMods(), selectable: ListItem.selectableIDs(visible))
            selection = r.selection
            selectionAnchor = r.anchor
            onSelectionChange(r.selection)
        }
        if outcome.activates { onActivate(item.id) }
    }

    /// Live keyboard modifiers at click time → pure `SelectMods` (only in `.multiple`;
    /// single/none always resolve as a plain click).
    private func currentSelectMods() -> SelectMods {
        guard style.selectionMode == .multiple else { return [] }
        var mods: SelectMods = []
        let flags = NSEvent.modifierFlags
        if flags.contains(.command) { mods.insert(.command) }
        if flags.contains(.shift) { mods.insert(.shift) }
        return mods
    }

    /// What the list's recognizer does with a right mouse-down at `location` of the
    /// content, or nil where a right-click reports nothing: no seam, a hosted list.
    /// It reports the row there, and nothing on a disabled row or a separator: the
    /// same rows as the hover report.
    private var secondaryPress: ((SecondaryPress.Press, CGPoint) -> Void)? {
        guard secondaryClickAction != nil, !style.hosted else { return nil }
        let seam = secondaryClick
        return { press, location in
            guard let item = current.row(atContentY: location.y), !item.isDisabled else { return }
            if case .separator = item.kind { return }
            seam.press(item.id, press)
        }
    }

    /// The row a right-click would report right now (the hovered enabled row or
    /// header), and whether the seam's monitor is installed — `package` so the
    /// seam is testable without synthesizing a mouse event. A test injects the
    /// helper with `secondaryClickProbe(_:)` first: outside a view hierarchy the
    /// `@ViewState` one does not persist between reads.
    func secondaryClickProbe(_ probe: ListSecondaryClick<ID>) -> Self {
        var copy = self
        copy.injectedSecondaryClick = probe
        return copy
    }
    /// `probe.hover(id, hovering)` is then a hover edge of the installed list's row `id`:
    /// no pointer is over a window that is off the screen, and a hover edge that the test
    /// sends to its own copy of the view reaches none of the installed one's state.
    func hoverProbe(_ probe: ListHoverProbe<ID>) -> Self {
        var copy = self
        copy.injectedHover = probe
        return copy
    }
    package var secondaryClickTarget: ID? { secondaryClick.hovered }
    package var secondaryClickInstalled: Bool { secondaryClick.isInstalled }
    /// Drive the seam as the monitor does for a right mouse-down at `screenPoint`.
    @discardableResult
    package func performSecondaryClick(at screenPoint: CGPoint) -> Bool {
        secondaryClick.bind(secondaryClickAction)
        return secondaryClick.fire(at: screenPoint)
    }

    /// Three independent hover consequences, derived separately: the `onHover`
    /// REPORT covers every enabled, non-separator row — headers included; the
    /// pointer VEIL lights `.row`s only; the menu-model FOLLOW moves the
    /// highlight over `.row`s only. One `guard case .row` used to gate all
    /// three, so a standalone list could not report a header hover at all —
    /// while the hosted path (AppKit tracking → `ListController.setHover`)
    /// reports every kind. That asymmetry is what killed facet's header
    /// hover-preview: same capability, two paths, one silently gated
    /// (t-fyvs's co-riding-gate shape, ak5e/M-header). `package` so the
    /// report rule is testable without synthesizing pointer input.
    package func handleHover(_ item: ListItem<ID>, _ hovering: Bool) {
        if case .separator = item.kind { return }
        guard !item.isDisabled else { return }
        // The pointer of a lift is not hovering: it passes rows, and a scroll brings rows
        // under it. In wand on macOS 27.3 each of them lit up as hovered, and the lifted
        // row lost its own look to them. The last edge is kept for the end of the lift.
        if pointerDragActive {
            if hovering { hoverDuringLift = .some(item.id) }
            else if (hoverDuringLift ?? reportedHoverID) == item.id { hoverDuringLift = .some(nil) }
            return
        }
        let isRow: Bool = { if case .row = item.kind { return true }; return false }()
        if hovering {
            if isRow { hoveredID = item.id }
            reportedHoverID = item.id
            secondaryClick.hovered = item.id                 // the right-click target is what hover reports
            onHover(item.id)
            if style.highlightFollowsHover, isRow { highlight = item.id }    // menu: hover drives the cursor
        } else {
            endHover(of: item.id)
            // highlightFollowsHover keeps the last-lit row on exit (AppKit menu parity) — don't clear highlight
        }
    }

    private func endHover(of id: ID) {
        if hoveredID == id { hoveredID = nil }
        if secondaryClick.hovered == id { secondaryClick.hovered = nil }
        if reportedHoverID == id {
            reportedHoverID = nil
            onHover(nil)
        }
    }

    /// Hover the row that the pointer was over when its lift ended, where the hover
    /// edges of the lift (`hoverDuringLift`) named another one than the row hovered now.
    private func resumeHover() {
        guard let pointed = hoverDuringLift else { return }
        hoverDuringLift = nil
        guard pointed != reportedHoverID else { return }
        if let old = reportedHoverID { endHover(of: old) }
        if let item = visible.first(where: { $0.id == pointed }) { handleHover(item, true) }
    }

    public var body: some View {
        // Re-bind every render so the monitor always calls the CURRENT closure.
        let _ = secondaryClick.bind(secondaryClickAction)
        let _ = injectedHover?.hover = { id, hovering in
            if let item = items.first(where: { $0.id == id }) { handleHover(item, hovering) }
        }
        let _ = dragInputs.latest = .init(items: items, collapsed: $collapsed, style: style,
                                          liftValidate: liftValidate, chunkProvider: chunkProvider,
                                          dropValidate: dropValidate, onDrop: onDrop)
        let parity = zebraParity
        let opaque = surfaceIsOpaque
        let dividers = dividerMap
        let sections = groupedSections
        let band = dropBand
        let line = band == nil ? insertionLine : nil
        ScrollView(scrollAxes) {
            LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                ForEach(sections) { sec in
                    if let header = sec.header {
                        Section {
                            ForEach(sec.rows, id: \.id) { rowView($0, parity: parity, opaque: opaque, dividers: dividers, band: band) }
                        } header: {
                            // Explicit scroll-target identity: a Section header is not a
                            // ForEach child, so without this `.id` the keyboard follow's
                            // `scrollTo(id:)` cannot resolve a header row and silently
                            // no-ops (facet's tree — every row a header — never scrolled).
                            rowView(header, parity: parity, opaque: opaque, dividers: dividers, band: band)
                                .id(header.id)
                        }
                    } else {
                        ForEach(sec.rows, id: \.id) { rowView($0, parity: parity, opaque: opaque, dividers: dividers, band: band) }
                    }
                }
            }
            .frame(maxWidth: style.horizontalContentScroll ? nil : .infinity, alignment: .leading)
            .scrollTargetLayout()
            .gesture(dragGesture, isEnabled: style.draggable)
            // Outermost, so the rows' tap and the drag are asked first. On macOS 26, a
            // recognizer that is on and inside the drag keeps the rows from being dragged:
            // wand's on 26.5 (capsule's `wand` profile, 2026-12-28), and on 26.7.3 those of
            // `testADraggableRowWithTheSeamStillDrags`, with a recognizer on each row.
            .gesture(SecondaryPress(action: secondaryPress))
            .coordinateSpace(.named(themedListContentSpace))
            .background(GeometryReader { geo in
                Color.clear.onChange(of: geo.size.width, initial: true) { _, w in
                    contentWidth = w                   // sideways abort boundary
                }
            })
            .onPreferenceChange(RowGeomPreference.self) { geomMap = $0 }
            .overlay(alignment: .topLeading) { insertionMark(line) }
            .overlay { dragGhostLayer }
        }
        // `.never`, NOT `.hidden`: on the AppKit-backed macOS `ScrollView` the
        // `.hidden` visibility is a no-op — the hosting scroll view keeps a
        // persistent legacy-style `NSScroller` (system grey, and it reserves a
        // 17pt gutter), identical to passing nothing. `.never` is what removes
        // the scroller from the hierarchy. Measured with an `NSHostingView`
        // probe, 2026-08-08 (t-8649) — and guarded by
        // ThemedListScrollIndicatorTests, because this is exactly the shipped
        // regression. The themed replacement is `scrollIndicatorLayer` below.
        .scrollIndicators(.never)
        // Container-level twin of the per-row `RowPointer`: during a live
        // pointer lift the closed hand must survive the gaps BETWEEN rows
        // (separator slots, the blank tail) — the rows' own modifiers can't
        // cover ground they don't occupy.
        .modifier(RowPointer(kind: pointerDragActive
                                && style.showsPointerAffordances
                                ? .grab : nil))
        .scrollPosition($scrollPos)
        .onScrollGeometryChange(for: ScrollGeom.self) { g in
            ScrollGeom(offset: g.contentOffset, content: g.contentSize, container: g.containerSize)
        } action: { _, new in
            scrollGeom = new
            flashScrollIndicators()
            // The follow below hears only of changes, so the row that is lit when the list
            // appears is scrolled to here. Not in `onAppear`: a popup's list appears
            // before it has a size, and a scroll asked for then is lost.
            if !openedOnHighlight, new.container.height > 0 {
                openedOnHighlight = true
                if let h = effectiveHighlight, !previewPinsScroll { scrollPos.scrollTo(id: h) }
            }
        }
        .overlay { scrollIndicatorLayer }
        // The viewport FOLLOWS the keyboard: the cursor and the drop aim scroll
        // into view whichever side moved them — sill's own `.onKeyPress` path or
        // a host driving `highlight` / `preview.dropTarget` from its own key
        // monitor (facet swallows the arrows before `.onKeyPress` can run, so a
        // scroll that lives only inside `moveHighlight` is unreachable for it).
        // `scrollTo(id:)` is the minimal scroll — a no-op for a visible row —
        // so hover-driven highlight (`highlightFollowsHover`) never jiggles, and
        // a mouse drag's target, which sits under the pointer, never fights it.
        .onChange(of: effectiveHighlight) { _, h in
            guard let h, !previewPinsScroll else { return }
            scrollPos.scrollTo(id: h)
        }
        .onChange(of: dropTargetAnchor) { _, anchor in
            guard let anchor, !previewPinsScroll else { return }
            scrollPos.scrollTo(id: anchor)
        }
        .coordinateSpace(.named(themedListViewportSpace))          // hosted hit-test (M3)
        .onPreferenceChange(RowRectPreference.self) { rects in
            onRowRects(Dictionary(uniqueKeysWithValues: rects.compactMap { key, rect in
                (key.base as? ID).map { ($0, rect) }
            }))
        }
        .background(surfaceBackground)
        .focusable(style.takesKeyboardFocus)              // independent of selectionMode (see ThemedListStyle)
        .focused($focused)
        .onKeyPress(.upArrow)   { if keyboardDragging { aimKeyboard(-1) } else { moveHighlight(-1) }; return .handled }
        .onKeyPress(.downArrow) { if keyboardDragging { aimKeyboard(1) }  else { moveHighlight(1) };  return .handled }
        .onKeyPress(.return)    { if keyboardDragging { commitDrag() } else { activateHighlight() }; return .handled }
        .onKeyPress(.escape)    { if keyboardDragging { cancelDrag() } else { highlight = nil }; return .handled }
        .onKeyPress(.space)     {
            if keyboardDragging { commitDrag() }
            else if style.draggable && highlight != nil { liftKeyboard() }
            else { spacePressed() }
            return .handled
        }
        .overlay {
            if effectiveFocusRing {
                RoundedRectangle(cornerRadius: 4).inset(by: 1)   // Radius.sm; matches AppKit managesFirstResponder ring
                    .stroke(Color(nsColor: palette.primary), lineWidth: 2)
            }
        }
        .onChange(of: items.map(\.id)) { reconcileDrag() }
        .onChange(of: dragRuns) { _, runs in
            // A release has committed by now (`onEnded` runs first), so a pointer
            // lift that is still here has no gesture left to end it.
            guard !runs else { return }
            dragInputs.held = nil
            if pointerDragActive { cancelDrag() }
        }
        .onDisappear { secondaryClick.bind(nil) }         // no monitor while off screen
        .onAppear {
            secondaryClick.bind(secondaryClickAction)
            // Freeze a deterministic scroll offset for a static prism capture.
            if let p = preview, p.scrollX != nil || p.scrollY != nil {
                scrollPos.scrollTo(point: CGPoint(x: p.scrollX ?? 0, y: p.scrollY ?? 0))
            }
        }
    }

    // MARK: keyboard navigation (standalone focusable list — .onKeyPress)

    private func moveHighlight(_ delta: Int) {
        let sel = ListItem.selectableIDs(visible)
        guard !sel.isEmpty else { return }
        if style.selectionMode == .multiple, NSEvent.modifierFlags.contains(.shift) {
            let r = extendByKey(current: selection, anchor: selectionAnchor, focus: highlight, delta: delta,
                                selectable: sel, shiftHeld: true, wraps: style.wrapsHighlight)
            selection = r.selection; selectionAnchor = r.anchor; highlight = r.focus
            onSelectionChange(r.selection)
        } else {
            let cur = highlight.flatMap { sel.firstIndex(of: $0) }
            if let next = nextHighlight(current: cur, delta: delta,
                                        selectableIndices: Array(sel.indices), wraps: style.wrapsHighlight) {
                highlight = sel[next]
            }
        }
        // No manual scroll here — the `.onChange(of: effectiveHighlight)` follow
        // covers this path and every host-driven one alike.
    }

    private func activateHighlight() {
        guard let h = highlight else { return }
        if style.selectionMode != .none {
            let r = ThemedListSelect.click(id: h, current: selection, anchor: selectionAnchor,
                                           mods: [], selectable: ListItem.selectableIDs(visible))
            selection = r.selection; selectionAnchor = r.anchor; onSelectionChange(r.selection)
        }
        onActivate(h)
    }

    private func spacePressed() {
        guard let h = highlight else { return }
        if style.selectionMode == .multiple {
            let r = ThemedListSelect.click(id: h, current: selection, anchor: selectionAnchor,
                                           mods: .command, selectable: ListItem.selectableIDs(visible))
            selection = r.selection; selectionAnchor = r.anchor; onSelectionChange(r.selection)
        } else {
            activateHighlight()
        }
    }

    // MARK: drag/reorder (M2c) — geometry produced here, drop math in ListCore

    /// Effective drag state = the frozen `preview` seam (static prism shot) OR the live lift.
    ///
    /// A lift the source validator vetoes must not RENDER either: live it can
    /// never begin (the gesture/keyboard gates), so a frozen `preview` pinning
    /// `dragSource` on a vetoed row would make the bench show a state the
    /// widget cannot reach — a mock, in the t-avbj sense. A chunk-only preview
    /// (no `dragSource`) has no source to judge and passes through.
    private var liftVetoed: Bool {
        guard let s = preview?.dragSource ?? dragState?.source else { return false }
        return !liftValidate(s)
    }
    private var effDragSource: ID? { liftVetoed ? nil : (preview?.dragSource ?? dragState?.source) }
    private var effDragChunk: [ID] { liftVetoed ? [] : (preview?.dragChunk ?? dragState?.chunkIDs ?? []) }
    private var effDropTarget: ListCore.DropTarget<ID>? { liftVetoed ? nil : (preview?.dropTarget ?? dragState?.target) }
    private var dimmedIDs: Set<ID> {
        guard style.draggable || preview != nil else { return [] }
        var s = Set(effDragChunk)
        if let src = effDragSource { s.insert(src) }
        return s
    }
    private func geom(_ id: ID) -> RowGeom? {
        geomMap[AnyHashable(id)].map { RowGeom(yOffset: $0.minY, height: $0.height) }
    }
    /// The sides of the row `id`, where it is laid out.
    private func rowSpan(_ id: ID) -> ClosedRange<CGFloat>? {
        geomMap[AnyHashable(id)].map { $0.minX ... $0.maxX }
    }

    /// The pointer affordance `item` vends — nil is the system arrow. Whether a
    /// live POINTER lift is running (keyboard lifts move no pointer, so they
    /// don't count).
    package var pointerDragActive: Bool {
        dragState.map { !$0.isKeyboard } ?? false
    }

    package func pointerAffordance(for item: ListItem<ID>) -> ListPointerAffordance? {
        Self.pointerAffordance(for: item, style: style,
                               dragActive: pointerDragActive)
    }

    /// The pointer-affordance decision table, static so it is testable without
    /// a live view. Rows and headers are both click targets (link — one hover
    /// shape for every actionable row; the header's old `grabIdle` "grip's
    /// cursor twin" was retired for it, t-1y9q). During a live pointer lift
    /// EVERYTHING — separators and disabled rows included — vends the held
    /// closed hand: the pointer crosses arbitrary rows mid-drag, and any
    /// nil gap would flicker the cursor back to the arrow.
    package static func pointerAffordance(
        for item: ListItem<ID>, style: ThemedListStyle, dragActive: Bool
    ) -> ListPointerAffordance? {
        guard style.showsPointerAffordances else { return nil }
        if dragActive { return .grab }
        guard !item.isDisabled else { return nil }
        switch item.kind {
        case .separator: return nil
        case .sectionHeader, .row: return .link
        }
    }

    /// Whether a lift of `item` may begin — the ONE gate every lift entry
    /// consults (the row that a drag begins on, each move of that drag, and
    /// the keyboard Space lift). `package` so the validator plumbing is
    /// testable without synthesizing input, same as `pointerDropTarget`.
    package func isDragSource(_ item: ListItem<ID>) -> Bool {
        guard style.draggable else { return false }
        if case .separator = item.kind { return false }
        guard !item.isDisabled else { return false }   // headers ARE liftable (they carry their chunk)
        return liftValidate(item.id)
    }

    /// This list with the inputs of its LAST render — what the pointer drag must
    /// resolve and commit against. A gesture's closures hold the view value they
    /// were built with. While each row carried its own `DragGesture`, macOS 26 kept
    /// delivering it to a row that had left the list, and there `self.items` was the
    /// list as it was before the change (`ThemedListDragLivenessTests`). macOS 27
    /// gives the list's one gesture new closures at each render (measured on 27.3);
    /// macOS 26 is not measured, so the drag reads its inputs here.
    private var current: Self {
        guard let inputs = dragInputs.latest else { return self }
        var list = self
        list.items = inputs.items
        list._collapsed = inputs.collapsed
        list.style = inputs.style
        list.liftValidate = inputs.liftValidate
        list.chunkProvider = inputs.chunkProvider
        list.dropValidate = inputs.dropValidate
        list.onDrop = inputs.onDrop
        return list
    }

    /// Whether the row `id` is in the list and may still be a drag source.
    private func canLift(_ id: ID) -> Bool {
        items.first { $0.id == id }.map(isDragSource) ?? false
    }

    /// The ONE drag gesture, on the stack of rows and not on each row. `LazyVStack` lets
    /// go of a row that has left the viewport, and SwiftUI ends the gesture of a row that
    /// is gone, with no `onEnded` (macOS 27.3 and 26.7.3): a lift that scrolled its own
    /// row away stopped there, and dropped nothing (`ThemedListLongDragTests`). The
    /// stack stays.
    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .named(themedListContentSpace))
            .updating($dragRuns) { _, runs, _ in runs = true }
            .onChanged { value in
                let list = current
                if let id = list.heldRow(of: value) { list.pointerDragMoved(id, to: value.location) }
            }
            .onEnded { value in
                let list = current
                if let id = list.heldRow(of: value) { list.pointerDragEnded(id) }
                dragInputs.held = nil
            }
    }

    /// The row that the drag `value` began on, where that row may be lifted. Found once for
    /// each drag: the rows move under the place where it began.
    private func heldRow(of value: DragGesture.Value) -> ID? {
        if let held = dragInputs.held, held.start == value.startLocation { return held.row }
        let row = row(atContentY: value.startLocation.y).flatMap { isDragSource($0) ? $0.id : nil }
        dragInputs.held = (value.startLocation, row)
        return row
    }

    /// The visible rows and the place of each in the content, from the heights of the
    /// rows before it. Not the measured places (`geomMap`): `LazyVStack` lays out only
    /// the rows near the viewport, and the pointer of a lift also aims at the others.
    private var rowPlaces: (rows: [ListItem<ID>], geom: [RowGeom]) {
        let rows = visible
        var y: CGFloat = 0
        return (rows, rows.map { item in
            let height = item.laidOutHeight(metrics)
            defer { y += height }
            return RowGeom(yOffset: y, height: height)
        })
    }

    /// `y` of the content, as `places` has it. A section header that is pinned to the top
    /// of the viewport is drawn away from its place, over other rows: a point on it is
    /// that point of the header in its place.
    private func placedY(_ y: CGFloat, in places: (rows: [ListItem<ID>], geom: [RowGeom])) -> CGFloat {
        for (item, place) in zip(places.rows, places.geom) {
            guard case .sectionHeader = item.kind, let drawn = geom(item.id),
                  abs(drawn.yOffset - place.yOffset) > 0.5,
                  y >= drawn.yOffset, y < drawn.yOffset + drawn.height else { continue }
            return place.yOffset + y - drawn.yOffset
        }
        return y
    }

    /// The row at `y` of the content.
    private func row(atContentY y: CGFloat) -> ListItem<ID>? {
        let places = rowPlaces
        return rowIndex(atDocY: placedY(y, in: places), geom: places.geom).map { places.rows[$0] }
    }

    private func pointerDragMoved(_ id: ID, to location: CGPoint) {
        guard canLift(id) else {
            // The gesture outlives its row, so a cancelled lift must not start again.
            if dragState?.source == id { cancelDrag() }
            return
        }
        // A lift this gesture did not start is over: a keyboard lift, or a pointer
        // lift whose mouse-up never arrived. Continuing it would commit ITS source.
        if keyboardDragging || dragState?.source != id {
            cancelDrag()
            dragState = DragInfo(source: id, chunkIDs: chunkIDs(for: id), target: nil, location: location)
            dragState?.grab = grab(of: id, at: location)
        }
        var ds = dragState!
        // Lean into the sideways motion, the way a held card does. Smoothed
        // against the previous frame so a jittery pointer doesn't flutter it.
        let dx = location.x - ds.location.x
        ds.tilt = max(-7, min(7, ds.tilt * 0.6 + dx * 0.8))
        ds.location = location
        // The SIDEWAYS abort zone: a pointer dragged more than the
        // escape margin past the list's left/right edge resolves no
        // target (release does nothing) — the vertical twin lives in
        // `resolveDropTarget`. Flicking a lift off the list is the
        // one way to abandon a mouse drag, so the affordances must
        // disappear out there rather than promise the clamped edge.
        if location.x < -dropEscapeMargin || location.x > contentWidth + dropEscapeMargin {
            ds.target = nil
        } else {
            let places = rowPlaces
            ds.target = pointerDropTarget(atDocY: placedY(location.y, in: places), source: ds.source,
                                          chunkIDs: ds.chunkIDs, geom: places.geom)
        }
        dragState = ds
    }

    private func pointerDragEnded(_ id: ID) {
        guard !keyboardDragging, dragState?.source == id else { return }
        if canLift(id) { commitDrag() } else { cancelDrag() }
    }

    /// Hold a live lift to the rows that are left after `items` changed: a lift
    /// whose source is gone ends, and one whose target is gone stops aiming there.
    private func reconcileDrag() {
        guard var ds = dragState else { return }
        guard canLift(ds.source) else { cancelDrag(); return }
        ds.chunkIDs = chunkIDs(for: ds.source)
        if ds.isKeyboard {
            dragAim = kbDragAim(from: ds.source, chunkIDs: ds.chunkIDs)
            dragAimIndex = dragAim.firstIndex { $0 == ds.target }
                ?? max(0, min(dragAimIndex, dragAim.count - 1))
            ds.target = dragAim.isEmpty ? nil : dragAim[dragAimIndex]
        } else if let target = ds.target, !isOffered(target, to: ds) {
            ds.target = nil                    // the next move resolves a new one
        }
        dragState = ds
    }

    private func isOffered(_ target: ListCore.DropTarget<ID>, to ds: DragInfo) -> Bool {
        let anchor: ID?
        switch target.placement {
        case .onto(let id): anchor = id
        case .between(let beforeID): anchor = beforeID
        }
        if let anchor, !visible.contains(where: { $0.id == anchor }) { return false }
        guard !isInsideChunk(target.placement, source: ds.source, rows: visible.map(\.asRow),
                             chunkIDs: ds.chunkIDs) else { return false }
        return dropValidate(dragContext(ds), target)
    }

    private func dragContext(_ ds: DragInfo) -> ListCore.DragContext<ID> {
        ListCore.DragContext(sourceID: ds.source,
                             memberIDs: ds.chunkIDs.isEmpty ? [ds.source] : ds.chunkIDs)
    }

    // MARK: drop affordance — the ring and the band are computed PER ROW (each row draws
    // relative to itself; no cross-row geometry), and the line is the list's (`insertionMark`).

    // SwiftUI drag ghost — follows the pointer during a live lift; REPLACES the AppKit
    // DragGhost child window (an in-bounds overlay, so it's screencaptureable + no window).
    //
    // It carries the LIFTED ROWS THEMSELVES, not a label for them: the rows are
    // already here as `ListItem`s, so re-rendering them through `ThemedListRow` is
    // both cheaper and truer than the text chip that used to stand in for them —
    // and unlike a bitmap snapshot it re-themes and re-scales for free.
    //
    // It also reads the `eff*` seam like every other drag affordance. Reading
    // `dragState` directly and refusing to draw under a `preview` is what kept it
    // out of prism's four drag cells since M2c: the bench rendered the dimming and
    // the insertion line but never once the ghost, so no capture could show it
    // regressing.

    /// How many lifted rows the card shows before collapsing the rest into `+N`.
    private var ghostRowCap: Int { 4 }

    /// The rows the lift is carrying, in visible order. A chunk lift may name only
    /// its members (prism's chunk cells do), so the chunk alone is enough.
    private var ghostItems: [ListItem<ID>] {
        var ids = Set(effDragChunk)
        if let src = effDragSource { ids.insert(src) }
        guard !ids.isEmpty else { return [] }
        return visible.filter { ids.contains($0.id) }
    }

    /// The row the card is pinned to when there is no pointer to follow.
    private var ghostAnchor: ID? { effDragSource ?? effDragChunk.first }

    /// The source row's top in content space, summed from the metrics rather than
    /// read out of `geomMap` — the frozen `preview` path has to place the ghost on
    /// the FIRST render pass, before any preference has propagated.
    private func metricRowTop(_ id: ID) -> CGFloat? {
        var y: CGFloat = 0
        for item in visible {
            if item.id == id { return y }
            y += item.laidOutHeight(metrics)
        }
        return nil
    }

    /// The lifted rows that the card shows, and how many it only counts.
    private var ghostContent: (shown: [ListItem<ID>], hidden: Int) {
        let all = ghostItems
        return (Array(all.prefix(ghostRowCap)), max(0, all.count - ghostRowCap))
    }

    /// `DragInfo.grab` of the lift of `source` that begins at `location`. A source that
    /// the card only counts stands at its end.
    private func grab(of source: ID, at location: CGPoint) -> CGPoint {
        let above = ghostContent.shown.prefix { $0.id != source }.reduce(0) { $0 + $1.laidOutHeight(metrics) }
        let top = geom(source)?.yOffset ?? metricRowTop(source) ?? location.y
        return CGPoint(x: location.x, y: location.y - top + above)
    }

    /// A pointer lift follows the pointer. A keyboard lift and a frozen `preview` have
    /// none, so the card parks just below the row it lifted — the pose a real lift
    /// settles into.
    private func ghostCentre(in size: CGSize) -> CGPoint? {
        // x is clamped at the placement site (`dragGhostLayer`), where the card's
        // width is known — the raw pointer x returned here may sit anywhere.
        if let ds = dragState, !ds.isKeyboard { return ds.location }
        guard preview != nil || keyboardDragging, let src = ghostAnchor, let top = metricRowTop(src),
              let first = ghostItems.first
        else { return nil }
        return CGPoint(x: size.width / 2,
                       y: top + first.laidOutHeight(metrics) / 2 + 22)
    }

    @ViewBuilder private func ghostCard(width: CGFloat) -> some View {
        let ground = Color(nsColor: palette.background ?? .windowBackgroundColor)
        let rows = ghostRows.frame(width: width, alignment: .leading)
        let card = Group {
            if style.highlightsDragGhost {
                // The ground is for a wash and for a header, which cover nothing.
                let rounded = style.roundedSelection
                rows.background(RoundedRectangle(cornerRadius: rounded ? metrics.roundedRadius : 0).fill(ground)
                    .padding(.horizontal, rounded ? metrics.roundedHInset : 0))
                    // One shadow for the card; without it each text and row casts its own.
                    .compositingGroup()
            } else {
                rows.background(ground)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(nsColor: palette.primary), lineWidth: 1))
            }
        }
        .shadow(color: .black.opacity(0.3), radius: 6, y: 2)
        // A group is not drawn to the same pixels when it leans, so only where it is needed.
        if style.dragGhostOpacity == 1 {
            card
        } else {
            card.compositingGroup().opacity(style.dragGhostOpacity)
        }
    }

    @ViewBuilder private var ghostRows: some View {
        let (shown, hidden) = ghostContent
        VStack(alignment: .leading, spacing: 0) {
            ForEach(shown, id: \.id) { item in
                ThemedListRow(item: item, metrics: metrics, style: style, palette: palette,
                              isSelected: false, isHighlighted: style.highlightsDragGhost,
                              surfaceOpaque: true)
            }
            if hidden > 0 {
                Text("+\(hidden)")
                    .font(Font(metrics.font(.badge, in: palette) as CTFont))
                    .foregroundColor(Color(nsColor: palette.onPrimary(1)))
                    .padding(.horizontal, 7).frame(height: ghostCountHeight)
                    .background(Capsule().fill(Color(nsColor: palette.primary)))
                    .padding(.horizontal, metrics.leadingInset).padding(.bottom, ghostCountGap)
            }
        }
    }
    private var ghostCountHeight: CGFloat { 16 * metrics.scale }
    private var ghostCountGap: CGFloat { 6 }
    private var ghostHeight: CGFloat {
        let (shown, hidden) = ghostContent
        return shown.reduce(hidden > 0 ? ghostCountHeight + ghostCountGap : 0) { $0 + $1.laidOutHeight(metrics) }
    }

    /// The point of the card that stays under the pointer, where it is not the middle.
    private func heldPoint(cardWidth: CGFloat, listWidth: CGFloat) -> UnitPoint? {
        guard style.holdsDragGhostWhereGrabbed, let grab = dragState?.grab else { return nil }
        return UnitPoint(x: (grab.x - (listWidth - cardWidth) / 2) / cardWidth, y: grab.y / ghostHeight)
    }

    @ViewBuilder private var dragGhostLayer: some View {
        if !ghostItems.isEmpty {
            GeometryReader { proxy in
                if let centre = ghostCentre(in: proxy.size) {
                    let width = max(120, proxy.size.width - 2 * style.dragGhostInset)
                    let held = heldPoint(cardWidth: width, listWidth: proxy.size.width)
                    ghostCard(width: width)
                        .scaleEffect(style.dragGhostScale, anchor: held ?? .center)
                        .rotationEffect(.degrees(style.tiltsDragGhost ? Double(dragState?.tilt ?? 0) : 0),
                                        anchor: held ?? .center)
                        .position(held.map {
                            CGPoint(x: centre.x + (0.5 - $0.x) * width, y: centre.y + (0.5 - $0.y) * ghostHeight)
                        } ?? CGPoint(x: ghostClampedX(centre.x, ghostWidth: width * style.dragGhostScale,
                                                      contentWidth: proxy.size.width),
                                     y: centre.y))
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }
            }
        }
    }

    // MARK: keyboard drag (lift / aim / commit / cancel — ThemedList handleDragKey)

    private var keyboardDragging: Bool { dragState?.isKeyboard == true }

    private func liftKeyboard() {
        // The same source gate as the pointer path: a host can drive `highlight`
        // from its own key monitor, so the cursor CAN sit on a row the kit's own
        // ↑↓ (which walks selectable ids) would never reach — disabled or vetoed.
        guard style.draggable, let h = highlight,
              let item = visible.first(where: { $0.id == h }), isDragSource(item) else { return }
        let chunk = kbChunk(for: h)
        dragAim = kbDragAim(from: h, chunkIDs: chunk)
        dragAimIndex = 0
        dragState = DragInfo(source: h, chunkIDs: chunk, target: dragAim.first, location: .zero, isKeyboard: true)
    }

    // The two drag-resolution paths, lifted out of the gesture/keypress
    // closures so the validator plumbing is testable without synthesizing
    // input (package = the ThemedListDropValidatorTests seam).

    /// The validated target a pointer at `docY` resolves to — the single
    /// resolution the mouse drag uses per move.
    package func pointerDropTarget(atDocY docY: CGFloat, source: ID, chunkIDs: [ID],
                                   geom: [RowGeom]) -> ListCore.DropTarget<ID>? {
        resolveDropTarget(atDocY: docY, source: source, rows: visible.map(\.asRow),
                          geom: geom, mode: style.dragMode, chunkIDs: chunkIDs,
                          validate: dropValidate)
    }

    /// The ids a keyboard lift of `h` carries (the section chunk, or none).
    package func kbChunk(for h: ID) -> [ID] { chunkIDs(for: h) }

    /// What a lift of `id` carries — the host's `dragChunk(_:)` provider when
    /// set, else the kit's rule (`chunkMemberIDs`: a header carries its section,
    /// every other row returns []). ONE rule for the pointer and the keyboard:
    /// the two used to compute it separately, which is how a header could lift
    /// under one path and not the other.
    package func chunkIDs(for id: ID) -> [ID] {
        if let chunkProvider { return chunkProvider(id) }
        return chunkMemberIDs(forHeader: id, rows: visible.map(\.asRow))
    }

    /// The ordered keyboard-drag aim a lift of `h` cycles through.
    package func kbDragAim(from h: ID, chunkIDs: [ID]) -> [ListCore.DropTarget<ID>] {
        dragCandidates(source: h, rows: visible.map(\.asRow), mode: style.dragMode,
                       chunkIDs: chunkIDs, validate: dropValidate)
    }

    private func aimKeyboard(_ delta: Int) {
        guard keyboardDragging, !dragAim.isEmpty else { return }
        dragAimIndex = max(0, min(dragAim.count - 1, dragAimIndex + delta))
        dragState?.target = dragAim[dragAimIndex]
    }

    private func commitDrag() {
        if let ds = dragState, let target = ds.target { onDrop(dragContext(ds), target) }
        cancelDrag()
    }

    private func cancelDrag() {
        dragState = nil; dragAim = []; dragAimIndex = 0
        resumeHover()
    }

    /// The band a drop paints, resolved ONCE per render (the body hands the same
    /// value to every row): the member set plus its first/last row in VISIBLE
    /// order. Visible order — not the host array's order — decides which row
    /// draws the top edge and which the bottom.
    package struct DropBand {
        package var members: Set<ID>
        package var first: ID?
        package var last: ID?
    }

    package var dropBand: DropBand? {
        guard let target = effDropTarget, let bandProvider else { return nil }
        let members = Set(bandProvider(target))
        guard !members.isEmpty else { return nil }
        let ordered = visible.map(\.id).filter { members.contains($0) }
        guard !ordered.isEmpty else { return nil }
        return DropBand(members: members, first: ordered.first, last: ordered.last)
    }

    /// The colour of the insertion line, where the host gave one.
    private var insertionInk: NSColor? {
        guard let insertionInkProvider, let target = effDropTarget,
              case let .between(beforeID) = target.placement,
              let row = pointedRow ?? beforeID ?? visible.last?.id else { return nil }
        return insertionInkProvider(row).map { NSColor($0) }
    }

    /// The pointed row, when `insertionLineStaysInPointedRow` puts the line along its lower
    /// edge: the drop is aimed at the gap below it. nil ⇒ the kit's own place for the line.
    private var rowAboveInsertionLine: ID? {
        guard style.insertionLineStaysInPointedRow, case let .between(beforeID) = effDropTarget?.placement,
              let row = pointedRow else { return nil }
        let ids = visible.map(\.id)
        guard let i = ids.firstIndex(of: row), beforeID == (i + 1 < ids.count ? ids[i + 1] : nil) else { return nil }
        return row
    }

    /// The row under the pointer of a lift.
    private var pointedRow: ID? {
        if let preview { return preview.hovered }
        guard let ds = dragState, !ds.isKeyboard else { return nil }
        return row(atContentY: ds.location.y)?.id
    }

    package func rowDrop(_ id: ID, band: DropBand? = nil) -> RowDrop? {
        guard let target = effDropTarget else { return nil }
        // A band OWNS the affordance for its rows: the line/ring would otherwise
        // draw a second, finer promise on top of the area the drop really hits.
        if let band {
            guard band.members.contains(id) else { return nil }
            if band.first == id { return band.last == id ? .bandSolo : .bandTop }
            return band.last == id ? .bandBottom : .bandBody
        }
        if case let .onto(tid) = target.placement, id == tid { return .onto }
        return nil                                     // the line of a gap is the list's
    }

    /// The line of the drop, where no band has the affordance: along the upper edge of
    /// the row below the gap, or along the lower edge of the pointed row
    /// (`rowAboveInsertionLine`) or of the last row, which has the gap at the list's end.
    package var insertionLine: ListInsertionLine<ID>? {
        guard case let .between(beforeID) = effDropTarget?.placement else { return nil }
        let isBar = !effDragChunk.isEmpty, above = rowAboveInsertionLine
        if let beforeID, above == nil { return ListInsertionLine(row: beforeID, isBelow: false, isBar: isBar) }
        return (above ?? visible.last?.id).map { ListInsertionLine(row: $0, isBelow: true, isBar: isBar) }
    }

    /// `line`, drawn where its row is.
    @ViewBuilder private func insertionMark(_ line: ListInsertionLine<ID>?) -> some View {
        if let line, let at = place(of: line) {
            ListInsertionMark(isBar: line.isBar, inset: style.insertionLineInset, textX: at.textX,
                              ink: Color(nsColor: insertionInk ?? palette.primary),
                              y: at.y, span: style.horizontalContentScroll ? rowSpan(line.row) : nil,
                              hiddenAbove: headersHideRows ? at.hiddenAbove : nil)
        }
    }

    /// Where `line` is in the content: its upper edge, where the text of its row starts,
    /// and the lower edge of a section header that is pinned over rows. nil for a row that
    /// is not in the list. A header that is pinned to the top of the viewport is drawn
    /// away from its place: its own line is where it is drawn.
    private func place(of line: ListInsertionLine<ID>) -> (y: CGFloat, textX: CGFloat, hiddenAbove: CGFloat?)? {
        let places = rowPlaces
        guard let index = places.rows.firstIndex(where: { $0.id == line.row }) else { return nil }
        var edge = places.geom[index], hiddenAbove: CGFloat?
        for (item, place) in zip(places.rows, places.geom) {
            guard case .sectionHeader = item.kind, let drawn = geom(item.id),
                  abs(drawn.yOffset - place.yOffset) > 0.5 else { continue }
            if item.id == line.row { edge = drawn } else { hiddenAbove = drawn.yOffset + drawn.height }
        }
        let height = line.isBar ? ListInsertionMark.barHeight : ListInsertionMark.lineHeight
        let indent = CGFloat(max(0, places.rows[index].indentLevel)) * metrics.indentStep
        return (line.isBelow ? edge.yOffset + edge.height - height : edge.yOffset,
                metrics.rowTextX(style) + indent, hiddenAbove)
    }

    // MARK: themed scroll indicator (t-8649) — the SwiftUI replacement for the
    // suppressed native `NSScroller`. Geometry comes from `scrollKnob` (pure,
    // ListCore); this layer only paints. `muted` is the knob role — the same
    // "subtle chrome on every theme" convention as the AppKit `ThemedScroller`
    // facet used before the SwiftUI migration. Overlay-style: no track, no
    // reserved gutter, pills float over the content's trailing/bottom edge.

    private var indicatorThickness: CGFloat { 6 }
    private var indicatorEdgeMargin: CGFloat { 3 }

    /// Visible while the viewport moves (then fades), or PERSISTENTLY under a
    /// preview that pins a scroll offset — a static prism capture has no
    /// scroll activity, so activity-gating would make the knob unshowable.
    private var indicatorVisible: Bool { indicatorShown || previewPinsScroll }

    @ViewBuilder private var scrollIndicatorLayer: some View {
        if style.showsScrollIndicators, indicatorVisible, let g = scrollGeom {
            let ink = Color(nsColor: palette.muted)
            ZStack(alignment: .topLeading) {
                Color.clear
                if let v = scrollKnob(content: g.content.height,
                                      viewport: g.container.height,
                                      offset: g.offset.y) {
                    Capsule().fill(ink)
                        .frame(width: indicatorThickness, height: v.length)
                        .offset(x: g.container.width - indicatorThickness - indicatorEdgeMargin,
                                y: v.offset)
                }
                if style.horizontalContentScroll,
                   let h = scrollKnob(content: g.content.width,
                                      viewport: g.container.width,
                                      offset: g.offset.x) {
                    Capsule().fill(ink)
                        .frame(width: h.length, height: indicatorThickness)
                        .offset(x: h.offset,
                                y: g.container.height - indicatorThickness - indicatorEdgeMargin)
                }
            }
            .allowsHitTesting(false)
            .transition(.opacity)
        }
    }

    /// Show the pills now, and (re)arm the fade-out. Any frozen `preview` opts
    /// out: activity there is layout noise, and a deterministic capture either
    /// pins a scroll offset (→ persistent knob) or shows no knob at all.
    private func flashScrollIndicators() {
        guard style.showsScrollIndicators, preview == nil else { return }
        indicatorShown = true
        indicatorFade?.cancel()
        indicatorFade = Task { @MainActor in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.35)) { indicatorShown = false }
        }
    }

    @ViewBuilder private var surfaceBackground: some View {
        // opaque ⇒ paint the surface; nil / translucent ⇒ .clear so a host material shows through (vibrancy)
        if let surface = effectiveSurface, surface.alphaComponent >= 1 {
            Color(nsColor: surface)
        } else {
            Color.clear
        }
    }
}

/// Clamp the drag ghost's centre x so the card stays inside the list — the
/// ghost is an in-bounds overlay clipped by the scroll viewport, so a raw
/// pointer x (the pointer usually grabs a row's left half) would shear the
/// card off at the edge. A card wider than the content pins to centre
/// (the lower bound wins). Pure; `package` for the unit test.
package func ghostClampedX(_ x: CGFloat, ghostWidth: CGFloat,
                           contentWidth: CGFloat) -> CGFloat {
    let half = ghostWidth / 2
    return min(max(x, half), max(half, contentWidth - half))
}
