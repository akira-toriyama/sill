// ThemeKitUI / PopupPanel tests — the shared popup shell every themed popup
// (tooltip · combo dropdown · menu) is built from.
//
// The one behaviour worth pinning here is `hidesOnDeactivate`, because getting
// it wrong is SILENT: an `.accessory` (LSUIElement) host never becomes active,
// so `hidesOnDeactivate = true` makes AppKit order the panel out the instant it
// is shown — no error, no warning, the caller's own "presented" log line still
// fires, and the screen stays empty. wand shipped into exactly that as the
// family's first ThemedMenu adopter (t-cp90). A future "simplify" back to a
// constant `true` would silently re-break every accessory host, so the decision
// is pinned rather than left to the comment.

import XCTest
import AppKit
@testable import ThemeKitUI

@MainActor
final class PopupPanelTests: XCTestCase {

    // MARK: - The policy decision (pure)

    func testAccessoryHostNeverHidesOnDeactivate() {
        // The fatal case: an accessory app is never active, so hiding on
        // deactivate means never showing at all.
        XCTAssertFalse(popupHidesOnDeactivate(.accessory))
    }

    func testRegularHostHidesOnDeactivate() {
        // A borderless panel gets no free hide-on-deactivate, so a normal app
        // still wants it — switching away must not leave a popup floating.
        XCTAssertTrue(popupHidesOnDeactivate(.regular))
    }

    func testProhibitedHostHidesOnDeactivate() {
        // `.prohibited` has no UI at all; it can't be the odd one out — only
        // `.accessory` (the "runs without activating" policy) is special.
        XCTAssertTrue(popupHidesOnDeactivate(.prohibited))
    }

    /// Proves the wiring, not just the predicate: the panel the widgets are
    /// built from reads the LIVE host policy. Activation policy is global
    /// state, so each case restores it. `NSApplication.shared` (not `NSApp`)
    /// for the same reason the factory uses it — `NSApp` is nil until the
    /// singleton is first touched, which in a test bundle depends on which
    /// tests ran before this one.
    private func panelFlag(under policy: NSApplication.ActivationPolicy) -> Bool {
        let app = NSApplication.shared
        let saved = app.activationPolicy()
        app.setActivationPolicy(policy)
        defer { app.setActivationPolicy(saved) }
        return themedPopupPanel(interactive: true, role: .menu).hidesOnDeactivate
    }

    func testFactoryReadsAccessoryPolicy() {
        XCTAssertFalse(panelFlag(under: .accessory),
                       "an accessory host's popup must survive its permanently-inactive app")
    }

    func testFactoryReadsRegularPolicy() {
        XCTAssertTrue(panelFlag(under: .regular),
                      "a regular host keeps the hide-on-deactivate it needs")
    }

    // MARK: - Placement arithmetic (pure — no screen)

    private let visible = CGRect(x: 0, y: 40, width: 1000, height: 800)      // y 40…840
    private let size = CGSize(width: 200, height: 300)

    func testPointPlacementHangsDownRightFromThePoint() {
        let placed = pointPopupPlacement(CGPoint(x: 100, y: 700), size: size, into: visible)
        XCTAssertEqual(placed.frame, CGRect(x: 100, y: 400, width: 200, height: 300))
        XCTAssertEqual(placed.corner, .topLeading)
    }

    func testPointPlacementFlipsUpAtTheBottomEdge() {
        let placed = pointPopupPlacement(CGPoint(x: 100, y: 200), size: size, into: visible)
        XCTAssertEqual(placed.frame.minY, 200, "the bottom edge sits at the point")
        XCTAssertEqual(placed.corner, .bottomLeading)
    }

    func testPointPlacementFlipsLeftAtTheRightEdge() {
        let placed = pointPopupPlacement(CGPoint(x: 950, y: 700), size: size, into: visible)
        XCTAssertEqual(placed.frame.maxX, 950, "the right edge sits at the point")
        XCTAssertEqual(placed.corner, .topTrailing)
    }

    func testPointPlacementStaysAMarginInsideTheVisibleFrame() {
        let above = pointPopupPlacement(CGPoint(x: 0, y: 860), size: size, into: visible)
        XCTAssertEqual(above.frame.maxY, 836, "a point above the visible frame (the menu bar)")
        XCTAssertEqual(above.frame.minX, 4)
    }

    func testResizingKeepsTheTopEdge() {
        let shown = CGRect(x: 100, y: 400, width: 200, height: 300)
        XCTAssertEqual(topPinnedPopupFrame(shown, height: 120, into: visible),
                       CGRect(x: 100, y: 580, width: 200, height: 120))
        XCTAssertEqual(topPinnedPopupFrame(shown, height: 350, into: visible).maxY, 700)
    }

    func testResizingMovesUpOnlyAsFarAsTheBottomEdgeNeeds() {
        let low = CGRect(x: 100, y: 60, width: 200, height: 300)              // top 360
        XCTAssertEqual(topPinnedPopupFrame(low, height: 400, into: visible).minY, 44, "never flips above")
    }

    func testResizingPastTheScreenKeepsTheTopVisible() {
        let shown = CGRect(x: 100, y: 400, width: 200, height: 300)
        XCTAssertEqual(topPinnedPopupFrame(shown, height: 900, into: visible).maxY, 836)
    }

    func testPublicPlacementIsTheMenusOwn() throws {
        guard let vf = NSScreen.main?.visibleFrame else { throw XCTSkip("no screen") }
        let point = CGPoint(x: vf.midX, y: vf.minY + 10)
        XCTAssertEqual(popupFrame(at: point, size: size), pointPopupPlacement(point, size: size, into: vf).frame)
        let opened = popupFrame(at: point, size: size)
        XCTAssertEqual(popupFrame(resizing: opened, toHeight: 100).maxY, opened.maxY)
    }
}
