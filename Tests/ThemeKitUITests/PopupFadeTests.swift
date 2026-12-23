// ThemeKitUI / PopupFade tests — the fade of the three popups (menu · combo dropdown ·
// tooltip), on their real panels. The fade once ran on the content view's layer, where
// an implicit animation never starts: every popup came and went in one frame, and no
// test noticed. So these read the panel's alpha while it is on its way.
//
// The fades here are longer than the widgets' own, so that a loaded machine still gets
// a look at one halfway.

import XCTest
import AppKit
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
        let open: () -> Void
        let close: () -> Void
        /// Open with no fade (`previewOpen` / `previewVisible`).
        let snapOpen: () -> Void
        let picks: () -> Int
    }

    private var hostWindows: [NSWindow] = []

    override func setUp() async throws {
        try XCTSkipIf(NSScreen.screens.isEmpty, "no screen")
        try XCTSkipIf(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion, "Reduce Motion is on")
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
        return Popup(name: "menu", panel: { menu.panel }, setFade: { menu.fade.duration = $0 },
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
        return Popup(name: "combo", panel: { combo.panel }, setFade: { combo.fade.duration = $0 },
                     open: { _ = combo.field.onMoveDown?() }, close: { _ = combo.field.onEscape?() },
                     snapOpen: { combo.previewOpen = true }, picks: { picks })
    }

    private func tooltip() -> Popup {
        let tip = ThemedTooltip(anchor: anchor(), text: "Add item", palette: theme())
        return Popup(name: "tooltip", panel: { tip.panel }, setFade: { tip.fade.duration = $0 },
                     open: { tip.show() }, close: { tip.hide() },
                     snapOpen: { tip.previewVisible = true }, picks: { 0 })
    }

    private func spin(_ seconds: TimeInterval) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }

    /// Run the main loop until `condition` holds; false when `limit` seconds pass first.
    private func reaches(within limit: TimeInterval = 5, _ condition: () -> Bool) -> Bool {
        let end = Date().addingTimeInterval(limit)
        while !condition() {
            guard Date() < end else { return false }
            spin(0.005)
        }
        return true
    }

    private func isHalfway(_ popup: Popup) -> Bool {
        guard let panel = popup.panel(), panel.isVisible else { return false }
        return panel.alphaValue > 0.05 && panel.alphaValue < 0.95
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

    func testAPopupFadesInAndOut() {
        for popup in [menu(), combo(), tooltip()] {
            popup.setFade(1)
            popup.open()
            XCTAssertTrue(reaches { isHalfway(popup) }, "\(popup.name) fades in")
            XCTAssertTrue(reaches { isShown(popup) }, "\(popup.name) ends opaque")
            popup.close()
            XCTAssertTrue(reaches { isHalfway(popup) }, "\(popup.name) fades out")
            XCTAssertTrue(reaches { popup.panel()?.isVisible == false }, "\(popup.name) leaves the screen")
        }
    }

    func testAPopupOpenedAgainWhileItFadesStays() {
        for popup in [menu(), combo(), tooltip()] {
            popup.setFade(0.2)
            popup.open()
            XCTAssertTrue(reaches { isShown(popup) }, popup.name)
            popup.close()
            spin(0.05)
            popup.open()
            spin(0.6)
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
            popup.close()
            spin(0.05)
            popup.snapOpen()
            spin(0.6)
            XCTAssertTrue(isShown(popup), popup.name)
        }
    }

    func testAPopupThatFadesOutTakesNoClick() throws {
        for popup in [menu(), combo()] {
            popup.setFade(1)
            popup.snapOpen()
            spin(0.2)                                   // the rows report where they are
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
