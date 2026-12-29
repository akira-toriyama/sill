// prism — ThemeKitUI List bench. `ThemedListView` is now the SwiftUI-NATIVE themed
// list (#17b M2) — no longer an NSViewRepresentable over the AppKit widget. It draws
// straight into the per-theme grid and IS captured by prism's single-window
// screencapture. The specimens prove the coverage the kit was designed for, each in
// its own theme:
//   1. facet-tree shape  — 2-line sticky section headers, single-select (wash + bar),
//      role-typed badges, dividers.
//   2. wand-tome shape    — `.solidAccent` hover (opaque primary + onPrimary ink),
//      rounded selection, `.none` select, mono url secondary, shortcut / chevron trailing.
//   3. dense single-line  — `.compact` density, mixed trailing, a disabled row, an
//      `.error` tint row.
// The frozen `ListPreview` seam pins selection / highlight / scroll for a deterministic
// static shot. prism never imports an app's View — mock data shapes drawn by the real
// kit, so the bench can't drift from facet / wand.
//
// The drag layer (cells 4-7) + animated collapse (cell 8) + multi-select (cell 12) are
// all LIVE-interactive here — click / ⌘⇧-click / drag a row to exercise them.

import SwiftUI
import AppKit
import Palette
import PaletteKit
import ThemeKit
import ThemeKitUI
import ListCore          // DropTarget<ID> (the String typealias died with the AppKit widget)

// MARK: - Mock image helpers (pre-resolved NSImages — the kit parses no SF name)

/// A template Phosphor glyph (the kit tints it to a role at draw — facet app
/// icons, badge symbols, the disclosure caret).
@MainActor private func glyph(_ name: String, _ pt: CGFloat = 16) -> NSImage? {
    phosphorImage(name, pt: pt)   // a Phosphor slug → template NSImage
}

/// A SOLID-COLOUR glyph (non-template) — a stand-in favicon, so the `.solidAccent`
/// no-knockout path (a colour image draws as-is on the primary fill) is exercised.
@MainActor private func favicon(_ name: String, _ color: NSColor, _ pt: CGFloat = 16) -> NSImage? {
    guard let base = phosphorImage(name, pt: pt) else { return nil }
    let img = NSImage(size: base.size)
    img.lockFocus()
    color.set()
    base.draw(in: NSRect(origin: .zero, size: base.size))
    NSRect(origin: .zero, size: base.size).fill(using: .sourceAtop)
    img.unlockFocus()
    img.isTemplate = false
    return img
}

/// Build a `ThemedListStyle` inline (the kit's config value type is assign-based).
private func makeStyle(_ configure: (inout ThemedListStyle) -> Void) -> ThemedListStyle {
    var s = ThemedListStyle(); configure(&s); return s
}

@MainActor private func facetItems() -> [ThemeKitUI.ListItem<String>] {
    func win(_ id: String, _ icon: String, _ app: String, _ title: String, _ badges: [Badge]) -> ThemeKitUI.ListItem<String> {
        ThemeKitUI.ListItem(id: id, image: glyph(icon, 18), primary: app, secondary: title, badges: badges)
    }
    let minGlyph = glyph("minus", 10)
    return [
        ThemeKitUI.ListItem(id: "wsA", primary: "Workspace A",
                 kind: .sectionHeader(subtitle: "3 windows")),
        win("w1", "compass", "Safari", "GitHub — akira-toriyama/sill",
            [Badge("⌘3", role: .primary), Badge("Space 2")]),
        win("w2", "hammer", "Xcode", "ThemedList.swift — Edited",
            [Badge("⌘2", role: .primary), Badge("min", symbol: minGlyph, role: .secondary)]),
        win("w3", "terminal-window", "Terminal", "prism — swift build",
            [Badge("⌘1", role: .primary)]),
        ThemeKitUI.ListItem(id: "wsB", primary: "Workspace B",
                 kind: .sectionHeader(subtitle: "2 windows")),
        win("w4", "note", "Notes", "memo.md", [Badge("hidden", role: .neutral)]),
        win("w5", "music-note", "Music", "Focus playlist", [Badge("⌘5", role: .primary)]),
    ]
}

@MainActor private func wandItems(_ p: ResolvedPalette) -> [ThemeKitUI.ListItem<String>] {
    func site(_ id: String, _ color: NSColor, _ title: String, _ url: String,
              _ trailing: TrailingAccessory) -> ThemeKitUI.ListItem<String> {
        ThemeKitUI.ListItem(id: id, image: favicon("globe", color, 16), primary: title,
                 secondary: url, secondaryMono: true, trailing: trailing)
    }
    return [
        site("s1", p.primary,   "GitHub",        "github.com/akira-toriyama",     .shortcut("⌘1")),
        site("s2", p.secondary, "Hacker News",   "news.ycombinator.com",          .shortcut("⌘2")),
        site("s3", p.error,     "MDN Web Docs",  "developer.mozilla.org/en-US",   .chevron),
        site("s4", p.muted,     "Swift Forums",  "forums.swift.org/c/evolution",  .chevron),
    ]
}

@MainActor private func denseItems() -> [ThemeKitUI.ListItem<String>] {
    [
        ThemeKitUI.ListItem(id: "cut",   primary: "Cut",          trailing: .shortcut("⌘X")),
        ThemeKitUI.ListItem(id: "copy",  primary: "Copy",         trailing: .shortcut("⌘C")),
        ThemeKitUI.ListItem(id: "paste", primary: "Paste",        trailing: .shortcut("⌘V")),
        ThemeKitUI.ListItem(id: "dup",   primary: "Duplicate",    trailing: .chevron),
        ThemeKitUI.ListItem(id: "del",   primary: "Delete",       trailing: .shortcut("⌘⌫"), tint: .error),
        ThemeKitUI.ListItem(id: "off",   primary: "Unavailable",  isDisabled: true),
    ]
}

// A plain reorder list (no headers) for the `.between` insertion-line affordance.
@MainActor private func reorderItems() -> [ThemeKitUI.ListItem<String>] {
    [
        ThemeKitUI.ListItem(id: "r1", image: glyph("number-circle-one"),   primary: "First task"),
        ThemeKitUI.ListItem(id: "r2", image: glyph("number-circle-two"),   primary: "Second task"),
        ThemeKitUI.ListItem(id: "r3", image: glyph("number-circle-three"), primary: "Third task"),
        ThemeKitUI.ListItem(id: "r4", image: glyph("number-circle-four"),  primary: "Fourth task"),
    ]
}

// A GENERIC sectioned list (no facet vocabulary) for the chunk-reorder demo: two
// short single-line sections so a lifted chunk AND the section insertion bar both
// frame in one static shot. Proves the chunk widget is app-agnostic, not facet-shaped.
@MainActor private func chunkItems() -> [ThemeKitUI.ListItem<String>] {
    func task(_ id: String, _ title: String) -> ThemeKitUI.ListItem<String> {
        ThemeKitUI.ListItem(id: id, image: glyph("circle", 14), primary: title)
    }
    return [
        ThemeKitUI.ListItem(id: "today", primary: "Today", kind: .sectionHeader()),
        task("t1", "Draft the proposal"),
        task("t2", "Review pull requests"),
        ThemeKitUI.ListItem(id: "later", primary: "Later", kind: .sectionHeader()),
        task("l1", "Plan the release"),
        task("l2", "Write the changelog"),
    ]
}

// Two glyph-marked section kinds (facet: funnel = matched / tray = holding) —
// the emphasized one shows the glyph riding the title ink into the accent.
@MainActor private func glyphHeaderItems() -> [ThemeKitUI.ListItem<String>] {
    [
        ThemeKitUI.ListItem(id: "m", image: glyph("funnel", 14), primary: "Matched",
                            kind: .sectionHeader(subtitle: "2 windows")).emphasized(),
        ThemeKitUI.ListItem(id: "m1", image: glyph("compass", 18), primary: "Safari",
                            secondary: "GitHub — pull requests"),
        ThemeKitUI.ListItem(id: "m2", image: glyph("hammer", 18), primary: "Xcode",
                            secondary: "ThemedListRow.swift"),
        ThemeKitUI.ListItem(id: "h", image: glyph("tray", 14), primary: "Holding",
                            kind: .sectionHeader(subtitle: "1 window")),
        ThemeKitUI.ListItem(id: "h1", image: glyph("note", 18), primary: "Notes",
                            secondary: "memo.md"),
    ]
}

// Badges whose labels are longer than any pill should be: the cap
// (`ListMetrics.badgeMaxText`) truncates the LABEL so the row's title keeps its
// text budget. Before the cap the cluster — which is `.fixedSize()` and never
// compresses — could eat the whole primary line, so a host that wanted readable
// words was pushed into dropping the words for glyphs.
@MainActor private func cappedBadgeItems() -> [ThemeKitUI.ListItem<String>] {
    [
        ThemeKitUI.ListItem(id: "b1", image: glyph("note"), primary: "Notes",
                            secondary: "memo.md",
                            badges: [Badge("scratchpad:inbox-2026", role: .secondary)]),
        ThemeKitUI.ListItem(id: "b2", image: glyph("music-note"), primary: "Music",
                            secondary: "Focus playlist",
                            badges: [Badge("master", role: .primary), Badge("sticky", role: .secondary)]),
    ]
}

// A nested tree: collapsible section headers at varying `indentLevel` + indented
// rows. Shows the indent steps (level 1 / 2), the disclosure caret (▾ / ▸), and — with
// a live `collapsed` binding — animated collapse: clicking a header rotates its caret
// and animates its child rows in/out (ListCore.toggleSection + flattenVisible). All
// child rows are PRESENT; the kit hides the collapsed ones via the binding.
@MainActor private func treeItems() -> [ThemeKitUI.ListItem<String>] {
    [
        ThemeKitUI.ListItem(id: "proj", primary: "Project",
                 kind: .sectionHeader(subtitle: "4 items", collapsed: false)),
        ThemeKitUI.ListItem(id: "readme", image: glyph("file-text", 16), primary: "README.md", indentLevel: 1),
        ThemeKitUI.ListItem(id: "src", primary: "src",
                 kind: .sectionHeader(collapsed: false), indentLevel: 1),
        ThemeKitUI.ListItem(id: "f1", image: glyph("file-code", 16), primary: "ThemedList.swift", indentLevel: 2),
        ThemeKitUI.ListItem(id: "f2", image: glyph("file-code", 16), primary: "ThemedMenu.swift", indentLevel: 2),
        ThemeKitUI.ListItem(id: "build", primary: "build",
                 kind: .sectionHeader(collapsed: false), indentLevel: 1),
        ThemeKitUI.ListItem(id: "b1", image: glyph("file-code", 16), primary: "Debug",   indentLevel: 2),
        ThemeKitUI.ListItem(id: "b2", image: glyph("file-code", 16), primary: "Release", indentLevel: 2),
        ThemeKitUI.ListItem(id: "archive", primary: "Archive", kind: .sectionHeader(collapsed: false)),
        ThemeKitUI.ListItem(id: "a1", image: glyph("file-text", 16), primary: "2024.zip", indentLevel: 1),
        ThemeKitUI.ListItem(id: "a2", image: glyph("file-text", 16), primary: "2023.zip", indentLevel: 1),
    ]
}

// Long titles that overflow a narrow pane — for the horizontalContentScroll demo
// (the row extends past the clip and scrolls sideways rather than truncating).
@MainActor private func longItems() -> [ThemeKitUI.ListItem<String>] {
    func r(_ id: String, _ icon: String, _ title: String, _ sub: String) -> ThemeKitUI.ListItem<String> {
        ThemeKitUI.ListItem(id: id, image: glyph(icon, 16), primary: title, secondary: sub, secondaryMono: true,
                 badges: [Badge("⌘\(id.suffix(1))", role: .primary)])
    }
    return [
        r("1", "safari",   "akira-toriyama/sill — ThemedList.swift (Edited)", "github.com/akira-toriyama/sill/blob/main/Sources/ThemeKit/ThemedList.swift"),
        r("2", "hammer",   "prism — the visual bench for the whole widget kit",  "file:///Volumes/workspace/github.com/akira-toriyama/sill/Sources/prism"),
        r("3", "terminal", "swift build -c release && swift test --parallel",     "~/workspace/github.com/akira-toriyama/sill"),
    ]
}

// A launcher whose rows each have an ink of their own (wand's `splatoon` tome). The
// `.primary` tint bar and badge follow the row's accent as its highlight fill does.
@MainActor private func accentItems() -> [ThemeKitUI.ListItem<String>] {
    func r(_ id: String, _ icon: String, _ title: String, _ ink: UInt32) -> ThemeKitUI.ListItem<String> {
        ThemeKitUI.ListItem(id: id, image: glyph(icon, 18), primary: title,
                            badges: [Badge("ink", role: .primary)], tint: .primary)
            .accented(HexColor(ink))
    }
    return [r("i1", "compass", "Browser", 0xF02D7D), r("i2", "note", "Notes", 0x19D719),
            r("i3", "music-note", "Music", 0xFFB400), r("i4", "hammer", "Build", 0x4B32E6)]
}

// The rows of wand's tome with the look it had before it used the kit's list: a quiet
// "(no items)" under a row that puts white on an ink the kit would put black on.
@MainActor private func ownLookItems(_ p: ResolvedPalette) -> [ThemeKitUI.ListItem<String>] {
    [
        ThemeKitUI.ListItem(id: "app", image: glyph("note", 18), primary: "TextEdit", isDisabled: true),
        ThemeKitUI.ListItem(id: "rows", primary: "Rows", kind: .sectionHeader()),
        ThemeKitUI.ListItem(id: "caption", image: glyph("compass", 18), primary: "Caption", secondary: "a second line")
            .accented(HexColor(0xFF6000), ink: HexColor(0xFFFFFF)),
        ThemeKitUI.ListItem(id: "plain", image: glyph("hammer", 18), primary: "Plain")
            .accented(nil, ink: HexColor(0xFFFFFF)),
        ThemeKitUI.ListItem(id: "none", primary: "(no items)").disabled(ink: HexColor(0x808080, 0.5)),
    ]
}

private func ownLookStyle() -> ThemedListStyle {
    makeStyle {
        $0.density = .compact; $0.selectionMode = .none; $0.selectionInk = .solidAccent; $0.roundedSelection = true
        $0.sizes = [\.twoLineRow: 38, \.twoLineTop: 4, \.lineGap: 1, \.header1: 22, \.headerInset: 13,
                    \.headerTracking: 0, \.roundedRadius: 5]
        $0.types = [.sectionHeader: TypeToken(10, .semibold), .secondaryBody: TypeToken(11, .regular)]
        $0.accentSecondaryStrength = 0.85
        $0.draggable = true; $0.showsReorderGrip = false
        $0.highlightsDragGhost = true; $0.tiltsDragGhost = false; $0.insertionLineInset = 7
        $0.insertionLineStaysInPointedRow = true; $0.liftedRowOpacity = 0.5
        $0.dragGhostInset = 0; $0.dragGhostScale = 5 / 6; $0.dragGhostOpacity = 0.9
        $0.holdsDragGhostWhereGrabbed = true; $0.dragMode = .reorderBetween
    }
}

// A menu's rows, with icons and a mark greyer than the titles.
@MainActor private func vibrantItems() -> [ThemeKitUI.ListItem<String>] {
    let grey = HexColor(0x7C7C7C)
    return [
        ThemeKitUI.ListItem(id: "rows", primary: "Rows", kind: .sectionHeader()),
        ThemeKitUI.ListItem(id: "a", image: glyph("compass", 18), primary: "Caption", secondary: "a second line",
                            trailing: .shortcut("⌘R")).inkingImages(leading: grey),
        ThemeKitUI.ListItem(id: "rule", primary: "", kind: .separator),
        ThemeKitUI.ListItem(id: "b", image: glyph("hammer", 18), primary: "More",
                            trailing: .custom(glyph("caret-right", 12)!)).inkingImages(leading: grey, trailing: grey),
        ThemeKitUI.ListItem(id: "none", primary: "(no items)", isDisabled: true),
    ]
}

// Rows whose icon plays when the pointer comes onto them.
@MainActor private func iconEffectItems() -> [ThemeKitUI.ListItem<String>] {
    [
        ThemeKitUI.ListItem(id: "bounce", image: glyph("compass", 18), primary: "bounce").animatingIcon(.bounce),
        ThemeKitUI.ListItem(id: "pulse", image: glyph("compass", 18), primary: "pulse").animatingIcon(.pulse),
        ThemeKitUI.ListItem(id: "still", image: glyph("compass", 18), primary: "no effect"),
    ]
}

// A flat file list for the multi-select demo (⌘ toggle · ⇧ range · ⌘A all).
@MainActor private func multiItems() -> [ThemeKitUI.ListItem<String>] {
    func f(_ id: String, _ t: String) -> ThemeKitUI.ListItem<String> {
        ThemeKitUI.ListItem(id: id, image: glyph("file-text", 16), primary: t)
    }
    return [f("m1", "Introduction"), f("m2", "Getting Started"), f("m3", "Configuration"),
            f("m4", "Theming"), f("m5", "Widgets"), f("m6", "Migration")]
}

struct MockList: View, ShowcaseBench {
    var cellSpacing: CGFloat { 6 }
    let p: ResolvedPalette
    // Live collapse state for the tree cell — clicking a header animates via this binding.
    @ViewState private var treeCollapsed: Set<String> = ["build", "archive"]
    // Live multi-selection (⌘/⇧-click to change) — starts with a 3-row range selected.
    @ViewState private var multiSelection: Set<String> = ["m2", "m3", "m4"]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("ThemeKitUI · List — the SwiftUI-NATIVE themed list (#17b M2). facet-tree shape (sticky 2-line headers · badges · single-select), wand-tome shape (solidAccent · rounded · mono url · shortcut/chevron), and a dense menu-style list. Middle rows: the additive drag layer (default-off) — lifted row dims under a drop-onto ring or a between insertion-line; chunk drag lifts a header + its rows as one unit with a full-width section insertion bar and a 2×3 grip on draggable headers (lifted row dims, drop-onto ring, insertion line, chunk section bar). 4th row: hierarchy — indentLevel shifts content right (selection wash stays full-bleed) + collapsible section headers (▾/▸; click to animate). Bottom row: highlightStyle .outline (keyboard cursor ring ≠ filled selection), zebra (parity resets per section), horizontalContentScroll (long titles scroll sideways, never truncated).")
                .font(sysFont(9, weight: .semibold, design: .monospaced))
                .foregroundColor(Color(nsColor: p.muted))
                .fixedSize(horizontal: false, vertical: true)

            HStack(alignment: .top, spacing: 20) {
                cell("facet tree · sticky headers · single-select") {
                    ThemedListView(items: facetItems(),
                                   style: makeStyle { $0.selectionMode = .single; $0.showsDividers = true },
                                   palette: p,
                                   preview: ListPreview(selection: ["w2"], scrollY: 30))
                    .frame(width: 320, height: 188)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8)
                        .stroke(Color(nsColor: p.border), lineWidth: 1))
                }

                cell("wand tome · solidAccent · no-select") {
                    ThemedListView(items: wandItems(p),
                                   style: makeStyle { $0.selectionMode = .none; $0.selectionInk = .solidAccent; $0.roundedSelection = true },
                                   palette: p,
                                   preview: ListPreview(highlight: "s2"))
                    .frame(width: 300, height: 188)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8)
                        .stroke(Color(nsColor: p.border), lineWidth: 1))
                }

                cell("dense · compact · menu-style") {
                    ThemedListView(items: denseItems(),
                                   style: makeStyle { $0.density = .compact },
                                   palette: p,
                                   preview: ListPreview(highlight: "copy"))
                    .frame(width: 220, height: 188)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8)
                        .stroke(Color(nsColor: p.border), lineWidth: 1))
                }
                Spacer(minLength: 0)
            }

            HStack(alignment: .top, spacing: 20) {
                cell("drag · drop-onto (facet tree) · w3 → Workspace B") {
                    ThemedListView(items: facetItems(),
                                   style: makeStyle { $0.selectionMode = .single; $0.showsDividers = true; $0.draggable = true; $0.dragMode = .dropOnto },
                                   palette: p,
                                   preview: ListPreview(scrollY: 120, dragSource: "w3",
                                                        dropTarget: DropTarget(placement: .onto(id: "wsB"))))
                    .frame(width: 320, height: 188)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8)
                        .stroke(Color(nsColor: p.border), lineWidth: 1))
                }

                cell("drag · reorder (insertion line) · before 'Third task'") {
                    ThemedListView(items: reorderItems(),
                                   style: makeStyle { $0.draggable = true; $0.dragMode = .reorderBetween },
                                   palette: p,
                                   preview: ListPreview(dragSource: "r1",
                                                        dropTarget: DropTarget(placement: .between(beforeID: "r3"))))
                    .frame(width: 300, height: 140)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8)
                        .stroke(Color(nsColor: p.border), lineWidth: 1))
                }
                Spacer(minLength: 0)
            }

            HStack(alignment: .top, spacing: 20) {
                // The pointer veil, which no cell could show until `ListPreview`
                // learned to freeze hover. The row is also SELECTED because the
                // wash only paints on a selected row (ThemedListRow :356).
                cell("hover · pointer veil on the selected row") {
                    ThemedListView(items: reorderItems(),
                                   style: makeStyle { $0.selectionMode = .single; $0.showsDividers = true },
                                   palette: p,
                                   preview: ListPreview(selection: ["r2"]).hovering("r2"))
                    .frame(width: 300, height: 140)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8)
                        .stroke(Color(nsColor: p.border), lineWidth: 1))
                }

                cell("hover · the same row, pointer away (the reference shot)") {
                    ThemedListView(items: reorderItems(),
                                   style: makeStyle { $0.selectionMode = .single; $0.showsDividers = true },
                                   palette: p,
                                   preview: ListPreview(selection: ["r2"]))
                    .frame(width: 300, height: 140)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8)
                        .stroke(Color(nsColor: p.border), lineWidth: 1))
                }

                // showsHoverFill (t-ak5e): the flat per-row hover a click-target
                // tree draws on ANY row — r2 keeps its selection wash untouched
                // while unselected r3 lights `hover` under the pointer. Default
                // (off) is the two cells to the left: hover only tints a
                // SELECTED wash.
                cell("hover fill · showsHoverFill lights the UNSELECTED row under the pointer") {
                    ThemedListView(items: reorderItems(),
                                   style: makeStyle { $0.selectionMode = .single; $0.showsDividers = true; $0.showsHoverFill = true },
                                   palette: p,
                                   preview: ListPreview(selection: ["r2"]).hovering("r3"))
                    .frame(width: 300, height: 140)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8)
                        .stroke(Color(nsColor: p.border), lineWidth: 1))
                }
                Spacer(minLength: 0)
            }

            HStack(alignment: .top, spacing: 20) {
                cell("drag · chunk reorder (facet) · header + its windows lift as one") {
                    ThemedListView(items: facetItems(),
                                   style: makeStyle { $0.selectionMode = .single; $0.showsDividers = true; $0.draggable = true },
                                   palette: p,
                                   preview: ListPreview(scrollY: 0, dragChunk: ["wsA", "w1", "w2", "w3"]))
                    .frame(width: 320, height: 188)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8)
                        .stroke(Color(nsColor: p.border), lineWidth: 1))
                }

                cell("drag · chunk reorder (generic sections) · section insertion bar") {
                    ThemedListView(items: chunkItems(),
                                   style: makeStyle { $0.selectionMode = .single; $0.showsDividers = true; $0.draggable = true },
                                   palette: p,
                                   preview: ListPreview(dropTarget: DropTarget(placement: .between(beforeID: "today")),
                                                        dragChunk: ["later", "l1", "l2"]))
                    .frame(width: 300, height: 188)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8)
                        .stroke(Color(nsColor: p.border), lineWidth: 1))
                }
                Spacer(minLength: 0)
            }

            // The three restoration seams (t-h3rv): a host can now say WHICH row
            // is the active one, WHAT a lift carries, and WHICH rows a coarse
            // drop really lands in — each of which a consuming app was otherwise
            // forced to fake in its own draw code (facet: a ● glued to the title
            // string, a header that could only reorder, a 2pt line standing in
            // for a whole workspace).
            HStack(alignment: .top, spacing: 20) {
                cell("emphasis · the ACTIVE section header (accent + semibold)") {
                    ThemedListView(items: facetItems().map { $0.id == "wsB" ? $0.emphasized() : $0 },
                                   style: makeStyle { $0.selectionMode = .single; $0.showsDividers = true },
                                   palette: p,
                                   // scrollY parks the emphasized wsB header mid-cell (a plain
                                   // wsA pinned above it for contrast) — at scrollY 0 the row
                                   // sits exactly on the 188pt clip edge and the cell shows
                                   // nothing of its subject.
                                   preview: ListPreview(selection: ["w4"], scrollY: 120))
                    .frame(width: 320, height: 188)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8)
                        .stroke(Color(nsColor: p.border), lineWidth: 1))
                }

                cell("drop band · the destination SECTION, not a 2pt promise") {
                    // The commit is section-granular (a window joins a WORKSPACE),
                    // so the affordance is the area. Compare with the insertion
                    // line two rows up: same drag, honest granularity.
                    ThemedListView(items: facetItems(),
                                   style: makeStyle { $0.selectionMode = .single; $0.showsDividers = true; $0.draggable = true },
                                   palette: p,
                                   preview: ListPreview(scrollY: 120, dragSource: "w1",
                                                        dropTarget: DropTarget(placement: .onto(id: "wsB"))))
                    .dropBand { target in
                        if case .onto(let id) = target.placement, id == "wsB" { return ["wsB", "w4", "w5"] }
                        return []
                    }
                    .frame(width: 320, height: 188)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8)
                        .stroke(Color(nsColor: p.border), lineWidth: 1))
                }
                Spacer(minLength: 0)
            }

            // The drag-source veto (t-jzbf): "cannot be grabbed" WITHOUT `isDisabled`,
            // which would take the row's click, hover and selection down with the
            // lift. Both cells freeze the SAME lift on r2; the veto cell stays inert
            // — no dim, no ghost — because the preview seam routes through the same
            // gate the live gesture and Space lift use, so the bench cannot show a
            // lift the widget would refuse to begin.
            HStack(alignment: .top, spacing: 20) {
                cell("drag source veto · the same frozen lift on r2 draws NOTHING (still clickable)") {
                    ThemedListView(items: reorderItems(),
                                   style: makeStyle { $0.selectionMode = .single; $0.showsDividers = true; $0.draggable = true; $0.dragMode = .reorderBetween },
                                   palette: p,
                                   preview: ListPreview(selection: ["r2"], dragSource: "r2"))
                    .dragSourceValidator { $0 != "r2" }
                    .frame(width: 300, height: 140)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8)
                        .stroke(Color(nsColor: p.border), lineWidth: 1))
                }

                cell("drag source veto · reference: no veto, the lift dims r2 + shows the ghost") {
                    ThemedListView(items: reorderItems(),
                                   style: makeStyle { $0.selectionMode = .single; $0.showsDividers = true; $0.draggable = true; $0.dragMode = .reorderBetween },
                                   palette: p,
                                   preview: ListPreview(selection: ["r2"], dragSource: "r2"))
                    .frame(width: 300, height: 140)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8)
                        .stroke(Color(nsColor: p.border), lineWidth: 1))
                }
                Spacer(minLength: 0)
            }

            // t-q6ay display seams: a STANDING dim that keeps the row selected and
            // interactive (isDimmed — facet's hidden windows; isDisabled would take
            // click/hover/selection/AX down with the ink), and the header KIND
            // glyph read from the same `ListItem.image` seam the rows use
            // (facet: funnel = matched / tray = holding; the header branch used
            // to drop the image on the floor).
            HStack(alignment: .top, spacing: 20) {
                cell("dimmed · parked rows fade but keep selection + interactivity") {
                    ThemedListView(items: reorderItems().map { ["r2", "r4"].contains($0.id) ? $0.dimmed() : $0 },
                                   style: makeStyle { $0.selectionMode = .single; $0.showsDividers = true },
                                   palette: p,
                                   preview: ListPreview(selection: ["r2"]))
                    .frame(width: 300, height: 140)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8)
                        .stroke(Color(nsColor: p.border), lineWidth: 1))
                }

                cell("header glyph · the KIND mark joins the header (emphasized = accent)") {
                    ThemedListView(items: glyphHeaderItems(),
                                   style: makeStyle { $0.selectionMode = .single; $0.showsDividers = true },
                                   palette: p)
                    .frame(width: 300, height: 188)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8)
                        .stroke(Color(nsColor: p.border), lineWidth: 1))
                }
                Spacer(minLength: 0)
            }

            HStack(alignment: .top, spacing: 20) {
                cell("badge · a long label truncates at the cap (the title keeps its budget)") {
                    ThemedListView(items: cappedBadgeItems(),
                                   style: makeStyle { $0.selectionMode = .single; $0.showsDividers = true },
                                   palette: p)
                    .frame(width: 320, height: 110)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8)
                        .stroke(Color(nsColor: p.border), lineWidth: 1))
                }
                Spacer(minLength: 0)
            }

            HStack(alignment: .top, spacing: 20) {
                cell("tree · indent + collapsible sections (click a header → animates ▾ / ▸)") {
                    ThemedListView(items: treeItems(),
                                   collapsed: $treeCollapsed,
                                   style: makeStyle { $0.selectionMode = .single; $0.showsDividers = true },
                                   palette: p,
                                   preview: ListPreview(selection: ["f1"]))
                    .frame(width: 320, height: 224)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8)
                        .stroke(Color(nsColor: p.border), lineWidth: 1))
                }
                Spacer(minLength: 0)
            }

            HStack(alignment: .top, spacing: 20) {
                cell("highlight .outline (cursor) ≠ selection (fill)") {
                    ThemedListView(items: facetItems(),
                                   style: makeStyle { $0.selectionMode = .single; $0.highlightStyle = .outline },
                                   palette: p,
                                   preview: ListPreview(selection: ["w1"], highlight: "w2"))
                    .frame(width: 320, height: 150)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8)
                        .stroke(Color(nsColor: p.border), lineWidth: 1))
                }

                cell("outline cursor parked ON a section header") {
                    // The cursor walks headers (seed row, h/l section jumps) —
                    // the ring must be visible there too, not `.row`-only.
                    ThemedListView(items: facetItems(),
                                   style: makeStyle { $0.selectionMode = .single; $0.highlightStyle = .outline },
                                   palette: p,
                                   preview: ListPreview(selection: ["w1"], highlight: "wsA"))
                    .frame(width: 320, height: 150)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8)
                        .stroke(Color(nsColor: p.border), lineWidth: 1))
                }

                cell("zebra · alternating rows (resets per section)") {
                    ThemedListView(items: facetItems(),
                                   style: makeStyle { $0.zebra = true; $0.selectionMode = .none },
                                   palette: p)
                    .frame(width: 300, height: 150)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8)
                        .stroke(Color(nsColor: p.border), lineWidth: 1))
                }

                cell("frozen keyboard focus ring (list-level, primary)") {
                    // The whole-list focus ring hangs off a @FocusState no bench
                    // could reach (t-avbj) — `showingFocusRing()` freezes it.
                    ThemedListView(items: facetItems(),
                                   style: makeStyle { $0.selectionMode = .single },
                                   palette: p,
                                   preview: ListPreview<String>(selection: ["w1"]).showingFocusRing())
                    .frame(width: 300, height: 150)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8)
                        .stroke(Color(nsColor: p.border), lineWidth: 1))
                }

                cell("horizontalContentScroll · long titles, no truncation") {
                    ThemedListView(items: longItems(),
                                   style: makeStyle { $0.selectionMode = .single; $0.horizontalContentScroll = true },
                                   palette: p,
                                   preview: ListPreview(selection: ["1"], scrollX: 150))
                    .frame(width: 260, height: 150)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8)
                        .stroke(Color(nsColor: p.border), lineWidth: 1))
                }
                Spacer(minLength: 0)
            }

            // What a launcher's rows need (wand's tome): a text size the user picks, an
            // ink per row, and icons that answer the pointer.
            HStack(alignment: .top, spacing: 20) {
                ForEach([11, 13, 20], id: \.self) { (pt: Double) in
                    cell("rowScale · a \(Int(pt)) pt title, the whole row with it") {
                        let style = makeStyle {
                            $0.selectionMode = .none; $0.selectionInk = .solidAccent; $0.density = .compact
                            $0.rowScale = pt / TypeRole.body.token.pt
                        }
                        ThemedListView(items: wandItems(p), style: style, palette: p,
                                       preview: ListPreview(highlight: "s2"))
                        .frame(width: 230 * style.rowScale,
                               height: ThemeKitUI.ListItem.contentHeight(of: wandItems(p), collapsed: [],
                                                                         metrics: style.metrics))
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8)
                            .stroke(Color(nsColor: p.border), lineWidth: 1))
                    }
                }
                Spacer(minLength: 0)
            }

            HStack(alignment: .top, spacing: 20) {
                let items = ownLookItems(p)
                ForEach([("sizes · types · accentInk · disabledInk — a look the density table does not hold",
                          ListPreview(highlight: "caption")),
                         ("dragGhost… · liftedRowOpacity · insertionLine… — a drag in that look",
                          ListPreview(highlight: "caption", dragSource: "caption",
                                      dropTarget: DropTarget(placement: .between(beforeID: "none"))).hovering("plain")),
                         ("holdsDragGhostWhereGrabbed — live: drag a row", nil)] as [(String, ListPreview<String>?)],
                        id: \.0) { caption, preview in
                    cell(caption) {
                        ThemedListView(items: items, style: ownLookStyle(), palette: p, preview: preview)
                            .frame(width: 246, height: ThemeKitUI.ListItem.contentHeight(
                                of: items, collapsed: [], metrics: ownLookStyle().metrics))
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                            .overlay(RoundedRectangle(cornerRadius: 8)
                                .stroke(Color(nsColor: p.border), lineWidth: 1))
                    }
                }
                Spacer(minLength: 0)
            }

            HStack(alignment: .top, spacing: 20) {
                let glass = p.with(background: .some(nil), vibrancyMaterial: .some(.menu))
                ForEach([true, false], id: \.self) { vibrant in
                    cell("usesVibrantInks · \(vibrant), over a blur") {
                        let style = makeStyle {
                            $0.density = .compact; $0.selectionMode = .none; $0.usesVibrantInks = vibrant
                        }
                        ThemedListView(items: vibrantItems(), style: style, palette: glass, preview: ListPreview())
                            .frame(width: 246, height: ThemeKitUI.ListItem.contentHeight(
                                of: vibrantItems(), collapsed: [], metrics: style.metrics))
                            .themedBackdrop(glass, in: RoundedRectangle(cornerRadius: 8))
                    }
                }
                cell("a pinned header over a blur · hides the rows under it") {
                    ThemedListView(items: facetItems(),
                                   style: makeStyle { $0.selectionMode = .none; $0.usesVibrantInks = true },
                                   palette: glass, preview: ListPreview(scrollY: 30))
                        .frame(width: 246, height: 130)
                        .themedBackdrop(glass, in: RoundedRectangle(cornerRadius: 8))
                }
                cell("insertionLineInk · the ink of the row below") {
                    ThemedListView(items: accentItems(),
                                   style: makeStyle { $0.selectionMode = .none; $0.draggable = true },
                                   palette: p,
                                   preview: ListPreview(dragSource: "i1",
                                                        dropTarget: DropTarget(placement: .between(beforeID: "i4"))))
                        .insertionLineInk { id in accentItems().first { $0.id == id }?.accent }
                        .frame(width: 220, height: 120)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8)
                            .stroke(Color(nsColor: p.border), lineWidth: 1))
                }
                Spacer(minLength: 0)
            }

            HStack(alignment: .top, spacing: 20) {
                ForEach([SelectionInk.solidAccent, .wash], id: \.self) { ink in
                    cell("accent · an ink per row (\(ink == .wash ? "wash" : "solidAccent"))") {
                        ThemedListView(items: accentItems(),
                                       style: makeStyle { $0.selectionMode = .none; $0.selectionInk = ink },
                                       palette: p,
                                       preview: ListPreview(highlight: "i2"))
                        .frame(width: 220, height: 120)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8)
                            .stroke(Color(nsColor: p.border), lineWidth: 1))
                    }
                }

                ForEach([ListIconEffect.bounce, .pulse], id: \.self) { effect in
                    cell("iconEffect · \(effect.rawValue), held mid-play") {
                        ThemedListView(items: iconEffectItems(),
                                       style: makeStyle { $0.showsHoverFill = true },
                                       palette: p,
                                       preview: ListPreview().hovering(effect.rawValue)
                                           .holdingIconEffect(at: .fraction(effect == .bounce ? 0.31 : 0.5)))
                        .frame(width: 180, height: 90)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8)
                            .stroke(Color(nsColor: p.border), lineWidth: 1))
                    }
                }

                cell("iconEffect · live (point at a row)") {
                    ThemedListView(items: iconEffectItems(),
                                   style: makeStyle { $0.showsHoverFill = true },
                                   palette: p)
                    .frame(width: 180, height: 90)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8)
                        .stroke(Color(nsColor: p.border), lineWidth: 1))
                }
                Spacer(minLength: 0)
            }

            HStack(alignment: .top, spacing: 20) {
                cell("multi-select · ⌘ toggle · ⇧ range · ⌘A all (click to try)") {
                    ThemedListView(items: multiItems(),
                                   selection: $multiSelection,
                                   style: makeStyle { $0.selectionMode = .multiple; $0.showsDividers = true },
                                   palette: p)
                    .frame(width: 300, height: 180)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8)
                        .stroke(Color(nsColor: p.border), lineWidth: 1))
                }
                cell("secondary click · right-click a row or header (onSecondaryClick)") {
                    SecondaryClickListDemo(p: p)
                }
                Spacer(minLength: 0)
            }
        }
        .showcasePanel(p)
    }

    // MARK: Decomposed cells — the same 12 specimens as `body`, WITHOUT the caption
    // wrapper (the caption is the tuple's String). A widget page renders `prefix(2)` of
    // these as a COMPACT Overview while the full grid lives in Specimens (the whole
    // `mock` — i.e. `body`). Per-cell CONTENT is byte-identical to `body`; the ONLY
    // difference is the two LIVE-interactive cells (tree collapse · multi-select): a
    // `static func` has no `@ViewState`, so here they use a STATIC representation — a
    // `.constant` collapse set (matching body's initial state) and a `preview`
    // selection. That's harmless: only `prefix(2)` (the two static facet/wand
    // specimens) is ever rendered through this, so the interactive cells keep their
    // LIVE behavior where it matters (body → Specimens).
    @MainActor static func cellViews(p: ResolvedPalette) -> [(String, AnyView)] {
        [
            ("facet tree · sticky headers · single-select",
             chrome(ThemedListView(items: facetItems(),
                                   style: makeStyle { $0.selectionMode = .single; $0.showsDividers = true },
                                   palette: p,
                                   preview: ListPreview(selection: ["w2"], scrollY: 30)),
                    320, 188, p)),

            ("wand tome · solidAccent · no-select",
             chrome(ThemedListView(items: wandItems(p),
                                   style: makeStyle { $0.selectionMode = .none; $0.selectionInk = .solidAccent; $0.roundedSelection = true },
                                   palette: p,
                                   preview: ListPreview(highlight: "s2")),
                    300, 188, p)),

            ("dense · compact · menu-style",
             chrome(ThemedListView(items: denseItems(),
                                   style: makeStyle { $0.density = .compact },
                                   palette: p,
                                   preview: ListPreview(highlight: "copy")),
                    220, 188, p)),

            ("drag · drop-onto (facet tree) · w3 → Workspace B",
             chrome(ThemedListView(items: facetItems(),
                                   style: makeStyle { $0.selectionMode = .single; $0.showsDividers = true; $0.draggable = true; $0.dragMode = .dropOnto },
                                   palette: p,
                                   preview: ListPreview(scrollY: 120, dragSource: "w3",
                                                        dropTarget: DropTarget(placement: .onto(id: "wsB")))),
                    320, 188, p)),

            ("drag · reorder (insertion line) · before 'Third task'",
             chrome(ThemedListView(items: reorderItems(),
                                   style: makeStyle { $0.draggable = true; $0.dragMode = .reorderBetween },
                                   palette: p,
                                   preview: ListPreview(dragSource: "r1",
                                                        dropTarget: DropTarget(placement: .between(beforeID: "r3")))),
                    300, 140, p)),

            ("drag · chunk reorder (facet) · header + its windows lift as one",
             chrome(ThemedListView(items: facetItems(),
                                   style: makeStyle { $0.selectionMode = .single; $0.showsDividers = true; $0.draggable = true },
                                   palette: p,
                                   preview: ListPreview(scrollY: 0, dragChunk: ["wsA", "w1", "w2", "w3"])),
                    320, 188, p)),

            ("drag · chunk reorder (generic sections) · section insertion bar",
             chrome(ThemedListView(items: chunkItems(),
                                   style: makeStyle { $0.selectionMode = .single; $0.showsDividers = true; $0.draggable = true },
                                   palette: p,
                                   preview: ListPreview(dropTarget: DropTarget(placement: .between(beforeID: "today")),
                                                        dragChunk: ["later", "l1", "l2"])),
                    300, 188, p)),

            // LIVE in `body` (collapsed: $treeCollapsed). Static here: a `.constant`
            // collapse set matching body's initial @ViewState ["build","archive"].
            ("tree · indent + collapsible sections (click a header → animates ▾ / ▸)",
             chrome(ThemedListView(items: treeItems(),
                                   collapsed: .constant(["build", "archive"]),
                                   style: makeStyle { $0.selectionMode = .single; $0.showsDividers = true },
                                   palette: p,
                                   preview: ListPreview(selection: ["f1"])),
                    320, 224, p)),

            ("highlight .outline (cursor) ≠ selection (fill)",
             chrome(ThemedListView(items: facetItems(),
                                   style: makeStyle { $0.selectionMode = .single; $0.highlightStyle = .outline },
                                   palette: p,
                                   preview: ListPreview(selection: ["w1"], highlight: "w2")),
                    320, 150, p)),

            ("outline cursor parked ON a section header",
             chrome(ThemedListView(items: facetItems(),
                                   style: makeStyle { $0.selectionMode = .single; $0.highlightStyle = .outline },
                                   palette: p,
                                   preview: ListPreview(selection: ["w1"], highlight: "wsA")),
                    320, 150, p)),

            ("zebra · alternating rows (resets per section)",
             chrome(ThemedListView(items: facetItems(),
                                   style: makeStyle { $0.zebra = true; $0.selectionMode = .none },
                                   palette: p),
                    300, 150, p)),

            ("horizontalContentScroll · long titles, no truncation",
             chrome(ThemedListView(items: longItems(),
                                   style: makeStyle { $0.selectionMode = .single; $0.horizontalContentScroll = true },
                                   palette: p,
                                   preview: ListPreview(selection: ["1"], scrollX: 150)),
                    260, 150, p)),

            // LIVE in `body` (selection: $multiSelection). Static here: a `preview`
            // selection matching body's initial @ViewState ["m2","m3","m4"].
            ("multi-select · ⌘ toggle · ⇧ range · ⌘A all (click to try)",
             chrome(ThemedListView(items: multiItems(),
                                   style: makeStyle { $0.selectionMode = .multiple; $0.showsDividers = true },
                                   palette: p,
                                   preview: ListPreview(selection: ["m2", "m3", "m4"])),
                    300, 180, p)),
        ]
    }

    /// Shared per-cell chrome — the fixed frame + rounded clip + 1 px border overlay
    /// each specimen's `ThemedListView` wears (IDENTICAL to `body`'s inline chrome), so
    /// `cellViews` doesn't verbatim-duplicate it 12 times.
    @MainActor private static func chrome<V: View>(_ view: V, _ w: CGFloat, _ h: CGFloat,
                                                   _ p: ResolvedPalette) -> AnyView {
        AnyView(view
            .frame(width: w, height: h)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8)
                .stroke(Color(nsColor: p.border), lineWidth: 1)))
    }
}

/// The secondary-click seam, live: right-click any row or section header and the
/// host's action echoes the reported id + the click's screen point below. A
/// right-click on empty list space reports nothing (no row under the pointer).
private struct SecondaryClickListDemo: View {
    let p: ResolvedPalette
    @ViewState private var last = "—"

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ThemedListView(items: facetItems(), style: makeStyle { $0.selectionMode = .single },
                           palette: p)
                .onSecondaryClick { id, pt in
                    last = "\(id) @ (\(Int(pt.x)), \(Int(pt.y)))"
                }
                .frame(width: 300, height: 156)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8)
                    .stroke(Color(nsColor: p.border), lineWidth: 1))
            Text("right-clicked: \(last)")
                .font(sysFont(8, design: .monospaced))
                .foregroundColor(Color(nsColor: p.muted))
        }
    }
}
