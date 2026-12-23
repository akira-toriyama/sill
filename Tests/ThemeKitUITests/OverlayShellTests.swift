// ThemeKitUI / OverlayShell (t-srfy) — a click-through overlay window with SwiftUI
// content. Pins what the class adds on top of ThemeKit's overlay spec:
//   * its window IS the overlay shape (never key, click-through, not hidden while
//     the app is inactive) at the caller's level / Spaces / shadow;
//   * the hosted view takes its size FROM the window and has no safe-area inset,
//     so content drawn at `overlayLocalRect` lands where the screen rect is —
//     proved end to end by reading the window's own pixels;
//   * show / hide order it in and out without it ever becoming key.
// Clicks falling through and the shadow's silhouette are checked live in prism's
// WindowShell bench.

import XCTest
import AppKit
import SwiftUI
import ThemeKit
@testable import ThemeKitUI

@MainActor
final class OverlayShellTests: XCTestCase {

    // MARK: - The window

    func testWindowIsTheOverlayShape() {
        let shell = OverlayShell(level: .floating, hasShadow: true, rootView: Color.red)
        let p = shell.panel
        XCTAssertTrue(p.ignoresMouseEvents)
        XCTAssertFalse(p.canBecomeKey)
        XCTAssertFalse(p.canBecomeMain)
        XCTAssertFalse(p.hidesOnDeactivate)
        XCTAssertFalse(p.isOpaque)
        XCTAssertTrue(p.styleMask.contains(.nonactivatingPanel))
        XCTAssertEqual(p.level, .floating)
        XCTAssertTrue(p.hasShadow)
        XCTAssertEqual(p.collectionBehavior, WindowShellSpec.overlayCollectionBehavior)
    }

    func testDefaultsMatchTheSpec() {
        let p = OverlayShell(rootView: Color.red).panel
        let spec = WindowShellSpec.overlay()
        XCTAssertEqual(p.level, spec.level)
        XCTAssertEqual(p.hasShadow, spec.hasShadow)
        XCTAssertEqual(p.collectionBehavior, spec.collectionBehavior)
    }

    // MARK: - The hosted view

    func testHostedViewTakesNoSizeOrSafeAreaOfItsOwn() throws {
        let shell = OverlayShell(rootView: Color.red)
        let host = try XCTUnwrap(shell.panel.contentView as? NSHostingView<OverlayContent<Color>>)
        XCTAssertEqual(host.sizingOptions, [])
        XCTAssertEqual(host.safeAreaRegions, [])
    }

    /// Content with a fixed ideal size must not pull the window to it: the frame
    /// the caller asked for is the frame the overlay keeps.
    func testFrameIsTheCallersEvenForAFixedSizeContent() {
        let shell = OverlayShell(rootView: Color.red.frame(width: 40, height: 30))
        let frame = CGRect(x: 300, y: 300, width: 120, height: 80)
        shell.show(at: frame)
        defer { shell.hide() }
        shell.panel.layoutIfNeeded()
        pump()
        XCTAssertEqual(shell.panel.frame, frame)
        XCTAssertEqual(shell.panel.contentView?.frame.size, frame.size)
    }

    // MARK: - Show / hide

    func testShowOrdersInWithoutKeyAndHideOrdersOut() {
        let shell = OverlayShell(rootView: Color.red)
        XCTAssertFalse(shell.isVisible)
        shell.show(at: CGRect(x: 200, y: 200, width: 60, height: 40))
        XCTAssertTrue(shell.isVisible)
        XCTAssertFalse(shell.panel.isKeyWindow)
        shell.show(at: CGRect(x: 260, y: 220, width: 80, height: 50))     // move in place
        XCTAssertTrue(shell.isVisible)
        XCTAssertEqual(shell.panel.frame, CGRect(x: 260, y: 220, width: 80, height: 50))
        shell.hide()
        XCTAssertFalse(shell.isVisible)
        shell.hide()                                                       // no-op
        XCTAssertFalse(shell.isVisible)
    }

    // MARK: - Content lands at the screen rect (end to end)

    /// A red square placed with `overlayLocalRect` is drawn where its SCREEN rect
    /// falls inside the overlay — near the overlay's top-left — and nowhere else.
    /// A safe-area inset or a hosting view sized to its content would shift it.
    func testContentDrawnAtLocalRectLandsAtTheScreenRect() throws {
        let overlay = CGRect(x: 100, y: 100, width: 200, height: 100)
        let target = CGRect(x: 120, y: 160, width: 20, height: 20)          // local (20, 20)
        let local = overlayLocalRect(target, in: overlay)
        let shell = OverlayShell(rootView: Marker(at: local))
        shell.show(at: overlay)
        defer { shell.hide() }
        pump()

        let host = try XCTUnwrap(shell.panel.contentView)
        XCTAssertEqual(host.bounds.size, overlay.size)
        XCTAssertTrue(isRed(try pixel(host, at: CGPoint(x: 30, y: 30))), "inside the square")
        XCTAssertFalse(isRed(try pixel(host, at: CGPoint(x: 30, y: 70))),
                       "the square must not land in the overlay's bottom half (an unflipped y)")
        XCTAssertFalse(isRed(try pixel(host, at: CGPoint(x: 150, y: 50))), "the rest stays empty")
    }

    /// Updating `rootView` re-renders in place.
    func testRootViewUpdateRedraws() throws {
        let overlay = CGRect(x: 100, y: 100, width: 200, height: 100)
        let shell = OverlayShell(rootView: Marker(at: CGRect(x: 0, y: 0, width: 20, height: 20)))
        shell.show(at: overlay)
        defer { shell.hide() }
        shell.rootView = Marker(at: CGRect(x: 150, y: 60, width: 20, height: 20))
        pump()
        let host = try XCTUnwrap(shell.panel.contentView)
        XCTAssertFalse(isRed(try pixel(host, at: CGPoint(x: 10, y: 10))), "old position cleared")
        XCTAssertTrue(isRed(try pixel(host, at: CGPoint(x: 160, y: 70))), "new position drawn")
    }

    // MARK: - helpers

    /// A red square at `rect` in the overlay's content space, transparent elsewhere.
    private struct Marker: View {
        let at: CGRect
        init(at: CGRect) { self.at = at }
        var body: some View {
            ZStack(alignment: .topLeading) {
                Color.clear
                Color(red: 1, green: 0, blue: 0)
                    .frame(width: at.width, height: at.height)
                    .offset(x: at.minX, y: at.minY)
            }
        }
    }

    private func pump() {
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
    }

    private func isRed(_ px: (r: UInt8, g: UInt8, b: UInt8, a: UInt8)) -> Bool {
        px.r > 200 && px.g < 60 && px.b < 60 && px.a > 200
    }

    /// The RGBA8 (sRGB, premultiplied) of `view` at point `p` — top-left origin,
    /// points — read from its own cached display.
    private func pixel(_ view: NSView, at p: CGPoint) throws -> (r: UInt8, g: UInt8, b: UInt8, a: UInt8) {
        view.layoutSubtreeIfNeeded()
        let rep = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: rep)
        let img = try XCTUnwrap(rep.cgImage)
        var buf = [UInt8](repeating: 0, count: img.width * img.height * 4)
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        buf.withUnsafeMutableBytes { raw in
            let ctx = CGContext(data: raw.baseAddress, width: img.width, height: img.height,
                                bitsPerComponent: 8, bytesPerRow: img.width * 4, space: cs,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            ctx.draw(img, in: CGRect(x: 0, y: 0, width: img.width, height: img.height))
        }
        let scale = CGFloat(img.width) / view.bounds.width
        let x = Int(p.x * scale), y = Int(p.y * scale)                     // row 0 = top
        let i = (y * img.width + x) * 4
        return (buf[i], buf[i + 1], buf[i + 2], buf[i + 3])
    }
}
