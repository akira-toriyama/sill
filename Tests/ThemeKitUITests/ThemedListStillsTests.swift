// The list at rest, in every look and state that has a picture of its own: for a change
// that must leave them as they are. `comparePicture` says how to run it before and after
// the change. With neither variable it is skipped: over 180 windows only to see that
// each one draws.
//
// The pictures are the view's own (`cacheDisplay`), which has no window server in it:
// a blur behind the window is a grey there, and a layer that is late does not show.
//
// (CI-only: XCTest needs a full Xcode.)
import XCTest
import TestSupport
import SwiftUI
import AppKit
import ListCore
import Palette
import PaletteKit
import ThemeKit
@testable import ThemeKitUI

@MainActor
final class ThemedListStillsTests: XCTestCase {

    private let theme = resolve(Theme.dracula.spec)

    private var items: [ListItem<String>] {
        func rows(_ section: String, _ count: Int) -> [ListItem<String>] {
            (1 ... count).map { ListItem(id: "\(section)\($0)", primary: "Row \(section)\($0)") }
        }
        return [ListItem(id: "A", primary: "Alpha", kind: .sectionHeader())] + rows("a", 4)
            + [ListItem(id: "B", primary: "Beta", kind: .sectionHeader(subtitle: "5 rows", collapsed: false))]
            + rows("b", 2)
            + [ListItem(id: "b3", image: phosphorImage("compass", pt: 32), primary: "Title", secondary: "second line",
                        badges: [Badge("new", role: .primary)], trailing: .shortcut("⌘R")),
               ListItem(id: "b4", primary: "Deeper", trailing: .chevron, indentLevel: 1),
               ListItem(id: "sep", primary: "", kind: .separator),
               ListItem(id: "b5", primary: "Off", secondary: "why", isDisabled: true),
               ListItem(id: "C", primary: "Gamma", kind: .sectionHeader())]
            + rows("c", 6)
    }

    /// The looks: the kit's own, and those of the apps that set the most.
    private var looks: [(name: String, palette: ResolvedPalette, style: ThemedListStyle)] {
        func style(_ configure: (inout ThemedListStyle) -> Void) -> ThemedListStyle {
            var s = ThemedListStyle()
            s.draggable = true
            configure(&s)
            return s
        }
        let glass = theme.with(background: .some(nil), vibrancyMaterial: .some(.menu))
        return [
            ("kit", theme, style { _ in }),
            ("compact", theme, style {
                $0.density = .compact; $0.selectionInk = .solidAccent; $0.roundedSelection = true
            }),
            ("tome", theme, style {
                $0.density = .compact; $0.selectionMode = .none; $0.selectionInk = .solidAccent
                $0.roundedSelection = true; $0.dragMode = .reorderBetween; $0.showsReorderGrip = false
                $0.highlightsDragGhost = true; $0.tiltsDragGhost = false; $0.insertionLineInset = 7
                $0.dragGhostInset = 0; $0.dragGhostScale = 5.0 / 6; $0.dragGhostOpacity = 0.91
                $0.holdsDragGhostWhereGrabbed = true; $0.liftedRowOpacity = 0.5
                $0.insertionLineStaysInPointedRow = true
            }),
            ("tree", theme, style {
                $0.density = .compact; $0.showsHoverFill = true; $0.showsDividers = true; $0.zebra = true
                $0.highlightStyle = .outline; $0.showsPointerAffordances = true
            }),
            ("glass", glass, style {
                $0.density = .compact; $0.selectionMode = .none; $0.usesVibrantInks = true
                $0.insertionLineStaysInPointedRow = true
            }),
            ("wide", theme, style {
                $0.horizontalContentScroll = true; $0.rowScale = 1.25; $0.ringsHighlightFill = true
            }),
            // The line with its dot along the lower edge of the pointed row, over fills.
            ("pointed", theme, style {
                $0.density = .compact; $0.zebra = true; $0.insertionLineStaysInPointedRow = true
            }),
            // See-through with no blur: a pinned header hides nothing.
            ("sheer", theme.with(background: .some(theme.background?.withAlphaComponent(0.6))), style {
                $0.density = .compact; $0.insertionLineStaysInPointedRow = true
            }),
        ]
    }

    /// The states: at rest, the pointer and the cursor, and every drop affordance, also
    /// where a section header is pinned over the rows.
    private var states: [(name: String, preview: ListPreview<String>)] {
        func drop(_ source: String?, _ placement: DropPlacement<String>, chunk: [String]? = nil,
                  scrollY: CGFloat? = nil, pointed: String? = nil) -> ListPreview<String> {
            ListPreview(scrollY: scrollY, dragSource: source, dropTarget: DropTarget(placement: placement),
                        dragChunk: chunk).hovering(pointed)
        }
        let sectionA = ["A", "a1", "a2", "a3", "a4"]
        return [
            ("rest", ListPreview()),
            ("pointer", ListPreview(selection: ["a2"], highlight: "a3").hovering("a2").showingFocusRing()),
            ("scrolled", ListPreview(selection: ["b2"], scrollY: 150).hovering("b3")),
            ("line", drop("a1", .between(beforeID: "a3"), pointed: "a3")),
            ("line-below", drop("a1", .between(beforeID: "a4"), pointed: "a3")),
            ("line-indent", drop("a1", .between(beforeID: "b4"), scrollY: 150, pointed: "b4")),
            ("line-end", drop("a1", .between(beforeID: nil), scrollY: 400, pointed: "c6")),
            ("line-at-header", drop("a1", .between(beforeID: "B"), pointed: "a4")),
            ("onto", drop("a1", .onto(id: "a3"), pointed: "a3")),
            ("bar", drop(nil, .between(beforeID: "B"), chunk: sectionA, pointed: "B")),
            ("bar-end", drop(nil, .between(beforeID: nil), chunk: sectionA, scrollY: 400)),
            // "Beta" is pinned at the top: its own line is on it, and that of a row under it is hidden.
            ("line-on-pinned", drop("c1", .between(beforeID: "B"), scrollY: 190, pointed: "B")),
            ("line-under-pinned", drop("c1", .between(beforeID: "b3"), scrollY: 190, pointed: "b3")),
            ("line-below-pinned", drop("c1", .between(beforeID: "b4"), scrollY: 190, pointed: "b3")),
        ]
    }

    func testEveryLookAndStateDraws() throws {
        let environment = ProcessInfo.processInfo.environment
        guard environment["RENDER_OUT"] != nil || environment["RENDER_BASE"] != nil else {
            throw XCTSkip("set RENDER_OUT or RENDER_BASE (`comparePicture`)")
        }
        for look in looks {
            for state in states {
                for seam in [false, true] {
                    let list = ThemedListView(items: items, style: look.style, palette: look.palette,
                                              preview: state.preview)
                        .dropBand { target in
                            guard look.name == "tree", case .onto(let id) = target.placement else { return [] }
                            return id == "a3" ? ["A", "a1", "a2", "a3", "a4"] : []
                        }
                    let window = OffscreenWindow(Group {
                        if seam { list.onSecondaryClick { _, _ in } } else { list }
                    }, width: 300, height: 200)
                    window.settle()
                    comparePicture("list-\(look.name)-\(state.name)\(seam ? "-seam" : "")", window.picture)
                    window.close()
                }
            }
        }
    }
}
