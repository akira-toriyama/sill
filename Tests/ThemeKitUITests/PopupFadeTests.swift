// ThemeKitUI / PopupFade tests — the fade of the three popups (menu · combo dropdown ·
// tooltip), on their real panels. The fade once ran on the content view's layer, where
// an implicit animation never starts: every popup came and went in one frame, and no
// test noticed. So these read the panel's alpha while it is on its way.
//
// The fades here are longer than the widgets' own, so that a loaded host still gets a
// look at one halfway.

import XCTest
import AppKit
import TestSupport
import Palette
import PaletteKit
@testable import ThemeKitUI

@MainActor
final class PopupFadeTests: XCTestCase {

    /// One of the three widgets behind the same few verbs.
    private struct Popup {
        let name: String
        let panel: () -> PopupPanel?
        let setFade: (TimeInterval) -> Void
        let reduceMotion: (Bool) -> Void
        let open: () -> Void
        let close: () -> Void
        /// Open with no fade (`previewOpen` / `previewVisible`).
        let snapOpen: () -> Void
        let picks: () -> Int
    }

    private var hostWindows: [NSWindow] = []

    override func setUp() async throws {
        try XCTSkipIf(NSScreen.screens.isEmpty, "no screen")
    }

    override func tearDown() async throws { hostWindows = [] }

    private func theme() -> ResolvedPalette { resolve(paletteFor("terminal")!) }

    private func anchor() -> NSView {
        let frame = NSRect(x: 300, y: 400, width: 200, height: 46)
        let win = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: true)
        let host = NSView(frame: NSRect(origin: .zero, size: frame.size))
        win.contentView = host
        hostWindows.append(win)
        return host
    }

    private func menu() -> Popup {
        let menu = ThemedMenu(palette: theme()), anchor = anchor()
        var picks = 0
        menu.items = [.init("Alpha") { picks += 1 }, .init("Beta") { picks += 1 }]
        menu.previewAnchor = anchor
        menu.fade.reduceMotion = false
        return Popup(name: "menu", panel: { menu.panel }, setFade: { menu.fade.duration = $0 },
                     reduceMotion: { menu.fade.reduceMotion = $0 },
                     open: { menu.present(from: anchor) }, close: { menu.dismiss() },
                     snapOpen: { menu.previewOpen = true }, picks: { picks })
    }

    private func combo() -> Popup {
        let combo = ThemedComboBox(palette: theme()), host = anchor()
        var picks = 0
        combo.options = ["one", "two"].map { ThemedComboBox.Item($0) }
        combo.onSelect = { _ in picks += 1 }
        host.addSubview(combo.field)
        combo.field.frame = host.bounds
        combo.fade.reduceMotion = false
        return Popup(name: "combo", panel: { combo.panel }, setFade: { combo.fade.duration = $0 },
                     reduceMotion: { combo.fade.reduceMotion = $0 },
                     open: { _ = combo.field.onMoveDown?() }, close: { _ = combo.field.onEscape?() },
                     snapOpen: { combo.previewOpen = true }, picks: { picks })
    }

    private func tooltip() -> Popup {
        let tip = ThemedTooltip(anchor: anchor(), text: "Add item", palette: theme())
        tip.fade.reduceMotion = false
        return Popup(name: "tooltip", panel: { tip.panel }, setFade: { tip.fade.duration = $0 },
                     reduceMotion: { tip.fade.reduceMotion = $0 },
                     open: { tip.show() }, close: { tip.hide() },
                     snapOpen: { tip.previewVisible = true }, picks: { 0 })
    }

    private func isShown(_ popup: Popup) -> Bool {
        popup.panel()?.isVisible == true && popup.panel()?.alphaValue == 1
    }

    /// A press and a release on the first row, handed to the panel as the app would.
    private func clickFirstRow(of popup: Popup) throws {
        let panel = try XCTUnwrap(popup.panel())
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            panel.sendEvent(try XCTUnwrap(NSEvent.mouseEvent(
                with: type, location: NSPoint(x: panel.frame.width / 2, y: panel.frame.height - 18),
                modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: panel.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)))
        }
    }

    /// Whether `popup` is seen halfway through the fade of 1 s that `change` starts.
    /// AppKit fades a bare panel beside it, and the popup has had its chance once that
    /// one was seen halfway in five looks: a loaded host can stall through a whole fade,
    /// and then both start over after `undo`. At times AppKit does not move the bare
    /// panel's alpha either: there is no fade to see, and the test is skipped. Another
    /// round does not help: in 7 of 60 runs it moved in none of three (2026-12-24).
    private func isSeenToFade(_ popup: Popup, _ change: () -> Void, undo: () -> Void) throws -> Bool {
        for _ in 0 ..< 10 {
            let bare = NSPanel(contentRect: NSRect(x: 300, y: 300, width: 20, height: 20),
                               styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            bare.isReleasedWhenClosed = false
            bare.alphaValue = 0
            bare.orderFrontRegardless()
            defer { bare.orderOut(nil) }
            change()
            NSAnimationContext.runAnimationGroup {
                $0.duration = 1
                $0.timingFunction = CAMediaTimingFunction(name: .easeOut)      // as the popup's
                bare.animator().alphaValue = 1
            }
            var looks = 0
            let end = Date().addingTimeInterval(1.5)
            while Date() < end {
                RunLoop.main.run(until: Date().addingTimeInterval(0.005))
                if let panel = popup.panel(), panel.isVisible,
                   panel.alphaValue > 0.05, panel.alphaValue < 0.95 { return true }
                if bare.alphaValue > 0.2, bare.alphaValue < 0.8 { looks += 1 }
                if looks == 5 { return false }
            }
            runMainLoop(for: 0.1)
            if bare.alphaValue == 0 { break }
            undo()
        }
        throw XCTSkip("AppKit shows no window halfway through a fade on this host now")
    }

    /// Runs `comeBack` while `popup` fades out. A stall can outlast the fade, so each
    /// try leaves it less time, and the last one none.
    private func interruptFadeOut(of popup: Popup, _ comeBack: () -> Void) {
        for seconds in [0.05, 0.05, 0.02, 0.01] {
            popup.close()
            runMainLoop(for: seconds)
            if popup.panel()?.isVisible == true { return comeBack() }
            popup.open()
            XCTAssertTrue(reaches { isShown(popup) }, popup.name)
        }
        popup.close()
        comeBack()
    }

    func testAPopupFadesInAndOut() throws {
        for popup in [menu(), combo(), tooltip()] {
            let isGone = { popup.panel()?.isVisible == false }
            popup.setFade(1)
            let fadesIn = try isSeenToFade(popup, popup.open, undo: { popup.close(); _ = reaches(isGone) })
            XCTAssertTrue(fadesIn, "\(popup.name) fades in")
            XCTAssertTrue(reaches { isShown(popup) }, "\(popup.name) ends opaque")
            let fadesOut = try isSeenToFade(popup, popup.close, undo: { popup.open(); _ = reaches { isShown(popup) } })
            XCTAssertTrue(fadesOut, "\(popup.name) fades out")
            XCTAssertTrue(reaches(isGone), "\(popup.name) leaves the screen")
        }
    }

    func testUnderReduceMotionAPopupComesAndGoesAtOnce() {
        for popup in [menu(), combo(), tooltip()] {
            popup.setFade(1)
            popup.reduceMotion(true)
            popup.open()
            XCTAssertTrue(isShown(popup), popup.name)
            popup.close()
            XCTAssertEqual(popup.panel()?.isVisible, false, popup.name)
        }
    }

    /// A loaded machine can leave the panel's alpha where the fade-in put it.
    func testAPopupWhoseFadeInStallsEndsOpaque() {
        for popup in [menu(), combo(), tooltip()] {
            popup.setFade(0.2)
            popup.open()
            NSAnimationContext.runAnimationGroup { $0.duration = 0; popup.panel()?.animator().alphaValue = 0 }
            XCTAssertEqual(popup.panel()?.alphaValue, 0, popup.name)
            XCTAssertTrue(reaches { isShown(popup) }, popup.name)
        }
    }

    func testAPopupOpenedAgainWhileItFadesStays() {
        for popup in [menu(), combo(), tooltip()] {
            popup.setFade(0.2)
            popup.open()
            XCTAssertTrue(reaches { isShown(popup) }, popup.name)
            interruptFadeOut(of: popup, popup.open)
            runMainLoop(for: 0.6)
            XCTAssertTrue(isShown(popup), "\(popup.name) survives the end of the fade it interrupted")
        }
    }

    /// The show without a fade has a fade-out to overrule, or the popup is up and
    /// transparent.
    func testAPopupShownWithoutAFadeWhileItFadesIsOpaque() {
        for popup in [menu(), combo(), tooltip()] {
            popup.setFade(0.2)
            popup.open()
            XCTAssertTrue(reaches { isShown(popup) }, popup.name)
            interruptFadeOut(of: popup, popup.snapOpen)
            runMainLoop(for: 0.6)
            XCTAssertTrue(isShown(popup), popup.name)
        }
    }

    func testAPopupThatFadesOutTakesNoClick() throws {
        for popup in [menu(), combo()] {
            popup.setFade(1)
            popup.snapOpen()
            runMainLoop(for: 0.2)                       // the rows report where they are
            popup.close()
            XCTAssertEqual(popup.panel()?.isVisible, true, "\(popup.name) is still fading")
            XCTAssertEqual(popup.panel()?.ignoresMouseEvents, true, "a new click goes to the window below \(popup.name)")
            try clickFirstRow(of: popup)
            XCTAssertEqual(popup.picks(), 0, "\(popup.name): a click already on its way picks nothing")

            popup.open()
            XCTAssertEqual(popup.panel()?.ignoresMouseEvents, false, "\(popup.name) takes clicks again")
            try clickFirstRow(of: popup)
            XCTAssertEqual(popup.picks(), 1, "\(popup.name): the pick does not wait for a fade")
            XCTAssertEqual(popup.panel()?.isVisible, false, "\(popup.name) leaves with the pick")
        }
    }

    func testATooltipNeverTakesClicks() {
        let popup = tooltip()
        popup.open()
        XCTAssertEqual(popup.panel()?.ignoresMouseEvents, true)
    }

    /// Nothing is left to show the popup again, so its panel must not stay up.
    func testAPopupWhoseOwnerIsReleasedWhileItFadesLeavesTheScreen() throws {
        let anchor = anchor()
        var menu: ThemedMenu? = ThemedMenu(palette: theme())
        menu?.items = [.init("Alpha")]
        menu?.fade.duration = 0.2
        menu?.fade.reduceMotion = false
        menu?.present(from: anchor)
        let panel = try XCTUnwrap(menu?.panel)
        XCTAssertTrue(reaches { panel.alphaValue == 1 })
        menu?.dismiss()
        weak let released = menu
        menu = nil
        XCTAssertNil(released)
        XCTAssertTrue(panel.isVisible)
        XCTAssertTrue(reaches { !panel.isVisible })
    }
}
