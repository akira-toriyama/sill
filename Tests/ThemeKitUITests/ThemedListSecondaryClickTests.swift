// The standalone list's secondary-click seam (`onSecondaryClick`, t-gdf2).
//
// SwiftUI has no secondary-click gesture, so the list resolves a right
// mouse-down to the row the pointer is over — the target the rows' own hover
// edges already report. These tests drive the same `package` seams the live
// monitor uses (`handleHover` feeds the target, `performSecondaryClick` is the
// monitor's fire path), so no NSEvent has to be synthesized. Each list gets an
// injected helper (`secondaryClickProbe`): outside a view hierarchy a `@State`
// value is not stored, and every read would see a fresh, empty helper.
//
// (CI-only: XCTest needs a full Xcode.)
import XCTest
import SwiftUI
import AppKit
@testable import Palette
@testable import PaletteKit
@testable import ThemeKitUI

@MainActor
final class ThemedListSecondaryClickTests: XCTestCase {

    private let theme = resolve(Theme.dracula.spec)

    private func rows() -> [ListItem<String>] {
        [ListItem<String>(id: "H", primary: "H", kind: .sectionHeader(subtitle: "sub")),
         ListItem<String>(id: "a", primary: "a"),
         ListItem<String>(id: "b", primary: "b"),
         ListItem<String>(id: "off", primary: "off", isDisabled: true),
         ListItem<String>(id: "sep", primary: "", kind: .separator)]
    }

    private func item(_ id: String) -> ListItem<String> { rows().first { $0.id == id }! }

    private func list(_ record: @escaping (String, CGPoint) -> Void) -> ThemedListView<String> {
        ThemedListView<String>(items: rows(), style: ThemedListStyle(), palette: theme)
            .onSecondaryClick(record)
            .secondaryClickProbe(ListSecondaryClick<String>())
    }

    /// A right-click reports the hovered row and the click's screen point.
    func testReportsHoveredRowAndPoint() {
        var seen: [(String, CGPoint)] = []
        let v = list { seen.append(($0, $1)) }
        v.handleHover(item("b"), true)
        XCTAssertTrue(v.performSecondaryClick(at: CGPoint(x: 40, y: 300)))
        XCTAssertEqual(seen.map(\.0), ["b"])
        XCTAssertEqual(seen.first?.1, CGPoint(x: 40, y: 300))
    }

    /// Section headers are targets too — the tree's header menus need them.
    func testReportsHoveredHeader() {
        var seen: [String] = []
        let v = list { id, _ in seen.append(id) }
        v.handleHover(item("H"), true)
        XCTAssertEqual(v.secondaryClickTarget, "H")
        v.performSecondaryClick(at: .zero)
        XCTAssertEqual(seen, ["H"])
    }

    /// No row under the pointer (never hovered, or the pointer left it) ⇒
    /// nothing is reported: a right-click on empty list space is not a row's.
    func testNoTargetWithoutHover() {
        var seen: [String] = []
        let v = list { id, _ in seen.append(id) }
        XCTAssertFalse(v.performSecondaryClick(at: .zero), "never hovered")

        v.handleHover(item("a"), true)
        v.handleHover(item("a"), false)
        XCTAssertNil(v.secondaryClickTarget)
        XCTAssertFalse(v.performSecondaryClick(at: .zero), "the pointer left the row")
        XCTAssertTrue(seen.isEmpty)
    }

    /// The target follows the pointer: entering b after a moves it, and a
    /// late exit edge from a (b already entered) does not clear b.
    func testTargetFollowsHoverAcrossRows() {
        let v = list { _, _ in }
        v.handleHover(item("a"), true)
        v.handleHover(item("b"), true)
        v.handleHover(item("a"), false)
        XCTAssertEqual(v.secondaryClickTarget, "b")
    }

    /// Disabled rows and separators never become targets — the same rule as
    /// the hover report.
    func testDisabledAndSeparatorAreNotTargets() {
        let v = list { _, _ in }
        v.handleHover(item("off"), true)
        v.handleHover(item("sep"), true)
        XCTAssertNil(v.secondaryClickTarget)
    }

    /// Without the seam the list installs no monitor and reports nothing.
    func testNoSeamNoMonitor() {
        let v = ThemedListView<String>(items: rows(), style: ThemedListStyle(), palette: theme)
            .secondaryClickProbe(ListSecondaryClick<String>())
        v.handleHover(item("a"), true)
        XCTAssertFalse(v.performSecondaryClick(at: .zero))
        XCTAssertFalse(v.secondaryClickInstalled)
    }

    /// With the seam, binding installs the local monitor.
    func testSeamInstallsMonitor() {
        let v = list { _, _ in }
        v.performSecondaryClick(at: .zero)
        XCTAssertTrue(v.secondaryClickInstalled)
    }

    /// The monitor helper itself: unbinding removes the monitor, and a fire
    /// after unbinding reports nothing.
    func testUnbindRemovesMonitor() {
        let s = ListSecondaryClick<String>()
        var fired = 0
        s.bind { _, _ in fired += 1 }
        XCTAssertTrue(s.isInstalled)
        s.hovered = "a"
        XCTAssertTrue(s.fire(at: .zero))
        s.bind(nil)
        XCTAssertFalse(s.isInstalled)
        XCTAssertFalse(s.fire(at: .zero))
        XCTAssertEqual(fired, 1)
    }

    /// A right-click changes no list state on its own (the highlight stays
    /// where it was) — the host decides what a secondary click means.
    func testSecondaryClickChangesNoState() {
        var highlight: String? = "a"
        let binding = Binding<String?>(get: { highlight }, set: { highlight = $0 })
        let v = ThemedListView<String>(items: rows(), highlight: binding,
                                       style: ThemedListStyle(), palette: theme)
            .onSecondaryClick { _, _ in }
            .secondaryClickProbe(ListSecondaryClick<String>())
        v.handleHover(item("H"), true)          // a header: no highlight follow
        v.performSecondaryClick(at: .zero)
        XCTAssertEqual(highlight, "a")
    }
}
