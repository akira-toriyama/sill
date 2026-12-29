// ThemeKitUI — drag/reorder support for `ThemedListView` (#17b M2c). The view PRODUCES
// per-row geometry (`RowGeom`) that the pure `ListCore` DnD resolvers consume
// (resolveDropTarget / dragCandidates / chunkMemberIDs) — all drop math stays pure. The
// affordances (onto ring / between line / section bar / source dim) + the drag ghost are
// SwiftUI overlays keyed off the drag state; the ghost REPLACES the AppKit DragGhost child
// window (policy-safe AppKit reduction — a standalone list's ghost stays in-bounds).

import SwiftUI
import ListCore

/// Collects each row's frame in the list's content coordinate space, reduced into a map
/// the DnD resolvers + affordance overlays read. Keyed by `AnyHashable` because a
/// `PreferenceKey` can't be generic over the list's `ID`.
struct RowGeomPreference: PreferenceKey {
    static var defaultValue: [AnyHashable: CGRect] { [:] }
    static func reduce(value: inout [AnyHashable: CGRect], nextValue: () -> [AnyHashable: CGRect]) {
        value.merge(nextValue()) { _, new in new }
    }
}

/// The named coordinate space the geometry + the drag gesture both measure in.
let themedListContentSpace = "themedList.content"

/// Collects each row's frame in the list's VIEWPORT space (fixed to the ScrollView,
/// NOT the scrolling content) so a non-key AppKit popup host can hit-test a `mouseUp`
/// / `mouseMoved` point back to a row id (#17b M3 `hosted` mode). Scrolled-off rows
/// land outside the viewport bounds, so a point-in-rect test naturally excludes them.
/// `AnyHashable`-keyed (a `PreferenceKey` can't be generic over `ID`), remapped to
/// `ID` at the collection site.
struct RowRectPreference: PreferenceKey {
    static var defaultValue: [AnyHashable: CGRect] { [:] }
    static func reduce(value: inout [AnyHashable: CGRect], nextValue: () -> [AnyHashable: CGRect]) {
        value.merge(nextValue()) { _, new in new }
    }
}

/// The named coordinate space anchored to the ScrollView viewport (M3 hit-testing).
let themedListViewportSpace = "themedList.viewport"

/// The drop affordance a single row draws (relative to ITSELF — no cross-row geometry).
/// The line of a `.between` drop is not one of them: the list draws it
/// (`ListInsertionMark`).
package enum RowDrop: Equatable {
    case onto                       // rounded ring + faint fill on the target row
    // The BAND (host-declared via `dropBand(_:)`): the rows a coarse-granularity
    // drop actually affects, painted as one filled + outlined area. Split by
    // position so the outline closes at the ends and the middle stays open —
    // one row's overlay can't know its neighbours.
    case bandTop                    // fill + top/leading/trailing edge
    case bandBody                   // fill + leading/trailing edge
    case bandBottom                 // fill + bottom/leading/trailing edge
    case bandSolo                   // fill + the whole outline (a one-row band)
}

extension View {
    /// Report a row's geometry into `RowGeomPreference` under `id`.
    func reportRowGeom<ID: Hashable>(_ id: ID) -> some View {
        background(
            GeometryReader { geo in
                Color.clear.preference(key: RowGeomPreference.self,
                                       value: [AnyHashable(id): geo.frame(in: .named(themedListContentSpace))])
            }
        )
    }

    /// Report a row's VIEWPORT-space frame into `RowRectPreference` under `id`.
    ///
    /// Unconditional. This used to be gated on `style.hosted`, which quietly made
    /// one flag decide two unrelated things: whether the host drives click/hover
    /// AND whether row rects exist at all. A standalone list that wants to anchor
    /// something to a row — facet's hover thumbnails — then had no way to ask for
    /// rects without also surrendering its tap and hover gestures (`hosted` turns
    /// `StandaloneRowInteraction` off), so the previews silently never appeared.
    /// Publishing always costs one more `GeometryReader` per VISIBLE row on top of
    /// `reportRowGeom`, which is already unconditional — the gate saved a second
    /// copy of a cost the list was paying regardless.
    func reportRowRect<ID: Hashable>(_ id: ID) -> some View {
        background(
            GeometryReader { geo in
                Color.clear.preference(key: RowRectPreference.self,
                                       value: [AnyHashable(id): geo.frame(in: .named(themedListViewportSpace))])
            }
        )
    }
}

/// The row's SwiftUI tap + hover — installed only for a STANDALONE list. A `hosted`
/// popup (combo/menu) drives activation + hover from the host's AppKit `mouseUp` /
/// tracking area instead, so the SwiftUI gestures are omitted to avoid double-firing
/// and the non-key-panel tick slip (#17b M3).
struct StandaloneRowInteraction: ViewModifier {
    let active: Bool
    let onTap: () -> Void
    let onHover: (Bool) -> Void
    func body(content: Content) -> some View {
        if active {
            content.onTapGesture(perform: onTap).onHover(perform: onHover)
        } else {
            content
        }
    }
}

/// Vend the pointer shape a row's affordance calls for (`ListPointerAffordance`,
/// decided by `ThemedListView.pointerAffordance(for:)`); `nil` leaves the system
/// arrow. `grab` (`.grabActive`, the closed hand) rides BOTH the rows and
/// the list container during a live lift — the container catches the gaps
/// between rows, the rows out-specify the container (innermost pointer style
/// wins), and together the hand never flickers mid-drag. macOS honours a
/// pointer style only while the app is ACTIVE — over a non-activating panel at
/// rest this is a no-op, the OS limit the AppKit predecessor accepted (its
/// `NSCursor.set()` was the same silent no-op there).
///
/// INVARIANT — `body` must stay BRANCH-FREE (`pointerStyle(_:)` takes an
/// Optional; map `kind` into it). A `@ViewBuilder` branch over `kind` puts the
/// wrapped subtree inside `_ConditionalContent`, so the very first drag tick
/// (`dragState` set → the container call-site's kind flips nil → `.grab`)
/// re-identifies everything under it — including the stack of rows holding the
/// live `DragGesture`, whose `.onEnded` then never fires: the lift stays grabbed
/// forever (t-1y9q regression).
/// `RowPointerIdentityTests` pins this at the mechanism level.
struct RowPointer: ViewModifier {
    let kind: ListPointerAffordance?
    func body(content: Content) -> some View {
        content.pointerStyle(kind.map { $0 == .link ? .link : .grabActive })
    }
}

/// Attach a hover tooltip only when the row vends one (`ThemedListRow.helpText`)
/// — `.help("")` still registers an empty tip, so absence must be structural.
struct OptionalHelp: ViewModifier {
    let text: String?
    @ViewBuilder func body(content: Content) -> some View {
        if let text { content.help(text) } else { content }
    }
}

/// The line of a `.between` drop: the row that it runs along, at which of that row's
/// edges, and whether it is the bar of a chunk.
package struct ListInsertionLine<ID: Hashable & Sendable>: Equatable {
    package var row: ID
    package var isBelow: Bool
    package var isBar: Bool
}

/// The insertion line, drawn ONCE by the list over its rows, and moved from gap to gap.
/// While each row drew the line of its own edge, a line that moved was one view that
/// went and another that came. macOS 27 takes the layer of the view that went out of
/// the layer tree later than it puts the layer of the other in, and a frame in between
/// showed both lines (27.3: 60 of 156 frames of a drag that scrolls wand's tome). One
/// view has one layer, which is in one place.
///
/// INVARIANT — one view for every place and every row: no branch over where the line
/// is. `ThemedListInsertionLineTests` holds that its layer stays the same one.
struct ListInsertionMark: View {
    let isBar: Bool
    /// `ThemedListStyle.insertionLineInset`.
    let inset: CGFloat?
    /// Where the text of the line's row starts: the line without an inset starts there.
    let textX: CGFloat
    let ink: Color
    /// The upper edge of the line, in the content.
    let y: CGFloat
    /// The sides of the line's row, where the rows are not as wide as the list
    /// (`horizontalContentScroll`).
    let span: ClosedRange<CGFloat>?
    /// The lower edge of a section header that is pinned over the line's row: a row
    /// draws under that header, and so does its line.
    let hiddenAbove: CGFloat?

    var body: some View {
        mark
            .frame(width: span.map { $0.upperBound - $0.lowerBound })
            .offset(x: span?.lowerBound ?? 0, y: y)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .clipShape(Below(y: hiddenAbove))
            .allowsHitTesting(false)
    }

    @ViewBuilder private var mark: some View {
        if isBar {
            Rectangle().fill(ink).frame(height: Self.barHeight)       // coarse full-bleed chunk bar
        } else if let inset {
            Capsule().fill(ink).frame(height: Self.lineHeight)
                .padding(.horizontal, inset)
        } else {
            Rectangle().fill(ink).frame(height: Self.lineHeight)
                .padding(.leading, textX)
                .overlay(alignment: .leading) {
                    Circle().fill(ink).frame(width: 6, height: 6)
                        .offset(x: textX - 3)
                }
        }
    }

    static var lineHeight: CGFloat { 2 }
    static var barHeight: CGFloat { 3 }

    /// Everything from `y` down, also past the bounds: the dot of a line at the list's
    /// end reaches below its last row. nil is everything.
    private struct Below: Shape {
        let y: CGFloat?
        func path(in rect: CGRect) -> Path {
            let far: CGFloat = 100_000
            return Path(CGRect(x: -far, y: y ?? -far, width: 2 * far + rect.width, height: 2 * far + rect.height))
        }
    }
}

/// A `ThemedListView`'s inputs as of its last render, for the pointer drag
/// (`ThemedListView.current`). A reference, because the closures that read it
/// may be those of an earlier render. It holds the inputs and not the view: the
/// view's `@ViewState` storage owns this object, so that would be a retain cycle.
@MainActor
final class ListDragInputs<ID: Hashable & Sendable> {
    struct Values {
        var items: [ListItem<ID>]
        var collapsed: Binding<Set<ID>>
        var style: ThemedListStyle
        var liftValidate: (ID) -> Bool
        var chunkProvider: ((ID) -> [ID])?
        var dropValidate: (DragContext<ID>, DropTarget<ID>) -> Bool
        var onDrop: (DragContext<ID>, DropTarget<ID>) -> Void
    }
    var latest: Values?
    /// The drag that is running: where it began, and the row that it lifts.
    var held: (start: CGPoint, row: ID?)?
}

/// Tests only: the hover of a row of an installed `ThemedListView`
/// (`ThemedListView.hoverProbe(_:)`).
@MainActor
final class ListHoverProbe<ID: Hashable & Sendable> {
    /// Set by the list at each render.
    var hover: ((ID, Bool) -> Void)?
}

/// Attach a drag gesture only when the cell is a live drag source (so non-draggable cells
/// keep their plain tap/hover handling untouched). `ThemedGridView`'s; the list has one
/// gesture for all its rows (`ThemedListView.dragGesture`).
struct OptionalDrag<G: Gesture>: ViewModifier {
    let active: Bool
    let gesture: G
    @ViewBuilder func body(content: Content) -> some View {
        if active { content.gesture(gesture) } else { content }
    }
}
