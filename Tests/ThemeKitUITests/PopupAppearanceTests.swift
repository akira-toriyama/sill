// ThemeKitUI / popup light and dark tests — the surface and the edge of the menu, its
// submenu and the combo dropdown, which a CALayer holds as fixed values. So these read
// the layer of the real panels while the app's appearance changes under them.

import XCTest
import AppKit
import TestSupport
import PaletteKit
@testable import ThemeKitUI

@MainActor
final class PopupAppearanceTests: XCTestCase {

    private var hostWindows: [NSWindow] = []
    private var savedAppearance: NSAppearance?

    override func setUp() async throws { savedAppearance = NSApplication.shared.appearance }

    override func tearDown() async throws {
        NSApplication.shared.appearance = savedAppearance
        hostWindows = []
    }

    private func anchor() -> NSView {
        let frame = NSRect(x: 300, y: 400, width: 200, height: 46)
        let win = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: true)
        let host = NSView(frame: NSRect(origin: .zero, size: frame.size))
        win.contentView = host
        hostWindows.append(win)
        return host
    }

    /// Open a popup in light and in dark, switch, and switch back: each time its surface
    /// and edge are what the `system` theme gives in the appearance of that moment.
    private func assertFollowsTheAppearance(_ name: String, _ panel: () -> PopupPanel?,
                                            open: () -> Void, close: () -> Void,
                                            line: UInt = #line) throws {
        for (from, to) in [(NSAppearance.Name.aqua, NSAppearance.Name.darkAqua), (.darkAqua, .aqua)] {
            NSApplication.shared.appearance = NSAppearance(named: from)
            open()
            for now in [from, to, from] {
                NSApplication.shared.appearance = NSAppearance(named: now)
                let layer = try XCTUnwrap(panel()?.contentView?.layer, line: line)
                NSAppearance(named: now)!.performAsCurrentDrawingAppearance {
                    let msg = "\(name) opened in \(from.rawValue), now \(now.rawValue)"
                    sameColor(layer.backgroundColor, .textBackgroundColor, accuracy: 0.002,
                              "\(msg): surface", line: line)
                    sameColor(layer.borderColor, resolve(.system).border, accuracy: 0.002,
                              "\(msg): edge", line: line)
                }
            }
            close()
        }
    }

    func testOpenMenuFollowsAnAppearanceSwitch() throws {
        let menu = ThemedMenu(palette: resolve(.system)), anchor = anchor()
        menu.items = [.init("Alpha"), .init("Beta")]
        try assertFollowsTheAppearance("menu", { menu.panel },
                                       open: { menu.present(from: anchor) },
                                       close: { menu.dismiss(animated: false) })
    }

    func testOpenSubmenuFollowsAnAppearanceSwitch() throws {
        let menu = ThemedMenu(palette: resolve(.system)), anchor = anchor()
        menu.items = [.init(id: "more", title: "More", submenu: [.init("Alpha")])]
        try assertFollowsTheAppearance("submenu", { menu._child?.panel },
                                       open: { menu.present(from: anchor); menu._openSubmenu("more") },
                                       close: { menu.dismiss(animated: false) })
    }

    func testOpenComboFollowsAnAppearanceSwitch() throws {
        let combo = ThemedComboBox(palette: resolve(.system)), host = anchor()
        combo.options = ["one", "two"].map { ThemedComboBox.Item($0) }
        host.addSubview(combo.field)
        combo.field.frame = host.bounds
        try assertFollowsTheAppearance("combo", { combo.panel },
                                       open: { combo.previewOpen = true },
                                       close: { combo.previewOpen = false })
    }
}
