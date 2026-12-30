// ThemeKit / WindowShell tests — DETERMINISTIC in headless CI.
// They pin the PURE / POLICY surface of the public
// window-shell factory: the screen-union geometry (verifiable WITHOUT a second
// display via injected frames), the spec → styleMask mapping, the spec → panel
// property propagation, the keyMode → key-eligibility semantics, auto-size clamping,
// the screen-reconfig observer wiring, the fade's end, and the dismiss monitor's keys,
// close button and clicks inside the app. The LIVE window behaviors a shell adds
// (key-on-demand focus, click-through, the multi-display hotplug REFLOW, a click in
// another app, the fade with the display asleep) need real hardware + focus and are
// proven LIVE in prism, not asserted here.

import XCTest
import AppKit
import TestSupport
@testable import ThemeKit

@MainActor
final class WindowShellTests: XCTestCase {

    // MARK: - Screen union (pure; single-display safe)

    func testUnionFrameEmptyIsZero() {
        XCTAssertEqual(unionFrame(of: []), .zero)
    }

    func testUnionFrameSingleIsThatFrame() {
        let f = CGRect(x: 10, y: 20, width: 300, height: 400)
        XCTAssertEqual(unionFrame(of: [f]), f)
    }

    func testUnionFrameSpansAllDisplays() {
        // A 1440-wide main display + a second display to its right, 100pt lower.
        let main = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let right = CGRect(x: 1440, y: -100, width: 1920, height: 1080)
        let u = unionFrame(of: [main, right])
        XCTAssertEqual(u.minX, 0)
        XCTAssertEqual(u.minY, -100)
        XCTAssertEqual(u.maxX, 1440 + 1920)
        XCTAssertEqual(u.maxY, 980)            // right's top wins: y=-100 + height 1080 = 980 > main's 900
        XCTAssertEqual(u.width, 3360)
        XCTAssertEqual(u.height, 1080)         // 980 − (−100)
    }

    func testUnionFrameHandlesNegativeOrigins() {
        let a = CGRect(x: -500, y: -300, width: 200, height: 200)
        let b = CGRect(x: 100, y: 100, width: 200, height: 200)
        let u = unionFrame(of: [a, b])
        XCTAssertEqual(u, CGRect(x: -500, y: -300, width: 800, height: 600))
    }

    // MARK: - Spec → styleMask mapping

    func testStyleMaskBorderlessNonactivatingByDefault() {
        let mask = WindowShellSpec().resolvedStyleMask
        XCTAssertTrue(mask.contains(.borderless))
        XCTAssertTrue(mask.contains(.nonactivatingPanel))
        XCTAssertFalse(mask.contains(.titled))
    }

    func testStyleMaskBorderlessWithoutNonactivating() {
        let mask = WindowShellSpec(chrome: .borderless, nonactivating: false).resolvedStyleMask
        XCTAssertTrue(mask.contains(.borderless))
        XCTAssertFalse(mask.contains(.nonactivatingPanel))
    }

    func testStyleMaskTitledResizableClosable() {
        let mask = WindowShellSpec(chrome: .titled(resizable: true, closable: true)).resolvedStyleMask
        XCTAssertTrue(mask.contains(.titled))
        XCTAssertTrue(mask.contains(.resizable))
        XCTAssertTrue(mask.contains(.closable))
    }

    func testStyleMaskTitledNonResizableNonClosable() {
        let mask = WindowShellSpec(chrome: .titled(resizable: false, closable: false)).resolvedStyleMask
        XCTAssertTrue(mask.contains(.titled))
        XCTAssertFalse(mask.contains(.resizable))
        XCTAssertFalse(mask.contains(.closable))
    }

    func testStyleMaskHUD() {
        let mask = WindowShellSpec(chrome: .hud).resolvedStyleMask
        XCTAssertTrue(mask.contains(.hudWindow))
        XCTAssertTrue(mask.contains(.utilityWindow))
        XCTAssertTrue(mask.contains(.titled))
    }

    // MARK: - Spec → panel property propagation

    func testFactoryPropagatesSpecToPanel() {
        let spec = WindowShellSpec(level: .popUpMenu,
                                   collectionBehavior: [.canJoinAllSpaces, .ignoresCycle],
                                   clickThrough: true,
                                   hasShadow: false,
                                   isOpaque: true)
        let p = makeWindowShell(spec)
        XCTAssertEqual(p.level, .popUpMenu)
        XCTAssertTrue(p.collectionBehavior.contains(.canJoinAllSpaces))
        XCTAssertTrue(p.collectionBehavior.contains(.ignoresCycle))
        XCTAssertTrue(p.ignoresMouseEvents)
        XCTAssertFalse(p.hasShadow)
        XCTAssertTrue(p.isOpaque)
        XCTAssertTrue(p.isFloatingPanel)
        XCTAssertFalse(p.hidesOnDeactivate)        // long-lived: shells do NOT auto-hide
    }

    /// `hidesOnDeactivate` is an opt-in: the default spec keeps the long-lived
    /// shell discipline, and setting the knob reaches the panel (an edit popover
    /// that should leave with its app).
    func testHidesOnDeactivateIsOptIn() {
        XCTAssertFalse(WindowShellSpec().hidesOnDeactivate)
        var spec = WindowShellSpec(keyMode: .always)
        spec.hidesOnDeactivate = true
        let p = makeWindowShell(spec)
        XCTAssertTrue(p.hidesOnDeactivate)
        XCTAssertTrue(p.canBecomeKey, "the knob changes nothing else in the spec")
    }

    /// `resizable` gives a BORDERLESS shell the OS edge resize (facet's tree
    /// panel), which no `Chrome` case does; off by default, and it touches no other
    /// bit of the mask.
    func testResizableIsOptInAndReachesABorderlessPanel() {
        XCTAssertFalse(WindowShellSpec().resizable)
        XCTAssertFalse(WindowShellSpec().resolvedStyleMask.contains(.resizable))
        var spec = WindowShellSpec(keyMode: .onDemand)
        spec.resizable = true
        XCTAssertEqual(spec.resolvedStyleMask, [.borderless, .resizable, .nonactivatingPanel])
        let p = makeWindowShell(spec)
        XCTAssertTrue(p.styleMask.contains(.resizable))
        XCTAssertFalse(p.styleMask.contains(.titled))
        XCTAssertTrue(p.becomesKeyOnlyIfNeeded, "the knob changes nothing else in the spec")
    }

    /// A titled chrome already carries its own `resizable`; the knob adds the same
    /// bit, so either one is enough.
    func testResizableOnATitledChrome() {
        var spec = WindowShellSpec(chrome: .titled(resizable: false, closable: true))
        XCTAssertFalse(spec.resolvedStyleMask.contains(.resizable))
        spec.resizable = true
        XCTAssertTrue(spec.resolvedStyleMask.contains(.resizable))
        XCTAssertTrue(spec.resolvedStyleMask.contains(.titled))
    }

    // MARK: - keyMode → key eligibility

    func testKeyModeNeverCannotBecomeKey() {
        let p = makeWindowShell(WindowShellSpec(keyMode: .never))
        XCTAssertFalse(p.canBecomeKey)
        XCTAssertFalse(p.becomesKeyOnlyIfNeeded)
    }

    func testKeyModeOnDemandIsKeyOnlyIfNeeded() {
        let p = makeWindowShell(WindowShellSpec(keyMode: .onDemand))
        XCTAssertTrue(p.canBecomeKey)
        XCTAssertTrue(p.becomesKeyOnlyIfNeeded)
    }

    /// `keyMode` is live: a host gates key at run time (facet's tree panel takes
    /// key only in keyboard navigation), and `becomesKeyOnlyIfNeeded` keeps what
    /// the spec set.
    func testKeyModeCanBeGatedAtRunTime() {
        let p = makeWindowShell(WindowShellSpec(keyMode: .onDemand))
        p.keyMode = .never
        XCTAssertFalse(p.canBecomeKey)
        p.keyMode = .onDemand
        XCTAssertTrue(p.canBecomeKey)
        XCTAssertTrue(p.becomesKeyOnlyIfNeeded)
    }

    func testKeyModeAlwaysCanBecomeKey() {
        let p = makeWindowShell(WindowShellSpec(keyMode: .always))
        XCTAssertTrue(p.canBecomeKey)
        XCTAssertFalse(p.becomesKeyOnlyIfNeeded)
    }

    func testSizeShellToContentClampsAndPinsTopLeft() {
        let p = makeWindowShell(WindowShellSpec())
        p.setFrame(NSRect(x: 100, y: 200, width: 50, height: 40), display: false)
        let label = NSTextField(labelWithString: "A reasonably long label string")
        p.contentView = label
        let topBefore = p.frame.maxY

        sizeShellToContent(p)
        let fit = label.fittingSize
        XCTAssertGreaterThan(fit.width, 0)
        XCTAssertEqual(p.contentView!.frame.width, fit.width, accuracy: 0.5)
        XCTAssertEqual(p.frame.maxY, topBefore, accuracy: 0.5)   // top-left stays pinned

        sizeShellToContent(p, max: CGSize(width: 10, height: 8))
        XCTAssertLessThanOrEqual(p.contentView!.frame.width, 10.5)
        XCTAssertLessThanOrEqual(p.contentView!.frame.height, 8.5)
    }

    func testScreenReconfigGlueFiresOnScreenParameterChange() {
        let glue = ScreenReconfigGlue()
        let exp = expectation(description: "screen reconfig callback")
        glue.start { exp.fulfill() }
        NotificationCenter.default.post(name: NSApplication.didChangeScreenParametersNotification,
                                        object: nil)
        wait(for: [exp], timeout: 60)
        glue.stop()
    }

    func testScreenReconfigGlueStopSilencesCallback() {
        let glue = ScreenReconfigGlue()
        var fired = false
        glue.start { fired = true }
        glue.stop()
        NotificationCenter.default.post(name: NSApplication.didChangeScreenParametersNotification,
                                        object: nil)
        // Drain the main queue so any (erroneously) still-registered block would run.
        runMainLoop(for: 0)
        XCTAssertFalse(fired)
    }

    // MARK: - Fade

    /// The fade ends on a timer, so nothing here waits for Core Animation. The alpha
    /// is read again later: an animation still running when the timer fires would
    /// pull it back to 0, and the next non-animated show would be invisible.
    func testFadeOutOrdersOutAndLeavesThePanelOpaque() {
        let p = shownShell()
        ShellFade(duration: 0.05).fadeOut(p)
        XCTAssertTrue(p.isVisible, "the panel is up while it fades")
        runMainLoop(for: 0.4)
        XCTAssertFalse(p.isVisible)
        XCTAssertEqual(p.alphaValue, 1)
    }

    func testFadeOutKeepsAPanelShownAgainMeanwhile() {
        let p = shownShell()
        var generation = 0
        let mine = generation
        ShellFade(duration: 0.05).fadeOut(p) { generation == mine }
        generation += 1
        ShellFade(duration: 0.05).fadeIn(p)
        runMainLoop(for: 0.4)
        XCTAssertTrue(p.isVisible)
        p.orderOut(nil)
    }

    // MARK: - Dismiss monitor
    //
    // The key and close-button paths, and a click in another window of this app, run here
    // through AppKit's own dispatch. A click in another app needs that app, and is proven
    // live in prism.

    func testDismissMonitorStopIsIdempotent() {
        let monitor = ShellDismissMonitor()
        let p = makeWindowShell(WindowShellSpec())
        monitor.onOtherAppClick = true
        monitor.onCommandW = true
        monitor.onCloseButton = true
        monitor.start(panel: p) { }
        monitor.stop()
        monitor.stop()                                   // idempotent, no crash
    }

    /// The global monitor hands over all of these: a press on the shell's title bar, a
    /// click on the candidate list of an input method, and a click in another app.
    func testAClickOnAWindowOfThisProcessIsNotAClickInAnotherApp() throws {
        let p = shownShell()
        let list = shownCandidateList()
        let monitor = ShellDismissMonitor()
        XCTAssertTrue(monitor.landedInThisApp(try click(on: p.windowNumber)))
        XCTAssertTrue(monitor.landedInThisApp(try click(on: list.windowNumber)))
        XCTAssertFalse(monitor.landedInThisApp(try click(on: 0)))
        p.orderOut(nil)
        list.orderOut(nil)
    }

    func testAClickOnTheCandidateListLeavesTheShellUp() throws {
        let p = shownShell()
        let text = NSTextView(frame: NSRect(x: 0, y: 0, width: 120, height: 50))
        p.contentView = text
        XCTAssertTrue(p.makeFirstResponder(text))
        let list = shownCandidateList()
        let overlay = makeWindowShell(WindowShellSpec(keyMode: .never))
        let window = NSPanel(contentRect: NSRect(x: 0, y: 300, width: 120, height: 80),
                             styleMask: [.titled, .nonactivatingPanel], backing: .buffered, defer: false)
        overlay.setFrame(NSRect(x: 0, y: 200, width: 120, height: 80), display: false)
        overlay.orderFrontRegardless()
        window.orderFrontRegardless()
        let monitor = ShellDismissMonitor()
        var dismissals = 0
        monitor.start(panel: p) { dismissals += 1 }
        func clicks(on other: NSWindow) throws -> Int {
            dismissals = 0
            NSApp.sendEvent(try click(on: other.windowNumber))
            return dismissals
        }

        XCTAssertEqual(try clicks(on: list), 1, "nothing is being converted")
        text.setMarkedText("かんじ", selectedRange: NSRange(location: 3, length: 0),
                           replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertTrue(text.hasMarkedText())
        XCTAssertEqual(try clicks(on: list), 0)
        XCTAssertEqual(try clicks(on: overlay), 1, "a shell of the app that never takes key")
        XCTAssertEqual(try clicks(on: window), 1, "a window of the app that can take key")
        text.unmarkText()
        XCTAssertEqual(try clicks(on: list), 1)

        monitor.stop()
        for shown in [p, list, overlay, window] as [NSWindow] { shown.orderOut(nil) }
    }

    func testTheCloseButtonClosesThePanelUnlessTheMonitorWantsIt() throws {
        let p = shownShell()
        let monitor = ShellDismissMonitor()
        var dismissals = 0
        monitor.start(panel: p) { dismissals += 1 }
        try pressCloseButton(of: p)
        XCTAssertEqual(dismissals, 0)
        XCTAssertFalse(p.isVisible)
        monitor.stop()
    }

    func testTheCloseButtonAsksTheHostAndLeavesThePanelUp() throws {
        let p = shownShell()
        let monitor = ShellDismissMonitor()
        monitor.onCloseButton = true
        var dismissals = 0
        monitor.start(panel: p) { dismissals += 1 }
        try pressCloseButton(of: p)
        XCTAssertEqual(dismissals, 1)
        XCTAssertTrue(p.isVisible, "the host closes it, with its fade")
        p.performClose(nil)
        XCTAssertEqual(dismissals, 2)
        XCTAssertTrue(p.isVisible)

        monitor.stop()
        try pressCloseButton(of: p)
        XCTAssertEqual(dismissals, 2)
        XCTAssertFalse(p.isVisible, "a stopped monitor gives the button back to AppKit")
    }

    /// The shell answers `windowShouldClose` itself, so a host keeps the delegate slot,
    /// and a delegate that answers it too has the last word.
    func testAHostDelegateThatAnswersWindowShouldCloseIsAskedInstead() throws {
        final class Host: NSObject, NSWindowDelegate {
            var asked = 0
            func windowShouldClose(_ sender: NSWindow) -> Bool { asked += 1; return false }
        }
        let p = shownShell()
        let host = Host()
        p.delegate = host
        let monitor = ShellDismissMonitor()
        monitor.onCloseButton = true
        var dismissals = 0
        monitor.start(panel: p) { dismissals += 1 }
        try pressCloseButton(of: p)
        XCTAssertEqual(host.asked, 1)
        XCTAssertEqual(dismissals, 0)
        monitor.stop()
        p.orderOut(nil)
    }

    func testAMonitorDroppedWithoutStopGivesTheCloseButtonBack() throws {
        let p = shownShell()
        var monitor: ShellDismissMonitor? = ShellDismissMonitor()
        monitor?.onCloseButton = true
        var dismissals = 0
        monitor?.start(panel: p) { dismissals += 1 }
        monitor = nil
        try pressCloseButton(of: p)
        XCTAssertEqual(dismissals, 0)
        XCTAssertFalse(p.isVisible)
    }

    func testCommandWIsOptInAndNeedsTheShell() throws {
        let p = shownShell()
        let other = shownShell()
        let monitor = ShellDismissMonitor()
        var dismissals = 0
        monitor.start(panel: p) { dismissals += 1 }
        try press("w", 13, .command, in: p)
        XCTAssertEqual(dismissals, 0, "off by default")

        monitor.onCommandW = true
        monitor.start(panel: p) { dismissals += 1 }
        try press("w", 13, .command, in: p)
        XCTAssertEqual(dismissals, 1)
        try press("w", 13, [], in: p)
        try press("w", 13, [.command, .option], in: p)
        try press("w", 13, .command, in: other)
        XCTAssertEqual(dismissals, 1, "a plain w, ⌥⌘W, and ⌘W in another window")
        try press("\u{1b}", 53, [], in: other)
        XCTAssertEqual(dismissals, 2, "Esc is not tied to the shell")

        monitor.start(panel: p, onEscape: false) { dismissals += 1 }
        try press("\u{1b}", 53, [], in: p)
        XCTAssertEqual(dismissals, 2, "⌘W alone does not bring Esc with it")
        try press("w", 13, .command, in: p)
        XCTAssertEqual(dismissals, 3)
        monitor.stop()
        p.orderOut(nil)
        other.orderOut(nil)
    }

    /// Esc cancels a conversion, so the monitor leaves it to the window that converts.
    func testEscDuringAConversionLeavesTheShellUp() throws {
        let shell = shownShell(), other = shownShell()
        let texts = [shell, other].map { window in
            let text = NSTextView(frame: NSRect(x: 0, y: 0, width: 120, height: 50))
            window.contentView = text
            XCTAssertTrue(window.makeFirstResponder(text))
            return text
        }
        func convert(_ text: NSTextView) {
            text.setMarkedText("かんじ", selectedRange: NSRange(location: 3, length: 0),
                               replacementRange: NSRange(location: NSNotFound, length: 0))
            XCTAssertTrue(text.hasMarkedText())
        }
        let monitor = ShellDismissMonitor()
        monitor.onCommandW = true
        var dismissals = 0
        monitor.start(panel: shell) { dismissals += 1 }

        convert(texts[0])
        try press("\u{1b}", 53, [], in: shell)
        XCTAssertEqual(dismissals, 0)
        try press("\u{1b}", 53, [], in: other)
        XCTAssertEqual(dismissals, 1, "typed in a window that converts nothing")
        try press("w", 13, .command, in: shell)
        XCTAssertEqual(dismissals, 2, "⌘W is no key of the conversion")
        texts[0].unmarkText()
        try press("\u{1b}", 53, [], in: shell)
        XCTAssertEqual(dismissals, 3)
        convert(texts[1])
        try press("\u{1b}", 53, [], in: other)
        XCTAssertEqual(dismissals, 3, "another window of the app converts")

        monitor.stop()
        shell.orderOut(nil)
        other.orderOut(nil)
    }

    // MARK: - Helpers

    /// A titled, closable shell on screen, small and in the corner.
    private func shownShell() -> ShellPanel {
        _ = NSApplication.shared
        let p = makeWindowShell(WindowShellSpec(
            keyMode: .onDemand, chrome: .titled(resizable: true, closable: true)))
        p.setFrame(NSRect(x: 0, y: 0, width: 120, height: 80), display: false)
        p.orderFrontRegardless()
        return p
    }

    /// What macOS puts up for Kotoeri: a panel of this process, of no class of ours,
    /// that cannot take key.
    private func shownCandidateList() -> NSPanel {
        let list = NSPanel(contentRect: NSRect(x: 0, y: 100, width: 120, height: 80),
                           styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        list.orderFrontRegardless()
        return list
    }

    private func click(on window: Int) throws -> NSEvent {
        try XCTUnwrap(NSEvent.mouseEvent(
            with: .leftMouseDown, location: NSPoint(x: 60, y: 20), modifierFlags: [], timestamp: 0,
            windowNumber: window, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
    }

    private func pressCloseButton(of p: NSWindow) throws {
        try XCTUnwrap(p.standardWindowButton(.closeButton)).performClick(nil)
    }

    private func press(_ characters: String, _ keyCode: UInt16,
                       _ modifiers: NSEvent.ModifierFlags, in window: NSWindow) throws {
        NSApp.sendEvent(try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0,
            windowNumber: window.windowNumber, context: nil, characters: characters,
            charactersIgnoringModifiers: characters, isARepeat: false, keyCode: keyCode)))
    }
}
