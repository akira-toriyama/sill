// ThemeKitUI / ThemedMenu tests — DETERMINISTIC in headless CI (no Xcode locally →
// these first compile + run in CI). The menu is driven via its public API + the
// DEBUG `menuProbe` / `_controller` / `_activate` seams; the hosted SwiftUI list's
// nav / AX are exercised through the `ListController` the menu configures. Open /
// monitor-lifecycle uses a real (un-ordered) NSWindow + anchor. The Grow appearance
// + live VoiceOver traversal are proven LIVE in prism, not asserted here.
//
// #17b M4: the menu moved ThemeKit → ThemeKitUI (its rows are now the SwiftUI
// `ThemedListView`); `@testable import ThemeKit` stays for the composed
// `ThemedToolBar`'s probe/tap seams (the horizontal presentation) + `PopupCorner`.

import XCTest
import AppKit
import Palette
import PaletteKit
@testable import ThemeKit
@testable import ThemeKitUI

@MainActor
final class ThemedMenuTests: XCTestCase {

    private func theme(_ name: String = "terminal") -> ResolvedPalette { resolve(paletteFor(name)!) }

    /// Host windows kept alive for the duration of a test method (an anchor needs a
    /// live `.window` to present against; without this they'd deallocate).
    private var hostWindows: [NSWindow] = []

    /// A host window with an anchor view in it (gives the anchor a `.window` so the
    /// menu can present). The window is never ordered on screen.
    private func anchoredMenu(_ items: [ThemedMenu.MenuItem],
                              _ configure: (ThemedMenu) -> Void = { _ in }) -> (ThemedMenu, NSView) {
        let frame = NSRect(x: 0, y: 0, width: 320, height: 220)
        let win = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: true)
        let host = NSView(frame: frame)
        win.contentView = host
        hostWindows.append(win)
        let anchor = NSView(frame: NSRect(x: 20, y: 20, width: 90, height: 24))
        host.addSubview(anchor)
        let m = ThemedMenu(palette: theme())
        m.items = items
        configure(m)
        return (m, anchor)
    }

    /// An anchored menu whose host window sits at a real SCREEN position (for the
    /// placement-corner tests, which need the anchor's on-screen rect resolved).
    private func anchoredMenuAt(_ winOrigin: CGPoint, _ items: [ThemedMenu.MenuItem]) -> (ThemedMenu, NSView) {
        let frame = NSRect(origin: winOrigin, size: CGSize(width: 260, height: 64))
        let win = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: true)
        let host = NSView(frame: NSRect(origin: .zero, size: frame.size))
        win.contentView = host
        hostWindows.append(win)
        let anchor = NSView(frame: NSRect(x: 12, y: 20, width: 120, height: 24))
        host.addSubview(anchor)
        let m = ThemedMenu(palette: theme())
        m.items = items
        return (m, anchor)
    }

    /// A synthetic keyDown for routing through the menu's `_handleKey` seam
    /// (`handleKeyDown` reads only `keyCode`; `chars` is non-empty so `keyEvent` is
    /// never nil).
    private func keyDown(_ keyCode: UInt16, chars: String = " ", _ modifiers: NSEvent.ModifierFlags = [],
                         in window: NSWindow? = nil) -> NSEvent {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0,
                         windowNumber: window?.windowNumber ?? 0, context: nil, characters: chars,
                         charactersIgnoringModifiers: chars, isARepeat: false, keyCode: keyCode)!
    }

    /// FIFO main-queue pump — enqueue a fulfilment AFTER a deferred async so it has
    /// run by the time we assert (deterministic, no sleep). Mirrors ThemedTextFieldTests.
    private func pump() {
        let e = expectation(description: "runloop turn")
        DispatchQueue.main.async { e.fulfill() }
        wait(for: [e], timeout: 2.0)
    }

    // MARK: - MenuItem → ListItem mapping

    func testItemKindsMapToRows() {
        let m = ThemedMenu(palette: theme())
        m.items = [.init("A"), .separator(), .init("B", isEnabled: false), .header("Group")]
        XCTAssertEqual(m._controller.items.count, 4)
        let rows = m._controller.items
        XCTAssertEqual(rows[1].kind, .separator)
        XCTAssertTrue(rows[2].isDisabled, "a disabled item maps to a disabled row")
        XCTAssertEqual(rows[3].kind, .sectionHeader(subtitle: nil), "a header maps to a section header")
    }

    func testMappingDetails() {
        let suppliedIcon = NSImage(size: NSSize(width: 8, height: 8))
        let m = ThemedMenu(palette: theme())
        m.items = [
            .init(id: "chk", title: "Checked", isChecked: true),
            .init(id: "del", title: "Delete", isDestructive: true),
            .init(id: "sub", title: "More", hasSubmenu: true),
            .init(id: "sc",  title: "Save", shortcut: "⌘S"),
            .init(id: "both", title: "Checked over icon", icon: suppliedIcon, isChecked: true),
        ]
        let rows = m._controller.items
        XCTAssertNotNil(rows[0].image, "a checked item gets a leading checkmark glyph")
        XCTAssertTrue(rows[0].axChecked, "a checked item carries the AX checked flag")
        XCTAssertEqual(rows[1].tint, .error, "a destructive item → error tint")
        XCTAssertEqual(rows[2].trailing, .chevron, "a submenu item → trailing chevron")
        XCTAssertEqual(rows[3].trailing, .shortcut("⌘S"), "a shortcut → trailing lozenge")
        XCTAssertFalse(rows[4].image === suppliedIcon, "isChecked suppresses the supplied icon")
        XCTAssertTrue(rows[4].image === rows[0].image, "the checkmark wins — both checked rows share the same glyph")
    }

    func testProviderRowAutoSetsChevron() {
        // A provider-only row (no static submenu, hasSubmenu not passed) is still a folder.
        let mi = ThemedMenu.MenuItem(id: "branch", title: "Switch Branch",
                                     submenuProvider: { [.init("main")] })
        XCTAssertTrue(mi.hasSubmenu, "a submenuProvider auto-sets hasSubmenu")

        let m = ThemedMenu(palette: theme())
        m.items = [mi]
        XCTAssertEqual(m._controller.items[0].trailing, .chevron,
                       "a provider-only row maps to a trailing chevron")
    }

    func testCheckedRowAXLabelCarriesMarker() {
        let m = ThemedMenu(palette: theme())
        m.items = [.init(id: "on", title: "Show Sidebar", isChecked: true),
                   .init(id: "off", title: "Show Toolbar")]
        let labels = m.menuProbe.axMenuItemLabels
        XCTAssertTrue(labels.contains("Show Sidebar, checked"), "a checked item's AX label carries the marker")
        XCTAssertTrue(labels.contains("Show Toolbar"), "an unchecked item's label is unmarked")
    }

    func testActivateRunsActionAndIgnoresNonItems() {
        var fired: [String] = []
        let m = ThemedMenu(palette: theme())
        m.items = [
            .init(id: "a", title: "A", action: { fired.append("a") }),
            .separator(id: "s"),
            .init(id: "b", title: "B", isEnabled: false, action: { fired.append("b") }),
            .header("H", id: "h"),
        ]
        m._activate("a")
        XCTAssertEqual(fired, ["a"], "an enabled item runs its action")
        m._activate("s"); m._activate("b"); m._activate("h"); m._activate("nope")
        XCTAssertEqual(fired, ["a"], "separator / disabled / header / unknown ids never fire")
    }

    func testListActivateCallbackReachesTheItemAction() {
        var fired: [String] = []
        let m = ThemedMenu(palette: theme())
        m.items = [.init(id: "x", title: "X", action: { fired.append("x") })]
        // The controller's onActivate (a row click's synchronous mouseUp commit) is
        // wired to the item's action.
        m._controller.fireActivate("x")
        XCTAssertEqual(fired, ["x"])
    }

    // MARK: - Keyboard nav shares the list highlight (wrap + skip)

    func testKeyboardNavWrapsAndSkipsSeparatorsAndDisabled() {
        let m = ThemedMenu(palette: theme())
        m.items = [.init("A"), .separator(),
                   .init("B"), .init(id: "c", title: "C", isEnabled: false), .init("D")]
        m._controller.moveHighlight(1); XCTAssertEqual(m.menuProbe.highlightedID, "A")
        m._controller.moveHighlight(1); XCTAssertEqual(m.menuProbe.highlightedID, "B", "skips the separator")
        m._controller.moveHighlight(1); XCTAssertEqual(m.menuProbe.highlightedID, "D", "skips the disabled C")
        m._controller.moveHighlight(1); XCTAssertEqual(m.menuProbe.highlightedID, "A", "wraps to the first (MUI)")
        m._controller.moveHighlight(-1); XCTAssertEqual(m.menuProbe.highlightedID, "D", "wraps back to the last")
    }

    // MARK: - Per-row AX (only actionable rows are exposed; activating runs the action)

    func testAXVendsMenuItemsAndPressActivates() {
        var fired: [String] = []
        let m = ThemedMenu(palette: theme())
        m.items = [.init(id: "a", title: "Apple", action: { fired.append("a") }),
                   .separator(),
                   .init(id: "b", title: "Banana", isEnabled: false)]
        // Only the one actionable row is exposed as a menu item (separator + disabled
        // excluded). The SwiftUI rows carry the real per-row `.isButton` AX
        // (`vendsRowAXElements`); the live VoiceOver press is proven in prism, and the
        // AXPress-equivalent (a row activation) runs the item's action here.
        XCTAssertEqual(m.menuProbe.axMenuItemLabels, ["Apple"], "only the actionable row is a menu item")
        m._controller.fireActivate("a")
        XCTAssertEqual(fired, ["a"], "activating the actionable row runs its action")
    }

    // MARK: - Open / dismiss + monitor lifecycle (the load-bearing risk)

    func testOpenInstallsMonitorsAndDismissRemovesThem() {
        let (m, anchor) = anchoredMenu([.init("A"), .init("B")])
        XCTAssertFalse(m.menuProbe.hasKeyMonitor, "no monitor before open")
        m.present(from: anchor)
        let open = m.menuProbe
        XCTAssertTrue(open.isOpen)
        XCTAssertTrue(open.hasKeyMonitor, "open installs the local keyDown monitor")
        XCTAssertTrue(open.hasMouseMonitor, "and the outside-click monitor")
        m.dismiss(animated: false)
        let closed = m.menuProbe
        XCTAssertFalse(closed.isOpen)
        XCTAssertFalse(closed.hasKeyMonitor, "dismiss removes the keyDown monitor (else it swallows the host's keys globally)")
        XCTAssertFalse(closed.hasMouseMonitor, "and the outside-click monitor")
    }

    func testInvalidateTearsDownMonitors() {
        let (m, anchor) = anchoredMenu([.init("A")])
        m.present(from: anchor)
        m.invalidate()
        XCTAssertFalse(m.menuProbe.hasKeyMonitor)
        XCTAssertFalse(m.menuProbe.hasMouseMonitor)
        XCTAssertFalse(m.menuProbe.isOpen)
    }

    func testDismissIsIdempotent() {
        let (m, anchor) = anchoredMenu([.init("A")])
        m.present(from: anchor)
        m.dismiss(animated: false)
        m.dismiss(animated: false)          // must not crash / double-fire
        XCTAssertFalse(m.menuProbe.isOpen)
    }

    func testNoPreHighlightByDefault() {
        let (m, anchor) = anchoredMenu([.init("A"), .init("B")])
        m.present(from: anchor)
        XCTAssertNil(m.menuProbe.highlightedID, "an action menu opens with nothing lit (native NSMenu)")
        m.dismiss(animated: false)
    }

    func testHighlightsFirstOnOpenSkipsLeadingSeparator() {
        let (m, anchor) = anchoredMenu([.separator(), .init("A"), .init("B")]) { $0.highlightsFirstOnOpen = true }
        m.present(from: anchor)
        XCTAssertEqual(m.menuProbe.highlightedID, "A", "opt-in pre-highlights the first ENABLED row")
        m.dismiss(animated: false)
    }

    // MARK: - Preview seam (deterministic capture — the hosted list's `highlight` is
    // the vertical preview override now, so a caller-set highlight must survive open)

    func testVerticalPreviewOpenKeepsCallerHighlight() {
        let (m, anchor) = anchoredMenu([.init("A"), .init("B"), .init("C")])
        m.previewAnchor = anchor
        m.previewHighlight = "B"
        m.previewOpen = true
        XCTAssertTrue(m.menuProbe.isOpen, "previewOpen presents the menu (no dismiss monitors)")
        XCTAssertEqual(m.menuProbe.highlightedID, "B",
                       "a caller-set previewHighlight survives the preview open (not cleared)")
        m.previewOpen = false
    }

    func testActivatingHighlightClosesAndRuns() {
        var fired = false
        let (m, anchor) = anchoredMenu([.init(id: "a", title: "A", action: { fired = true })]) { $0.highlightsFirstOnOpen = true }
        m.present(from: anchor)
        XCTAssertTrue(m.menuProbe.isOpen)
        m._controller.activateHighlight()       // ⏎ on the highlight
        XCTAssertTrue(fired, "Enter on the highlight runs the action")
        XCTAssertFalse(m.menuProbe.isOpen, "and closes the menu")
        XCTAssertFalse(m.menuProbe.hasKeyMonitor, "activation tears down the keyDown monitor (no global key swallow)")
        XCTAssertFalse(m.menuProbe.hasMouseMonitor, "and the outside-click monitor")
    }

    // MARK: - keyDown monitor routing (swallow owned keys, pass the rest through)

    func testKeyDownSwallowsOwnedKeysAndPassesOthers() {
        let (m, anchor) = anchoredMenu([.init("A"), .init("B")])
        m.present(from: anchor)
        XCTAssertNil(m._handleKey(keyDown(125)), "↓ is swallowed")
        XCTAssertEqual(m.menuProbe.highlightedID, "A", "and moves the highlight")
        XCTAssertNil(m._handleKey(keyDown(125)))
        XCTAssertEqual(m.menuProbe.highlightedID, "B")
        let letter = keyDown(0, chars: "a")
        XCTAssertTrue(m._handleKey(letter) === letter, "an unowned key passes through UNCHANGED (host IME safe)")
        XCTAssertEqual(m.menuProbe.highlightedID, "B", "and does not move the highlight")
        XCTAssertNil(m._handleKey(keyDown(53)), "Esc is swallowed")
        XCTAssertFalse(m.menuProbe.isOpen, "and dismisses the menu")
        let afterClose = keyDown(125)
        XCTAssertTrue(m._handleKey(afterClose) === afterClose, "once closed the monitor passes every key through (guard isOpen)")
    }

    func testTabDismissesButPassesThrough() {
        let (m, anchor) = anchoredMenu([.init("A")])
        m.present(from: anchor)
        let tab = keyDown(48)
        XCTAssertTrue(m._handleKey(tab) === tab, "Tab is NOT swallowed (no focus trap)")
        XCTAssertFalse(m.menuProbe.isOpen, "but it dismisses the menu")
    }

    func testEnterKeyActivatesHighlightAndCloses() {
        var fired = false
        let (m, anchor) = anchoredMenu([.init(id: "a", title: "A", action: { fired = true })]) { $0.highlightsFirstOnOpen = true }
        m.present(from: anchor)
        XCTAssertNil(m._handleKey(keyDown(36)), "⏎ is swallowed")
        XCTAssertTrue(fired, "⏎ activates the highlight")
        XCTAssertFalse(m.menuProbe.isOpen, "and closes the menu")
    }

    // MARK: - Context menu (present at a point) + deferred mouse monitor

    func testContextMenuDefersMouseMonitor() {
        let (m, anchor) = anchoredMenu([.init("A"), .init("B")])
        guard let win = anchor.window else { return XCTFail("no host window") }
        m.present(at: CGPoint(x: 40, y: 40), in: win)
        XCTAssertTrue(m.menuProbe.hasKeyMonitor, "the keyDown monitor arms synchronously")
        XCTAssertFalse(m.menuProbe.hasMouseMonitor, "the outside-click monitor is DEFERRED (the opening click must pass first)")
        pump()
        XCTAssertTrue(m.menuProbe.hasMouseMonitor, "and arms on the next runloop turn")
        m.dismiss(animated: false)
    }

    func testContextMenuDismissedBeforeDeferredArmDoesNotLeak() {
        let (m, anchor) = anchoredMenu([.init("A")])
        guard let win = anchor.window else { return XCTFail("no host window") }
        m.present(at: CGPoint(x: 40, y: 40), in: win)
        m.dismiss(animated: false)              // close BEFORE the deferred arm fires
        pump()
        XCTAssertFalse(m.menuProbe.hasMouseMonitor, "a menu closed before the deferred arm installs no monitor (no leak)")
        XCTAssertFalse(m.menuProbe.isOpen)
    }

    // MARK: - Placement → Grow-origin corner

    func testDropDownResolvesTopLeadingWithRoomBelow() throws {
        guard let vf = NSScreen.main?.visibleFrame else { throw XCTSkip("no screen") }
        let (m, anchor) = anchoredMenuAt(CGPoint(x: vf.midX, y: vf.midY), [.init("A"), .init("B"), .init("C")])
        m.present(from: anchor)
        XCTAssertEqual(m.menuProbe.resolvedCorner, .topLeading, "room below ⇒ drop down, Grow from the top-leading corner")
        XCTAssertTrue(m.menuProbe.reduceMotionRespected, "no live fade is left running under reduce-motion")
        m.dismiss(animated: false)
    }

    func testDropDownFlipsAboveAtBottomEdge() throws {
        guard let vf = NSScreen.main?.visibleFrame else { throw XCTSkip("no screen") }
        let (m, anchor) = anchoredMenuAt(CGPoint(x: vf.midX, y: vf.minY + 2), [.init("A"), .init("B"), .init("C")])
        m.present(from: anchor)
        XCTAssertEqual(m.menuProbe.resolvedCorner, .bottomLeading, "no room below ⇒ flip above, Grow from the bottom-leading corner")
        m.dismiss(animated: false)
    }

    /// A menu with one submenu row ("More" → Sub 1/2/3) between two leaf rows.
    private func cascadeItems() -> [ThemedMenu.MenuItem] {
        [.init("A"),
         .init(id: "more", title: "More", submenu: [
            .init(id: "s1", title: "Sub 1"),
            .init(id: "s2", title: "Sub 2"),
            .init(id: "s3", title: "Sub 3"),
         ]),
         .init("B")]
    }

    func testSubmenuChildrenAutoSetChevron() {
        let m = ThemedMenu(palette: theme())
        m.items = cascadeItems()
        XCTAssertTrue(m.items[1].hasSubmenu, "non-empty submenu auto-sets hasSubmenu")
        XCTAssertEqual(m._controller.items[1].trailing, .chevron, "a submenu row → trailing chevron")
    }

    func testOpenSubmenuShowsChildRows() {
        let (m, anchor) = anchoredMenu(cascadeItems())
        m.present(from: anchor)
        XCTAssertFalse(m.menuProbe.childOpen, "no child until opened")
        m._openSubmenu("more")
        let p = m.menuProbe
        XCTAssertTrue(p.childOpen, "opening a submenu row shows the child")
        XCTAssertEqual(p.childRowID, "more")
        XCTAssertEqual(p.childRowCount, 3, "the child hosts the submenu's rows")
        XCTAssertTrue(p.leafIsChild, "the active leaf is now the child (keys route there)")
        m.dismiss(animated: false)
    }

    func testProviderRowActivatesAsFolder() {
        // Gate coverage: activating a provider-only row opens its child (does NOT
        // run a leaf action).
        var leafActionFired = false
        let items: [ThemedMenu.MenuItem] = [
            .init(id: "branch", title: "Switch Branch",
                  action: { leafActionFired = true },
                  submenuProvider: { [.init("main")] }),
        ]
        let (m, anchor) = anchoredMenu(items)
        m.present(from: anchor)
        m._activate("branch")
        XCTAssertTrue(m.menuProbe.childOpen, "activating a provider row opens the child (folder gate)")
        XCTAssertFalse(leafActionFired, "a provider/folder row's own action is ignored")
        m.dismiss(animated: false)
    }

    func testRightArrowOpensAndLeftClosesSubmenu() {
        let (m, anchor) = anchoredMenu(cascadeItems())
        m.present(from: anchor)
        m._controller.moveHighlight(1)                 // A
        m._controller.moveHighlight(1)                 // More (the submenu row)
        XCTAssertEqual(m.menuProbe.highlightedID, "more")
        XCTAssertNil(m._handleKey(keyDown(124)), "→ is swallowed")
        XCTAssertTrue(m.menuProbe.childOpen, "→ on a submenu row opens the child")
        XCTAssertNil(m._handleKey(keyDown(123)), "← is swallowed")
        XCTAssertFalse(m.menuProbe.childOpen, "← closes the child (back to the parent level)")
        XCTAssertEqual(m.menuProbe.highlightedID, "more", "the parent row stays highlighted")
        m.dismiss(animated: false)
    }

    func testArrowsRouteToTheOpenChild() {
        let (m, anchor) = anchoredMenu(cascadeItems())
        m.present(from: anchor)
        m._openSubmenu("more")
        XCTAssertEqual(m.menuProbe.childHighlightedID, "s1", "openSubmenu lit the child's first row")
        XCTAssertNil(m._handleKey(keyDown(125)), "↓ swallowed")
        XCTAssertEqual(m.menuProbe.childHighlightedID, "s2", "↓ moves the CHILD highlight (keys route to the leaf)")
        m.dismiss(animated: false)
    }

    func testActivatingChildLeafBubblesDismissAndRunsAction() {
        var fired: [String] = []
        let items: [ThemedMenu.MenuItem] = [
            .init(id: "more", title: "More", submenu: [
                .init(id: "s1", title: "Sub 1", action: { fired.append("s1") }),
            ]),
        ]
        let (m, anchor) = anchoredMenu(items)
        m.present(from: anchor)
        m._openSubmenu("more")
        XCTAssertTrue(m.menuProbe.childOpen)
        m._child?._activate("s1")                // click a child leaf row
        XCTAssertEqual(fired, ["s1"], "the child leaf's action runs")
        XCTAssertFalse(m.menuProbe.isOpen, "and the WHOLE chain dismisses (bubbles to the root)")
        XCTAssertFalse(m.menuProbe.childOpen)
    }

    func testSubmenuRowActivationOpensChildNotItsAction() {
        var fired = false
        let items: [ThemedMenu.MenuItem] = [
            .init(id: "more", title: "More", submenu: [.init(id: "s1", title: "Sub 1")], action: { fired = true }),
        ]
        let (m, anchor) = anchoredMenu(items)
        m.present(from: anchor)
        m._activate("more")                      // ⏎ / click on the submenu row
        XCTAssertFalse(fired, "a submenu row's own action is ignored — opening the child IS its activation")
        XCTAssertTrue(m.menuProbe.childOpen, "activating a submenu row opens the child")
        m.dismiss(animated: false)
    }

    func testEscClosesOneLevelThenDismisses() {
        let (m, anchor) = anchoredMenu(cascadeItems())
        m.present(from: anchor)
        m._openSubmenu("more")
        XCTAssertTrue(m.menuProbe.childOpen)
        XCTAssertNil(m._handleKey(keyDown(53)), "Esc swallowed")
        XCTAssertFalse(m.menuProbe.childOpen, "Esc closes the submenu level first")
        XCTAssertTrue(m.menuProbe.isOpen, "the root stays open")
        XCTAssertNil(m._handleKey(keyDown(53)))
        XCTAssertFalse(m.menuProbe.isOpen, "a second Esc dismisses the root")
    }

    func testDismissClosesTheChild() {
        let (m, anchor) = anchoredMenu(cascadeItems())
        m.present(from: anchor)
        m._openSubmenu("more")
        XCTAssertTrue(m.menuProbe.childOpen)
        m.dismiss(animated: false)
        XCTAssertFalse(m.menuProbe.childOpen, "dismiss closes the child too")
        XCTAssertFalse(m.menuProbe.isOpen)
    }

    // MARK: - Deferred submenu (submenuProvider)

    func testProviderPresentThenFill() {
        let items: [ThemedMenu.MenuItem] = [
            .init(id: "branch", title: "Switch Branch",
                  submenuProvider: { [.init(id: "main", title: "main"), .init(id: "dev", title: "develop")] }),
        ]
        let (m, anchor) = anchoredMenu(items)
        m.present(from: anchor)
        m._openSubmenu("branch")
        XCTAssertTrue(m.menuProbe.childOpen, "the child opens immediately")
        XCTAssertEqual(m.menuProbe.childRowCount, 1, "synchronously shows a single Loading… row")
        XCTAssertEqual(m._child?._controller.items.first?.isDisabled, true, "the Loading… row is disabled")
        pump()                                             // let the async provider + assignment run (FIFO)
        XCTAssertEqual(m.menuProbe.childRowCount, 2, "the child fills with the resolved rows")
        XCTAssertEqual(m.menuProbe.childHighlightedID, "main", "highlightFirst lights the first resolved row")
        m.dismiss(animated: false)
    }

    func testProviderEmptyResultShowsNoItemsRow() {
        let items: [ThemedMenu.MenuItem] = [
            .init(id: "branch", title: "Switch Branch", submenuProvider: { [] }),
        ]
        let (m, anchor) = anchoredMenu(items)
        m.present(from: anchor)
        m._openSubmenu("branch")
        pump()
        XCTAssertEqual(m.menuProbe.childRowCount, 1, "an empty result shows a single row")
        XCTAssertEqual(m._child?._controller.items.first?.isDisabled, true, "the No items row is disabled")
        m.dismiss(animated: false)
    }

    func testProviderStaleResolveIsDroppedAfterClose() {
        let items: [ThemedMenu.MenuItem] = [
            .init(id: "branch", title: "Switch Branch", submenuProvider: { [.init("main")] }),
        ]
        let (m, anchor) = anchoredMenu(items)
        m.present(from: anchor)
        m._openSubmenu("branch")
        XCTAssertEqual(m.menuProbe.childRowCount, 1, "loading row shown")
        m._closeChild()                                    // tear the child down BEFORE the async resolves
        XCTAssertFalse(m.menuProbe.childOpen)
        pump()                                             // the awaited result must be dropped, not repopulate
        XCTAssertFalse(m.menuProbe.childOpen, "the torn-down child is not repopulated")
        m.dismiss(animated: false)
    }

    func testStaticChildrenWinOverProvider() {
        var providerConsulted = false
        let items: [ThemedMenu.MenuItem] = [
            .init(id: "more", title: "More",
                  submenu: [.init(id: "s1", title: "Sub 1"), .init(id: "s2", title: "Sub 2")],
                  submenuProvider: { providerConsulted = true; return [.init("P")] }),
        ]
        let (m, anchor) = anchoredMenu(items)
        m.present(from: anchor)
        m._openSubmenu("more")
        XCTAssertEqual(m.menuProbe.childRowCount, 2, "static children render immediately")
        pump()
        XCTAssertFalse(providerConsulted, "the provider is not consulted when static children exist")
        XCTAssertEqual(m.menuProbe.childRowCount, 2, "and the static rows are unchanged")
        m.dismiss(animated: false)
    }

    // MARK: - Submenu cascade (N-level)

    /// A two-level cascade: More → Deep → G1/G2.
    private func deepCascadeItems() -> [ThemedMenu.MenuItem] {
        [.init(id: "more", title: "More", submenu: [
            .init(id: "deep", title: "Deep", submenu: [
                .init(id: "g1", title: "G1"),
                .init(id: "g2", title: "G2"),
            ]),
        ])]
    }

    func testChildOpensGrandchild() {
        let (m, anchor) = anchoredMenu(deepCascadeItems())
        m.present(from: anchor)
        m._openSubmenu("more")
        XCTAssertTrue(m.menuProbe.childOpen, "the level-1 child opens")
        m._child?._openSubmenu("deep")           // open a grandchild from the child
        XCTAssertTrue(m._child?.menuProbe.childOpen ?? false, "a child now opens its grandchild (N-level)")
        // menuProbe.childRowCount = THIS menu's child's row count, so the level-1
        // child's childRowCount is the grandchild's own row count.
        XCTAssertEqual(m._child?.menuProbe.childRowCount, 2, "the grandchild hosts Deep's rows")
        m.dismiss(animated: false)
    }

    func testDismissTearsDownWholeDeepChain() {
        let (m, anchor) = anchoredMenu(deepCascadeItems())
        m.present(from: anchor)
        m._openSubmenu("more")
        m._child?._openSubmenu("deep")
        XCTAssertTrue(m._child?.menuProbe.childOpen ?? false, "grandchild open before dismiss")
        m.dismiss(animated: false)
        XCTAssertFalse(m.menuProbe.isOpen, "root closed")
        XCTAssertFalse(m.menuProbe.childOpen, "child closed (children-first teardown)")
    }

    func testEscClosesDeepChainOneLevelAtATime() {
        let (m, anchor) = anchoredMenu(deepCascadeItems())
        m.present(from: anchor)
        m._openSubmenu("more")
        m._child?._openSubmenu("deep")
        XCTAssertTrue(m._child?.menuProbe.childOpen ?? false, "grandchild open")
        XCTAssertNil(m._handleKey(keyDown(53)), "Esc swallowed")
        XCTAssertFalse(m._child?.menuProbe.childOpen ?? true, "first Esc closes the deepest (grandchild) level")
        XCTAssertTrue(m.menuProbe.childOpen, "the level-1 child stays open")
        XCTAssertNil(m._handleKey(keyDown(53)))
        XCTAssertFalse(m.menuProbe.childOpen, "second Esc closes the child level")
        XCTAssertTrue(m.menuProbe.isOpen, "the root stays open")
        XCTAssertNil(m._handleKey(keyDown(53)))
        XCTAssertFalse(m.menuProbe.isOpen, "third Esc dismisses the root")
    }

    func testCloseChildTearsDownDeeperLevels() {
        // The mechanism a hover-onto-a-non-submenu-row uses: closeChild() must
        // recursively collapse EVERY deeper level, not just the direct child.
        let (m, anchor) = anchoredMenu(deepCascadeItems())
        m.present(from: anchor)
        m._openSubmenu("more")
        m._child?._openSubmenu("deep")
        XCTAssertTrue(m._child?.menuProbe.childOpen ?? false, "grandchild open")
        m._closeChild()                          // collapse from the root
        XCTAssertFalse(m.menuProbe.childOpen, "the whole open chain collapses (child + grandchild)")
        m.dismiss(animated: false)
    }

    func testRightArrowOnNonSubmenuRowPassesThrough() {
        let (m, anchor) = anchoredMenu(cascadeItems())
        m.present(from: anchor)
        m._controller.moveHighlight(1)                 // A — a leaf row with no submenu
        XCTAssertEqual(m.menuProbe.highlightedID, "A")
        let right = keyDown(124)
        XCTAssertTrue(m._handleKey(right) === right, "→ on a non-submenu row passes through UNCHANGED (host IME safe)")
        XCTAssertFalse(m.menuProbe.childOpen, "and opens nothing")
        m.dismiss(animated: false)
    }

    func testLeftArrowAtRootPassesThrough() {
        let (m, anchor) = anchoredMenu(cascadeItems())
        m.present(from: anchor)
        let left = keyDown(123)
        XCTAssertTrue(m._handleKey(left) === left, "← at the root with no open child passes through UNCHANGED (host IME safe)")
        m.dismiss(animated: false)
    }

    // MARK: - Horizontal presentation (.toolbar / .labeledToolbar — the menu bar)

    /// A/Folder(→S1,S2)/B, laid out as a horizontal bar. Folder is the one submenu item.
    private func horizontalItems() -> [ThemedMenu.MenuItem] {
        [.init("A"),
         .init(id: "folder", title: "Folder", submenu: [.init(id: "s1", title: "S1"),
                                                         .init(id: "s2", title: "S2")]),
         .init("B")]
    }

    func testToolbarPresentationMapsItemsToBar() {
        let m = ThemedMenu(palette: theme())
        m.presentation = .toolbar
        m.items = horizontalItems()
        XCTAssertEqual(m.menuProbe.presentation, .toolbar, "the root reports its horizontal presentation")
        XCTAssertEqual(m._toolbar?.toolBarProbe.itemCount, 3, "3 menu items → 3 toolbar items (composed ThemedToolBar)")
        XCTAssertEqual(m.menuProbe.rowCount, 3, "the probe row count reads the bar's item count when horizontal")
    }

    func testHorizontalArrowsMoveAlongTheBar() {
        let (m, anchor) = anchoredMenu(horizontalItems()) { $0.presentation = .toolbar }
        m.present(from: anchor)
        XCTAssertNil(m._handleKey(keyDown(124)), "→ swallowed")
        XCTAssertEqual(m.menuProbe.highlightedID, "A", "→ lights the first bar item")
        XCTAssertNil(m._handleKey(keyDown(124)))
        XCTAssertEqual(m.menuProbe.highlightedID, "folder", "→ moves to the NEXT item along the bar")
        XCTAssertNil(m._handleKey(keyDown(123)), "← swallowed")
        XCTAssertEqual(m.menuProbe.highlightedID, "A", "← moves to the PREVIOUS item")
        XCTAssertNil(m._handleKey(keyDown(123)))
        XCTAssertEqual(m.menuProbe.highlightedID, "B", "← wraps to the last (MUI wrap, horizontal)")
        m.dismiss(animated: false)
    }

    func testHorizontalUpArrowIsInert() {
        let (m, anchor) = anchoredMenu(horizontalItems()) { $0.presentation = .toolbar }
        m.present(from: anchor)
        let up = keyDown(126)
        XCTAssertTrue(m._handleKey(up) === up, "↑ on a top bar has no meaning → passes through (host/IME safe)")
        m.dismiss(animated: false)
    }

    func testHorizontalDownOpensChildBelowAndChildIsVertical() {
        let (m, anchor) = anchoredMenu(horizontalItems()) { $0.presentation = .toolbar }
        m.present(from: anchor)
        _ = m._handleKey(keyDown(124))                  // A
        _ = m._handleKey(keyDown(124))                  // Folder
        XCTAssertEqual(m.menuProbe.highlightedID, "folder")
        XCTAssertNil(m._handleKey(keyDown(125)), "↓ swallowed")
        XCTAssertTrue(m.menuProbe.childOpen, "↓ on a folder bar-item opens its child (below)")
        XCTAssertEqual(m.menuProbe.childRowID, "folder")
        XCTAssertEqual(m._child?.menuProbe.presentation, .vertical, "a horizontal root's child is a VERTICAL dropdown")
        XCTAssertEqual(m._child?.menuProbe.rowCount, 2, "the child hosts the submenu's rows")
        XCTAssertTrue(m.menuProbe.leafIsChild, "keys now route to the open child")
        m.dismiss(animated: false)
    }

    func testHorizontalDownOnLeafOpensNothing() {
        let (m, anchor) = anchoredMenu(horizontalItems()) { $0.presentation = .toolbar }
        m.present(from: anchor)
        _ = m._handleKey(keyDown(124))                  // A (a leaf)
        let down = keyDown(125)
        XCTAssertTrue(m._handleKey(down) === down, "↓ on a non-folder bar item passes through (nothing to open)")
        XCTAssertFalse(m.menuProbe.childOpen)
        m.dismiss(animated: false)
    }

    func testHorizontalEnterActivatesLeafAndDismisses() {
        var fired = false
        let items: [ThemedMenu.MenuItem] = [
            .init(id: "a", title: "A", action: { fired = true }),
            .init(id: "folder", title: "Folder", submenu: [.init(id: "s1", title: "S1")]),
        ]
        let (m, anchor) = anchoredMenu(items) { $0.presentation = .toolbar }
        m.present(from: anchor)
        _ = m._handleKey(keyDown(124))                  // highlight A
        XCTAssertEqual(m.menuProbe.highlightedID, "a")
        XCTAssertNil(m._handleKey(keyDown(36)), "⏎ swallowed")
        XCTAssertTrue(fired, "⏎ on a highlighted leaf runs its action")
        XCTAssertFalse(m.menuProbe.isOpen, "and dismisses the bar")
    }

    func testHorizontalClickOpensFolderChild() {
        let (m, anchor) = anchoredMenu(horizontalItems()) { $0.presentation = .toolbar }
        m.present(from: anchor)
        m._toolbar?.simulateItemTapForTesting(1)        // item 1 == "folder" (bar items are 1:1 with menu items)
        XCTAssertTrue(m.menuProbe.childOpen, "clicking a folder bar-item opens its child")
        XCTAssertEqual(m.menuProbe.childRowID, "folder")
        m.dismiss(animated: false)
    }

    func testHorizontalPreviewHighlightLightsMatchingBarItem() throws {
        let m = ThemedMenu(palette: theme())
        m.presentation = .toolbar
        m.items = horizontalItems()
        let tb = try XCTUnwrap(m._toolbar, "a .toolbar root builds its composed ThemedToolBar")
        m.previewHighlight = "folder"
        XCTAssertEqual(tb.toolBarProbe.forcedItem, 1, "previewHighlight forces the matching bar item (index 1) lit")
        XCTAssertEqual(m.previewHighlight, "folder", "the getter round-trips the horizontal preview id")
        m.previewHighlight = nil
        XCTAssertNil(tb.toolBarProbe.forcedItem, "clearing it unlights the bar")
    }

    func testEscDismissesHorizontalRoot() {
        let (m, anchor) = anchoredMenu(horizontalItems()) { $0.presentation = .toolbar }
        m.present(from: anchor)
        XCTAssertNil(m._handleKey(keyDown(53)), "Esc swallowed")
        XCTAssertFalse(m.menuProbe.isOpen, "Esc on a horizontal root with no open child dismisses it")
    }

    // MARK: - Type to filter

    private func filterItems(_ fired: @escaping (String) -> Void = { _ in }) -> [ThemedMenu.MenuItem] {
        [.header("Layout"),
         .init("Tile") { fired("Tile") }, .init("Stack") { fired("Stack") }, .init("Float") { fired("Float") },
         .header("Window"),
         .init("Close") { fired("Close") }, .init("Rename") { fired("Rename") }]
    }

    private func filterMenu(_ items: [ThemedMenu.MenuItem]? = nil) -> (ThemedMenu, NSView) {
        let (m, anchor) = anchoredMenu(items ?? filterItems()) { $0.filtersByTyping = true }
        m.present(from: anchor)
        return (m, anchor)
    }

    private func type(_ text: String, into m: ThemedMenu) {
        for ch in text { XCTAssertNil(m._handleKey(keyDown(0, chars: String(ch))), "\(ch) is swallowed") }
    }

    func testFilteringIsOptIn() {
        let (m, anchor) = anchoredMenu(filterItems())
        m.present(from: anchor)
        let letter = keyDown(0, chars: "l")
        XCTAssertTrue(m._handleKey(letter) === letter)
        XCTAssertEqual(m.menuProbe.filterText, "")
        XCTAssertEqual(m.menuProbe.rowCount, 7)
        m.dismiss(animated: false)
    }

    func testTypingNarrowsTheRowsAndLightsTheFirstMatch() {
        let (m, _) = filterMenu()
        XCTAssertNil(m.menuProbe.highlightedID, "opening lights nothing by itself")
        type("lo", into: m)
        XCTAssertEqual(m.menuProbe.filterText, "lo")
        XCTAssertEqual(m.menuProbe.rowTitles, ["Layout", "Float", "Window", "Close"])
        XCTAssertEqual(m.menuProbe.highlightedID, "Float", "the first match, not its header")
        type("s", into: m)
        XCTAssertEqual(m.menuProbe.rowTitles, ["Window", "Close"], "a group without a match leaves with its header")
        XCTAssertEqual(m.menuProbe.highlightedID, "Close")
        m.dismiss(animated: false)
    }

    func testBackspaceWidensTheFilterAndIsInertWhenEmpty() {
        let (m, _) = filterMenu()
        type("clo", into: m)
        XCTAssertEqual(m.menuProbe.rowTitles, ["Window", "Close"])
        for left in ["cl", "c", ""] {
            XCTAssertNil(m._handleKey(keyDown(51, chars: "\u{7F}")))
            XCTAssertEqual(m.menuProbe.filterText, left)
        }
        XCTAssertEqual(m.menuProbe.rowCount, 7, "an empty filter shows every row")
        XCTAssertEqual(m.menuProbe.highlightedID, "Tile")
        XCTAssertNil(m._handleKey(keyDown(51, chars: "\u{7F}")), "swallowed with nothing to delete")
        XCTAssertTrue(m.menuProbe.isOpen)
        m.dismiss(animated: false)
    }

    func testReturnRunsTheFirstMatch() {
        var fired: [String] = []
        let (m, _) = filterMenu(filterItems { fired.append($0) })
        type("ren", into: m)
        XCTAssertNil(m._handleKey(keyDown(36, chars: "\r")))
        XCTAssertEqual(fired, ["Rename"])
        XCTAssertFalse(m.menuProbe.isOpen)
    }

    func testNoMatchShowsAnInertRowAndReturnKeepsTheMenuOpen() {
        var fired: [String] = []
        let (m, _) = filterMenu(filterItems { fired.append($0) })
        type("xyz", into: m)
        XCTAssertEqual(m.menuProbe.rowTitles, ["No match"])
        XCTAssertNil(m.menuProbe.highlightedID)
        XCTAssertNil(m._handleKey(keyDown(36, chars: "\r")))
        XCTAssertNil(m._handleKey(keyDown(125, chars: "\u{F701}")))
        XCTAssertNil(m.menuProbe.highlightedID, "↓ finds nothing to light")
        XCTAssertEqual(fired, [])
        XCTAssertTrue(m.menuProbe.isOpen)
        m.dismiss(animated: false)
    }

    func testEscClosesAtOnceWhateverTheFilterHolds() {
        let (m, _) = filterMenu()
        type("lo", into: m)
        XCTAssertNil(m._handleKey(keyDown(53, chars: "\u{1B}")))
        XCTAssertFalse(m.menuProbe.isOpen)
    }

    func testEveryKeyStaysInAFilteringMenu() {
        let (m, _) = filterMenu()
        let command = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0,
                                       windowNumber: 0, context: nil, characters: "w",
                                       charactersIgnoringModifiers: "w", isARepeat: false, keyCode: 13)!
        XCTAssertNil(m._handleKey(command), "a ⌘-chord")
        XCTAssertNil(m._handleKey(keyDown(48, chars: "\t")), "Tab")
        XCTAssertNil(m._handleKey(keyDown(123, chars: "\u{F702}")), "←")
        XCTAssertNil(m._handleKey(keyDown(124, chars: "\u{F703}")), "→")
        XCTAssertEqual(m.menuProbe.filterText, "")
        XCTAssertTrue(m.menuProbe.isOpen)
        m.dismiss(animated: false)
    }

    func testSpaceTypesAndArrowsMoveWhileFiltering() {
        let (m, _) = filterMenu([.init("New Window"), .init("New Tab"), .init("Newsfeed")])
        type("new ", into: m)
        XCTAssertEqual(m.menuProbe.filterText, "new ")
        XCTAssertEqual(m.menuProbe.rowCount, 3, "a trailing space does not narrow")
        XCTAssertNil(m._handleKey(keyDown(125, chars: "\u{F701}")))
        XCTAssertEqual(m.menuProbe.highlightedID, "New Tab")
        type("w", into: m)
        XCTAssertEqual(m.menuProbe.rowTitles, ["New Window"])
        m.dismiss(animated: false)
    }

    func testReopeningStartsWithAnEmptyFilter() {
        let (m, anchor) = filterMenu()
        type("lo", into: m)
        m.present(from: anchor)
        XCTAssertEqual(m.menuProbe.filterText, "", "presented again while open")
        type("lo", into: m)
        m.dismiss(animated: false)
        m.present(from: anchor)
        XCTAssertEqual(m.menuProbe.filterText, "")
        XCTAssertEqual(m.menuProbe.rowCount, 7)
        XCTAssertNil(m.menuProbe.highlightedID)
        m.dismiss(animated: false)
    }

    /// The lit row is already the first match, so the highlight does not change.
    func testTypingScrollsTheFirstMatchIntoView() throws {
        let (m, _) = filterMenu((0..<60).map { .init("row \($0)\($0 < 20 ? "" : " q")") })
        let list = try XCTUnwrap(m._controller.hostView)
        func rowIsAt(_ place: (CGRect) -> Bool) -> Bool {       // SwiftUI lays out on a later turn
            for _ in 0..<100 {
                if let row = m._controller.rowRects["row 20 q"], place(row) { return true }
                RunLoop.main.run(until: Date().addingTimeInterval(0.02))
            }
            return false
        }
        for _ in 0...20 { XCTAssertNil(m._handleKey(keyDown(125, chars: "\u{F701}"))) }
        XCTAssertTrue(rowIsAt { $0.minY > 0 && $0.maxY <= list.bounds.height }, "the arrows scroll down to it")
        type("q", into: m)
        XCTAssertEqual(m.menuProbe.highlightedID, "row 20 q")
        XCTAssertTrue(rowIsAt { $0.minY == 0 }, "it is the first row now")
        m.dismiss(animated: false)
    }

    func testNewItemsAreFilteredByTheTextAlreadyTyped() {
        let (m, _) = filterMenu()
        type("lo", into: m)
        m.items = [.init("Slow"), .init("Fast")]
        XCTAssertEqual(m.menuProbe.rowTitles, ["Slow"])
        m.dismiss(animated: false)
    }

    func testTypingClosesAnOpenSubmenu() {
        let (m, _) = filterMenu([.init("Alpha"), .init(id: "more", title: "More", submenu: [.init("Mode")])])
        m._openSubmenu("more")
        XCTAssertTrue(m.menuProbe.childOpen)
        type("m", into: m)
        XCTAssertFalse(m.menuProbe.childOpen)
        XCTAssertEqual(m.menuProbe.rowTitles, ["More"], "the filter is the root's")
        XCTAssertNil(m._handleKey(keyDown(124, chars: "\u{F703}")))
        XCTAssertTrue(m.menuProbe.childOpen, "→ still opens a matched folder")
        m.dismiss(animated: false)
    }

    func testFilteringKeepsTheTopEdgeAndTheWidth() throws {
        guard let vf = NSScreen.main?.visibleFrame else { throw XCTSkip("no screen") }
        // Once with room below, once flipped above: the shrinking menu must not flip back.
        for y in [vf.midY, vf.minY + 2] {
            let (m, anchor) = anchoredMenuAt(CGPoint(x: vf.midX, y: y), filterItems())
            m.filtersByTyping = true
            m.present(from: anchor)
            let opened = m.menuProbe
            type("ren", into: m)
            let narrowed = m.menuProbe
            XCTAssertLessThan(narrowed.menuFrame.height, opened.menuFrame.height)
            XCTAssertEqual(narrowed.menuFrame.maxY, opened.menuFrame.maxY)
            XCTAssertEqual(narrowed.menuFrame.width, opened.menuFrame.width)
            XCTAssertEqual(narrowed.menuFrame.minX, opened.menuFrame.minX)
            XCTAssertEqual(narrowed.resolvedCorner, opened.resolvedCorner)
            m.dismiss(animated: false)
        }
    }

    func testTheWidthFitsTheFilterBoxAndTheNoMatchRow() {
        let (m, _) = filterMenu([.init("A")])
        let narrow = m.menuProbe.menuFrame.width
        m.noMatchText = "Nothing here matches that"
        let forNoMatch = m.menuProbe.menuFrame.width
        XCTAssertGreaterThan(forNoMatch, narrow)
        m.filterPlaceholder = "Type the name of a layout or a window"
        XCTAssertGreaterThan(m.menuProbe.menuFrame.width, forNoMatch)
        m.dismiss(animated: false)
    }

    func testAHorizontalMenuDoesNotFilter() {
        let (m, anchor) = anchoredMenu(horizontalItems()) { $0.presentation = .toolbar; $0.filtersByTyping = true }
        m.present(from: anchor)
        let letter = keyDown(0, chars: "a")
        XCTAssertTrue(m._handleKey(letter) === letter)
        XCTAssertEqual(m.menuProbe.filterText, "")
        m.dismiss(animated: false)
    }

    // MARK: - What facet's PopupMenu does (each opt-in)

    /// facet's menu of a workspace header.
    private func layoutItems(current: String? = "Stack") -> [ThemedMenu.MenuItem] {
        let icon = NSImage(size: NSSize(width: 8, height: 8))
        return [.header("Section").tinted(.secondary),
                ThemedMenu.MenuItem("Rename", icon: icon).tinted(.secondary),
                .header("Layout").tinted(.primary)]
            + ["Tile", "Stack", "Float"].map {
                ThemedMenu.MenuItem(id: $0, title: $0, icon: icon, isChecked: $0 == current).tinted(.primary)
            }
    }

    func testLettersMoveAndEveryKeyStaysInAMenuThatOwnsTheKeyboard() {
        let (m, anchor) = anchoredMenu(layoutItems()) { $0.ownsKeyboard = true }
        m.present(from: anchor)
        let steps: [(NSEvent, String)] = [
            (keyDown(38, chars: "j"), "Rename"), (keyDown(38, chars: "j"), "Tile"),
            (keyDown(45, chars: "n", .control), "Stack"), (keyDown(40, chars: "k"), "Tile"),
            (keyDown(35, chars: "p", .control), "Rename"),
            (keyDown(0, chars: "a"), "Rename"), (keyDown(48, chars: "\t"), "Rename"),
            (keyDown(13, chars: "w", .command), "Rename"), (keyDown(38, chars: "j", .command), "Rename"),
            (keyDown(123, chars: "\u{F702}"), "Rename"), (keyDown(124, chars: "\u{F703}"), "Rename"),
        ]
        for (i, (key, lit)) in steps.enumerated() {
            XCTAssertNil(m._handleKey(key), "step \(i) is swallowed")
            XCTAssertEqual(m.menuProbe.highlightedID, lit, "step \(i)")
        }
        XCTAssertTrue(m.menuProbe.isOpen, "Tab does not close it")
        XCTAssertNil(m._handleKey(keyDown(53)))
        XCTAssertFalse(m.menuProbe.isOpen)
    }

    func testLettersMoveInTheSubmenuOfAMenuThatOwnsTheKeyboard() {
        let (m, anchor) = anchoredMenu(cascadeItems()) { $0.ownsKeyboard = true }
        m.present(from: anchor)
        m._openSubmenu("more")
        XCTAssertNil(m._handleKey(keyDown(38, chars: "j")))
        XCTAssertEqual(m.menuProbe.childHighlightedID, "s2")
        m.dismiss(animated: false)
    }

    /// Through the monitor itself: what it returns decides whether the host gets the key.
    func testTheMonitorKeepsTheMenusKeysFromTheHost() {
        final class Host: NSView {
            var keys: [UInt16] = []
            override var acceptsFirstResponder: Bool { true }
            override func keyDown(with event: NSEvent) { keys.append(event.keyCode) }
        }
        final class KeyWindow: NSWindow { override var canBecomeKey: Bool { true } }
        let win = KeyWindow(contentRect: NSRect(x: -5000, y: -5000, width: 100, height: 60),
                            styleMask: [.borderless], backing: .buffered, defer: false)
        win.isReleasedWhenClosed = false
        let host = Host(frame: NSRect(x: 0, y: 0, width: 100, height: 60))
        win.contentView = host
        win.makeKeyAndOrderFront(nil)
        win.makeFirstResponder(host)
        defer { win.orderOut(nil) }
        let m = ThemedMenu.make(palette: theme(), items: [.init("A"), .init("B")])
        func send(_ codes: [UInt16]) -> [UInt16] {
            host.keys = []
            for code in codes { NSApplication.shared.sendEvent(keyDown(code, chars: "a", in: win)) }
            return host.keys
        }
        XCTAssertEqual(send([125, 0]), [125, 0], "with the menu closed the host gets both")
        m.present(from: host)
        XCTAssertEqual(send([125, 0]), [0], "↓ is the menu's, the letter is not")
        XCTAssertEqual(m.menuProbe.highlightedID, "A")
        m.ownsKeyboard = true
        XCTAssertEqual(send([125, 0]), [])
        m.dismiss(animated: false)
        XCTAssertEqual(send([125, 0]), [125, 0])
    }

    func testOtherAppsCloseTheMenuOnlyWhenAsked() {
        let (plain, plainAnchor) = anchoredMenu([.init("A")])
        plain.present(from: plainAnchor)
        XCTAssertEqual(plain.menuProbe.hasOtherAppMonitors, [false, false])
        plain.dismiss(animated: false)

        let (m, anchor) = anchoredMenu(cascadeItems()) { $0.dismissesFromOtherApps = true }
        m.present(from: anchor)
        XCTAssertEqual(m.menuProbe.hasOtherAppMonitors, [true, true])
        m.handleOtherAppKeyDown(keyDown(125))
        XCTAssertNil(m.menuProbe.highlightedID, "the other app's ↓ is its own")
        m._openSubmenu("more")
        m.handleOtherAppKeyDown(keyDown(53))
        XCTAssertFalse(m.menuProbe.childOpen, "Esc closes a level, as it does in the menu")
        XCTAssertTrue(m.menuProbe.isOpen)
        m.handleOtherAppKeyDown(keyDown(53))
        XCTAssertFalse(m.menuProbe.isOpen)
        XCTAssertEqual(m.menuProbe.hasOtherAppMonitors, [false, false])
        m.present(from: anchor)
        m.invalidate()
        XCTAssertEqual(m.menuProbe.hasOtherAppMonitors, [false, false])
    }

    func testAContextMenuWatchesOtherAppsClicksFromTheNextTurn() throws {
        let (m, anchor) = anchoredMenu([.init("A")]) { $0.dismissesFromOtherApps = true }
        m.present(at: CGPoint(x: 40, y: 40), in: try XCTUnwrap(anchor.window))
        XCTAssertEqual(m.menuProbe.hasOtherAppMonitors, [false, true])
        pump()
        XCTAssertEqual(m.menuProbe.hasOtherAppMonitors, [true, true])
        m.dismiss(animated: false)
    }

    /// A host on the screen with room around it, and a menu open at a point in it.
    private func pointMenu(_ configure: (ThemedMenu) -> Void = { _ in }) throws -> (ThemedMenu, NSWindow) {
        guard let vf = NSScreen.main?.visibleFrame else { throw XCTSkip("no screen") }
        let (m, anchor) = anchoredMenuAt(CGPoint(x: vf.midX, y: vf.midY), cascadeItems())
        configure(m)
        let win = try XCTUnwrap(anchor.window)
        win.isReleasedWhenClosed = false
        m.present(at: CGPoint(x: 40, y: 40), in: win)
        return (m, win)
    }

    /// The host grows at its bottom edge, as facet's tree does when it gets a row.
    private func addARow(to win: NSWindow) {
        var frame = win.frame
        frame.size.height += 30
        frame.origin.y -= 30
        win.setFrame(frame, display: false)
    }

    func testAMenuAtAPointClosesWhenItsHostMovesOrChangesSize() throws {
        let (resized, resizedHost) = try pointMenu()
        addARow(to: resizedHost)
        XCTAssertFalse(resized.menuProbe.isOpen)
        let (moved, movedHost) = try pointMenu()
        movedHost.setFrameOrigin(CGPoint(x: movedHost.frame.minX - 50, y: movedHost.frame.minY))
        XCTAssertFalse(moved.menuProbe.isOpen)
    }

    func testAMenuAtAPointStaysWhereItOpenedWhenAsked() throws {
        let (m, win) = try pointMenu { $0.dismissesOnHostFrameChange = false; $0.filtersByTyping = true }
        let opened = m.menuProbe.menuFrame
        m._openSubmenu("more")
        let submenu = m._child?.menuProbe.menuFrame
        addARow(to: win)
        win.setFrameOrigin(CGPoint(x: win.frame.minX - 50, y: win.frame.minY))
        XCTAssertTrue(m.menuProbe.isOpen)
        XCTAssertEqual(m.menuProbe.menuFrame, opened)
        XCTAssertTrue(m.menuProbe.childOpen)
        XCTAssertEqual(m._child?.menuProbe.menuFrame, submenu)
        // Typing places the menu again.
        type("b", into: m)
        XCTAssertEqual(m.menuProbe.rowTitles, ["B"])
        XCTAssertEqual(m.menuProbe.menuFrame.maxY, opened.maxY)
        XCTAssertEqual(m.menuProbe.menuFrame.minX, opened.minX)
        m.dismiss(animated: false)
    }

    func testAMenuAtAPointClosesWithItsHost() throws {
        for closesOnFrameChange in [true, false] {
            let (m, win) = try pointMenu { $0.dismissesOnHostFrameChange = closesOnFrameChange }
            win.close()
            XCTAssertFalse(m.menuProbe.isOpen, "dismissesOnHostFrameChange \(closesOnFrameChange)")
        }
    }

    func testADropDownFollowsItsAnchorWhateverTheOptionSays() throws {
        let (m, win) = try pointMenu { $0.dismissesOnHostFrameChange = false }
        m.dismiss(animated: false)
        let anchor = try XCTUnwrap(win.contentView?.subviews.first)
        m.present(from: anchor)
        let opened = m.menuProbe.menuFrame
        win.setFrameOrigin(CGPoint(x: win.frame.minX - 50, y: win.frame.minY))
        XCTAssertTrue(m.menuProbe.isOpen)
        XCTAssertEqual(m.menuProbe.menuFrame, opened.offsetBy(dx: -50, dy: 0))
        m.dismiss(animated: false)
    }

    /// A list's `onSecondaryClick` hears of the click in a monitor of its own, which may run
    /// before the menu's.
    func testARightClickElsewhereMovesAnOpenContextMenu() throws {
        let (m, anchor) = anchoredMenu(layoutItems()) { $0.highlightsCheckedOnOpen = true }
        let win = try XCTUnwrap(anchor.window)
        var edges: [Bool] = []
        m.onOpenChange = { edges.append($0) }
        func rightClick(_ p: CGPoint) {
            NSApplication.shared.sendEvent(NSEvent.mouseEvent(
                with: .rightMouseDown, location: p, modifierFlags: [], timestamp: 0,
                windowNumber: win.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
            pump()
        }
        for listFirst in [true, false] {
            func watch() -> Any? {
                NSEvent.addLocalMonitorForEvents(matching: .rightMouseDown) { ev in
                    MainActor.assumeIsolated { m.present(at: ev.locationInWindow, in: win) }
                    return ev
                }
            }
            var monitor = listFirst ? watch() : nil
            m.present(at: CGPoint(x: 10, y: 40), in: win)
            pump()
            if !listFirst { monitor = watch() }
            _ = m._handleKey(keyDown(125))
            XCTAssertEqual(m.menuProbe.highlightedID, "Float")
            let before = m.menuProbe.menuFrame
            edges = []
            rightClick(CGPoint(x: 60, y: 20))
            XCTAssertTrue(m.menuProbe.isOpen, "listFirst \(listFirst)")
            XCTAssertEqual(edges, [false, true])
            XCTAssertNotEqual(m.menuProbe.menuFrame.origin, before.origin)
            XCTAssertEqual(m.menuProbe.highlightedID, "Stack", "it opens as a new menu does")
            monitor.map(NSEvent.removeMonitor)
            rightClick(CGPoint(x: 10, y: 10))
            XCTAssertFalse(m.menuProbe.isOpen, "a click that opens nothing still closes it")
        }
    }

    /// The pointer lights the rows of a menu whose app is not active.
    func testTheRowsFollowThePointerInAnyApp() throws {
        let (m, anchor) = anchoredMenu([.init("A")])
        m.present(from: anchor)
        let host = try XCTUnwrap(m._controller.hostView)
        host.updateTrackingAreas()
        XCTAssertTrue(host.trackingAreas.contains { $0.owner === host && $0.options.contains([.activeAlways, .mouseMoved]) })
        m.dismiss(animated: false)
    }

    func testATitleTakesRoomOnlyWhenThereIsOne() {
        let (m, anchor) = anchoredMenu([.init("A"), .init("B")])
        m.present(from: anchor)
        let untitled = m.menuProbe
        XCTAssertEqual(untitled.headBand, 0)
        m.title = "Desktop 1"
        let titled = m.menuProbe
        XCTAssertGreaterThan(titled.headBand, 20)
        XCTAssertEqual(titled.menuFrame.height, untitled.menuFrame.height + titled.headBand)
        m.title = "A title wider than any of the rows"
        XCTAssertGreaterThan(m.menuProbe.menuFrame.width, titled.menuFrame.width, "it is measured too")
        m.title = ""
        XCTAssertEqual(m.menuProbe.menuFrame, untitled.menuFrame)
        m.dismiss(animated: false)
    }

    func testATitleSitsAboveTheFilterBox() {
        let (m, _) = filterMenu()
        let filtering = m.menuProbe
        m.title = "Window"
        XCTAssertGreaterThan(m.menuProbe.headBand, filtering.headBand)
        type("ren", into: m)
        XCTAssertEqual(m.menuProbe.rowTitles, ["Window", "Rename"])
        m.dismiss(animated: false)
    }

    func testAHorizontalMenuHasNoTitle() {
        let (m, anchor) = anchoredMenu(horizontalItems()) { $0.presentation = .toolbar }
        m.present(from: anchor)
        let before = m.menuProbe.menuFrame
        m.title = "Desktop 1"
        XCTAssertEqual(m.menuProbe.menuFrame, before)
        m.dismiss(animated: false)
    }

    func testATintColoursTheWholeRowAndItsHeader() {
        let m = ThemedMenu(palette: theme())
        m.items = [.header("Tags").tinted(.secondary), .init("Tag").tinted(.secondary),
                   .init("Close", isDestructive: true), .init("Quit", isDestructive: true).tinted(.primary),
                   .init("Plain")]
        let rows = m._controller.items
        XCTAssertEqual(rows.map(\.tint), [.secondary, .secondary, .error, .primary, .none])
        XCTAssertEqual(rows.map(\.tintsContent), [true, true, false, true, false],
                       "isDestructive alone keeps its bar")
    }

    func testACheckColumnKeepsTheIconOfACheckedRow() {
        let icon = NSImage(size: NSSize(width: 8, height: 8))
        let m = ThemedMenu(palette: theme())
        m.items = [.init(id: "a", title: "A", icon: icon, isChecked: true), .init("B", icon: icon),
                   ThemedMenu.MenuItem(id: "c", title: "C", icon: icon, isChecked: true).tinted(.secondary)]
        XCTAssertFalse(m._controller.items[0].image === icon, "by default the checkmark takes its place")
        XCTAssertFalse(m._controller.items[0].isEmphasized)
        m.showsCheckColumn = true
        let rows = m._controller.items
        XCTAssertTrue(rows.allSatisfy { $0.image === icon })
        XCTAssertEqual(rows.map(\.axChecked), [true, false, true])
        XCTAssertEqual(rows.map(\.isEmphasized), [true, false, true])
        XCTAssertEqual(rows.map(\.tint), [.primary, .none, .secondary], "a tint of its own wins")
        XCTAssertTrue(m._controller.style.reservesLeadingImageColumn)
        m.items = [.init("Rename"), .init("Delete")]
        XCTAssertFalse(m._controller.style.reservesLeadingImageColumn, "no icon, no icon column")
        m.showsCheckColumn = false
        XCTAssertTrue(m._controller.style.reservesLeadingImageColumn, "the one gutter of a plain menu stays")
    }

    func testOpeningOnTheCheckedRow() {
        func lit(_ items: [ThemedMenu.MenuItem]) -> String? {
            let (m, anchor) = anchoredMenu(items) { $0.highlightsCheckedOnOpen = true }
            m.present(from: anchor)
            defer { m.dismiss(animated: false) }
            return m.menuProbe.highlightedID
        }
        XCTAssertEqual(lit(layoutItems()), "Stack")
        XCTAssertEqual(lit(layoutItems(current: nil)), "Rename", "the first row, not its header")
        XCTAssertEqual(lit([.init("A"), .init(id: "b", title: "B", isChecked: true, isEnabled: false)]), "A",
                       "a disabled row cannot be lit")
    }

    func testTheArrowsStopAtTheEndsWhenAsked() {
        let (m, anchor) = anchoredMenu(layoutItems(current: nil)) { $0.wrapsHighlight = false }
        m.present(from: anchor)
        for _ in 0..<6 { XCTAssertNil(m._handleKey(keyDown(125))) }
        XCTAssertEqual(m.menuProbe.highlightedID, "Float")
        for _ in 0..<6 { XCTAssertNil(m._handleKey(keyDown(126))) }
        XCTAssertEqual(m.menuProbe.highlightedID, "Rename")
        m.presentation = .toolbar
        for _ in 0..<9 { _ = m._handleKey(keyDown(124)) }
        XCTAssertEqual(m.menuProbe.highlightedID, "Float", "along a bar too")
        m.dismiss(animated: false)
    }

    func testTheWidthStaysInItsRange() {
        let long = String(repeating: "wide ", count: 30)
        let (m, anchor) = anchoredMenu([.init("A")])
        m.present(from: anchor)
        XCTAssertEqual(m.menuProbe.menuFrame.width, 120, "the default")
        m.widthRange = 180...360
        XCTAssertEqual(m.menuProbe.menuFrame.width, 180)
        m.items = [.init(long)]
        XCTAssertEqual(m.menuProbe.menuFrame.width, 360)
        m.items = [.init("A")]
        m.title = long
        XCTAssertEqual(m.menuProbe.menuFrame.width, 360, "a title past it is cut")
        m.dismiss(animated: false)
    }

    func testASubmenuLooksLikeItsMenu() {
        let (m, anchor) = anchoredMenu(cascadeItems()) {
            $0.wrapsHighlight = false; $0.highlightLook = .tinted; $0.showsCheckColumn = true
            $0.widthRange = 200...360; $0.title = "Title"
        }
        m.present(from: anchor)
        m._openSubmenu("more")
        let style = m._child?._controller.style
        XCTAssertEqual(style?.wrapsHighlight, false)
        XCTAssertEqual(style?.selectionInk, .wash)
        XCTAssertEqual(style?.showsCheckColumn, true)
        XCTAssertEqual(m._child?.menuProbe.menuFrame.width, 200)
        XCTAssertEqual(m._child?.menuProbe.headBand, 0)
        m.dismiss(animated: false)
    }

    // MARK: - The lit row is one that can be chosen, and in view

    func testThePointerDoesNotLightARowThatCannotBeChosen() {
        let (m, _) = filterMenu([.init("A"), .init("B", isEnabled: false), .header("H", id: "h")])
        var reported: [String?] = []
        m._controller.setHover("A")
        m._controller.onHover = { reported.append($0) }
        for id in ["B", "h", nil] as [String?] {
            m._controller.setHover(id)
            XCTAssertEqual(m.menuProbe.highlightedID, "A")
        }
        XCTAssertEqual(reported, ["B", "h", nil], "the host still hears where the pointer is")
        type("xyz", into: m)
        m._controller.setHover(m._controller.items[0].id)
        XCTAssertNil(m.menuProbe.highlightedID, "No match")
        m.dismiss(animated: false)
    }

    /// Whether `row` comes to lie whole inside the list, and where the list is scrolled to.
    private func waitForRow(_ row: String, in m: ThemedMenu, _ place: (CGRect, CGFloat) -> Bool) -> Bool {
        let height = m._controller.hostView?.bounds.height ?? 0
        for _ in 0..<100 {                                      // SwiftUI lays out on a later turn
            if let rect = m._controller.rowRects[row], place(rect, height) { return true }
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }
        return false
    }

    func testAMenuOpensScrolledToTheRowItLights() {
        let items = (0..<60).map { ThemedMenu.MenuItem(id: "\($0)", title: "row \($0)", isChecked: $0 == 45) }
        let (m, anchor) = anchoredMenu(items) { $0.highlightsCheckedOnOpen = true }
        for pass in ["opened", "opened again after scrolling away"] {
            m.present(from: anchor)
            XCTAssertTrue(waitForRow("45", in: m) { $0.minY >= 0 && $0.maxY <= $1 }, pass)
            for _ in 0..<40 { _ = m._handleKey(keyDown(126)) }
            XCTAssertTrue(waitForRow("5", in: m) { $0.minY >= 0 && $0.maxY <= $1 })
            m.dismiss(animated: false)
        }
    }

    func testTheFirstMatchScrollsIntoViewPastDisabledRows() {
        let items = (0..<60).map { ThemedMenu.MenuItem(id: "\($0)", title: "row", isEnabled: $0 >= 30) }
        let (m, _) = filterMenu(items)
        type("r", into: m)
        XCTAssertEqual(m.menuProbe.highlightedID, "30")
        XCTAssertTrue(waitForRow("30", in: m) { $0.minY >= 0 && $0.maxY <= $1 })
        m.dismiss(animated: false)
    }

    func testTheHeaderOfTheFirstMatchStaysInView() {
        let rows = (0..<40).map { ThemedMenu.MenuItem("row \($0)") }
        let (m, _) = filterMenu([.header("First", id: "h")] + rows + [.header("Second")] + [.init("other")])
        type("row", into: m)
        XCTAssertEqual(m.menuProbe.highlightedID, "row 0")
        XCTAssertTrue(waitForRow("row 0", in: m) { rect, _ in rect.minY == 24 }, "under its header, 24 pt high")
        XCTAssertEqual(m._controller.rowRects["h"]?.minY, 0)
        m.dismiss(animated: false)
    }

    // MARK: - Window level

    func testLevelReachesTheMenuAndItsSubmenu() {
        let (m, anchor) = anchoredMenu(cascadeItems())
        m.present(from: anchor)
        XCTAssertEqual(m.menuProbe.panelLevel, .popUpMenu, "the default")
        let raised = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue + 1)
        m._openSubmenu("more")
        m.level = raised
        XCTAssertEqual(m.menuProbe.panelLevel, raised)
        XCTAssertEqual(m._child?.menuProbe.panelLevel, raised, "an open submenu follows")
        m._closeChild()
        m._openSubmenu("more")
        XCTAssertEqual(m._child?.menuProbe.panelLevel, raised, "and so does the next one")
        m.dismiss(animated: false)
    }
}
