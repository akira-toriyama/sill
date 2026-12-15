// ThemeKit / the window shell's overlay shape (t-srfy). Pins the three pieces in
// WindowShellOverlay.swift:
//   * `WindowShellSpec.overlay` IS the click-through shape — every property the
//     family's hand-built overlays set (docs/window-shell.md "The overlay shape"),
//     with the never-hidden-while-inactive rule an `.accessory` app depends on;
//   * `overlayLocalRect(_:in:)` — the global-screen → overlay-content flip (pure);
//   * `ChildOverlayGlue` — a child overlay rides its parent `outset` larger, through
//     the parent's moves and resizes, and lets go on `detach()`.
// What a test cannot show — clicks really falling through, the overlay staying
// above ordinary windows on every Space — is checked live in prism's WindowShell
// bench.

import XCTest
import AppKit
@testable import ThemeKit

@MainActor
final class WindowShellOverlayTests: XCTestCase {

    // MARK: - The spec

    func testOverlaySpecIsTheClickThroughShape() {
        let spec = WindowShellSpec.overlay()
        XCTAssertEqual(spec.keyMode, .never)
        XCTAssertTrue(spec.nonactivating)
        XCTAssertTrue(spec.clickThrough)
        XCTAssertEqual(spec.level, .statusBar)
        XCTAssertEqual(spec.collectionBehavior, WindowShellSpec.overlayCollectionBehavior)
        XCTAssertFalse(spec.hasShadow)
        XCTAssertFalse(spec.isOpaque)
        XCTAssertEqual(spec.backgroundColor, .clear)
        XCTAssertFalse(spec.hidesOnDeactivate,
                       "an accessory app is never active: hiding on deactivate would keep the overlay off screen")
        let mask = spec.resolvedStyleMask
        XCTAssertTrue(mask.contains(.borderless))
        XCTAssertTrue(mask.contains(.nonactivatingPanel))
        XCTAssertFalse(mask.contains(.titled))
    }

    func testOverlayDefaultSpacesJoinEverySpaceAndSkipTheWindowCycle() {
        let spaces = WindowShellSpec.overlayCollectionBehavior
        XCTAssertTrue(spaces.contains(.canJoinAllSpaces))
        XCTAssertTrue(spaces.contains(.stationary))
        XCTAssertTrue(spaces.contains(.fullScreenAuxiliary))
        XCTAssertTrue(spaces.contains(.ignoresCycle))
    }

    func testOverlayPanelNeverTakesKeyAndPassesClicksThrough() {
        let p = makeWindowShell(.overlay(level: .screenSaver, hasShadow: true))
        XCTAssertFalse(p.canBecomeKey)
        XCTAssertFalse(p.canBecomeMain)
        XCTAssertFalse(p.becomesKeyOnlyIfNeeded)
        XCTAssertTrue(p.ignoresMouseEvents)
        XCTAssertEqual(p.level, .screenSaver)
        XCTAssertTrue(p.hasShadow)
        XCTAssertFalse(p.isOpaque)
        XCTAssertFalse(p.hidesOnDeactivate)
        XCTAssertTrue(p.styleMask.contains(.nonactivatingPanel))
    }

    /// A ring that stays on its own desktop (halo) drops `.canJoinAllSpaces`; the
    /// knob reaches the panel untouched.
    func testOverlayTakesTheCallersSpaces() {
        let desktopLocal: NSWindow.CollectionBehavior = [.stationary, .ignoresCycle, .fullScreenAuxiliary]
        let p = makeWindowShell(.overlay(level: .floating, collectionBehavior: desktopLocal))
        XCTAssertEqual(p.collectionBehavior, desktopLocal)
        XCTAssertEqual(p.level, .floating)
    }

    // MARK: - overlayLocalRect (pure)

    func testLocalRectFlipsToTheOverlaysTopLeft() {
        let overlay = CGRect(x: 100, y: 100, width: 200, height: 100)
        // 20 pt in from the overlay's left, its top 20 pt below the overlay's top.
        let r = CGRect(x: 120, y: 160, width: 20, height: 20)
        XCTAssertEqual(overlayLocalRect(r, in: overlay), CGRect(x: 20, y: 20, width: 20, height: 20))
    }

    func testLocalRectOfTheOverlayItselfIsItsBounds() {
        let overlay = CGRect(x: -300, y: 40, width: 640, height: 480)
        XCTAssertEqual(overlayLocalRect(overlay, in: overlay), CGRect(x: 0, y: 0, width: 640, height: 480))
    }

    /// A screen-union overlay with a display left of and below the primary one:
    /// negative origins flip the same way.
    func testLocalRectAcrossANegativeOriginUnion() {
        let union = CGRect(x: -1920, y: -200, width: 3360, height: 1100)   // maxY 900
        let onLeftDisplay = CGRect(x: -1900, y: -180, width: 100, height: 50)
        XCTAssertEqual(overlayLocalRect(onLeftDisplay, in: union),
                       CGRect(x: 20, y: 1030, width: 100, height: 50))     // 900 − (−130)
    }

    // MARK: - ChildOverlayGlue

    private func parentWindow(_ frame: CGRect = CGRect(x: 200, y: 300, width: 300, height: 200)) -> NSWindow {
        let w = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.level = .floating
        w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        return w
    }

    /// Let any notification AppKit delivers on the next pass arrive.
    private func pump() {
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
    }

    func testAttachGrowsTheChildAroundItsParentAndRidesIt() {
        let parent = parentWindow()
        let child = makeWindowShell(.overlay())
        let glue = ChildOverlayGlue()
        glue.attach(child, to: parent, outset: 24)
        defer { glue.detach(); parent.orderOut(nil); child.orderOut(nil) }

        XCTAssertEqual(child.frame, CGRect(x: 176, y: 276, width: 348, height: 248))
        XCTAssertTrue(parent.childWindows?.contains(child) ?? false)
        XCTAssertTrue(child.parent === parent)
        XCTAssertEqual(child.level, parent.level, "the child takes the parent's level")
        XCTAssertEqual(child.collectionBehavior, [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle],
                       "the child takes the parent's Spaces, out of the window cycle")
        XCTAssertEqual(glue.outset, 24)
    }

    func testChildFollowsTheParentsResizeAndMove() {
        let parent = parentWindow()
        parent.orderFrontRegardless()
        let child = makeWindowShell(.overlay())
        let glue = ChildOverlayGlue()
        glue.attach(child, to: parent, outset: 10)
        defer { glue.detach(); parent.orderOut(nil); child.orderOut(nil) }

        parent.setFrame(CGRect(x: 200, y: 300, width: 420, height: 260), display: false)
        pump()
        XCTAssertEqual(child.frame, CGRect(x: 190, y: 290, width: 440, height: 280), "resize")

        parent.setFrameOrigin(CGPoint(x: 50, y: 80))
        pump()
        XCTAssertEqual(child.frame, CGRect(x: 40, y: 70, width: 440, height: 280), "move")
    }

    func testDetachLetsGoAndStopsFollowing() {
        let parent = parentWindow()
        let child = makeWindowShell(.overlay())
        let glue = ChildOverlayGlue()
        glue.attach(child, to: parent, outset: 8)
        glue.detach()
        defer { parent.orderOut(nil); child.orderOut(nil) }

        XCTAssertFalse(parent.childWindows?.contains(child) ?? false)
        let before = child.frame
        parent.setFrame(CGRect(x: 0, y: 0, width: 500, height: 500), display: false)
        pump()
        XCTAssertEqual(child.frame, before, "a detached child no longer follows")
        glue.detach()                                       // idempotent
    }

    func testAttachingElsewhereLeavesTheFirstParent() {
        let first = parentWindow()
        let second = parentWindow(CGRect(x: 600, y: 100, width: 100, height: 100))
        let child = makeWindowShell(.overlay())
        let glue = ChildOverlayGlue()
        glue.attach(child, to: first, outset: 0)
        glue.attach(child, to: second, outset: 0)
        defer { glue.detach(); first.orderOut(nil); second.orderOut(nil); child.orderOut(nil) }

        XCTAssertFalse(first.childWindows?.contains(child) ?? false)
        XCTAssertTrue(second.childWindows?.contains(child) ?? false)
        XCTAssertEqual(child.frame, second.frame)
    }

    /// The parent's Spaces carry over; the cycle flag is always "out" — the two
    /// cycle flags are exclusive, so a parent that cycles must not leave both set.
    func testChildBehaviorKeepsTheSpacesAndLeavesTheCycle() {
        XCTAssertEqual(ChildOverlayGlue.childBehavior(of: [.canJoinAllSpaces, .stationary]),
                       [.canJoinAllSpaces, .stationary, .ignoresCycle])
        let cycling = ChildOverlayGlue.childBehavior(of: [.moveToActiveSpace, .participatesInCycle])
        XCTAssertEqual(cycling, [.moveToActiveSpace, .ignoresCycle])
        XCTAssertFalse(cycling.contains(.participatesInCycle))
    }

    /// A level change posts no notification, so `sync()` is the way to carry it.
    func testSyncCarriesALaterLevelChange() {
        let parent = parentWindow()
        let child = makeWindowShell(.overlay())
        let glue = ChildOverlayGlue()
        glue.attach(child, to: parent, outset: 0)
        defer { glue.detach(); parent.orderOut(nil); child.orderOut(nil) }

        parent.level = .statusBar + 1
        glue.sync()
        XCTAssertEqual(child.level, .statusBar + 1)
    }
}
