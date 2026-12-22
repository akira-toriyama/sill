// ThemeKitUI / ThemedBackdropView's blur (t-b0qv). Pins what decides the blur and
// what the shell is given: the palette's `vibrancyMaterial`, behind the window,
// always active, cut to the caller's shape at its current size. That the window
// server then blurs what is behind is checked live in prism (Backdrop and
// WindowShell benches); no offscreen render draws a behind-window material.

import XCTest
import AppKit
import SwiftUI
@testable import Palette
@testable import PaletteKit
@testable import ThemeKitUI

@MainActor
final class ThemedBackdropMaterialTests: XCTestCase {

    private let system = resolve(Theme.system.spec)
    private let dracula = resolve(Theme.dracula.spec)
    private let size = CGSize(width: 80, height: 40)

    // MARK: - The plan

    private typealias Backdrop = ThemedBackdropView<Rectangle>

    private func plan(_ fill: BackdropFill = .auto, background: Bool,
                      alpha: CGFloat? = nil, material: Bool) -> Backdrop.FillPlan {
        Backdrop.plan(fill: fill, hasBackground: background,
                      backgroundAlpha: alpha, hasMaterial: material)
    }

    func testMaterialShowsBareWithoutABackground() {
        XCTAssertEqual(plan(background: false, material: true),
                       .init(draws: false, opacity: 0, blurs: true))
    }

    func testBackgroundAlphaTintsTheMaterial() {
        XCTAssertEqual(plan(background: false, alpha: 0.4, material: true),
                       .init(draws: true, opacity: 0.4, blurs: true))
        XCTAssertEqual(plan(background: true, alpha: 0.4, material: true),
                       .init(draws: true, opacity: 0.4, blurs: true))
    }

    func testAnOpaqueFillSkipsTheMaterialItWouldHide() {
        XCTAssertEqual(plan(background: true, material: true),
                       .init(draws: true, opacity: 1, blurs: false))
    }

    func testWithoutAMaterialTheFillIsUnchanged() {
        XCTAssertEqual(plan(background: true, material: false), .init(draws: true, opacity: 1))
        XCTAssertEqual(plan(background: true, alpha: 0.6, material: false),
                       .init(draws: true, opacity: 0.6))
        XCTAssertEqual(plan(background: false, material: false), .init(draws: true, opacity: 0.85))
    }

    func testExplicitFillsNeverBlur() {
        for fill in [BackdropFill.solid, .scrim(opacity: 0.5), .clear] {
            XCTAssertFalse(plan(fill, background: false, material: true).blurs, "\(fill)")
        }
    }

    // MARK: - The view the shell is given

    func testSystemThemeBlursBehindTheWindowAndStaysActive() throws {
        let effect = try XCTUnwrap(effect(in: host(ThemedBackdropView(palette: system))))
        XCTAssertEqual(effect.material, system.vibrancyMaterial)
        XCTAssertEqual(effect.blendingMode, .behindWindow)
        XCTAssertEqual(effect.state, .active, "an .accessory app is never active")
        XCTAssertEqual(effect.frame.size, size)
    }

    func testAThemeWithoutAMaterialHasNoEffectView() {
        XCTAssertNil(effect(in: host(ThemedBackdropView(palette: dracula))))
    }

    /// An app's own material reaches the shell through the palette alone.
    func testAMaterialAddedToThePaletteIsUsed() throws {
        let p = dracula.with(background: .some(nil), vibrancyMaterial: .some(.hudWindow))
        let effect = try XCTUnwrap(effect(in: host(ThemedBackdropView(palette: p))))
        XCTAssertEqual(effect.material, .hudWindow)
    }

    func testRethemingAddsAndRemovesTheBlur() {
        let h = host(ThemedBackdropView(palette: dracula))
        h.rootView = ThemedBackdropView(palette: system)
        settle(h)
        XCTAssertNotNil(effect(in: h))
        h.rootView = ThemedBackdropView(palette: dracula)
        settle(h)
        XCTAssertNil(effect(in: h))
    }

    // MARK: - The cut

    /// The mask is the shape itself, upright: this one rounds its top-left corner
    /// only, so a flipped or mirrored mask clears a different corner.
    func testTheMaskIsTheShapeUpright() throws {
        let shape = UnevenRoundedRectangle(topLeadingRadius: 20)
        let effect = try XCTUnwrap(effect(in: host(ThemedBackdropView(palette: system, in: shape))))
        let mask = try XCTUnwrap(effect.maskImage)
        XCTAssertEqual(mask.size, size)
        XCTAssertEqual(try alpha(mask, x: 1, y: 1), 0, "top-left is cut")
        XCTAssertEqual(try alpha(mask, x: 78, y: 1), 255, "top-right stays")
        XCTAssertEqual(try alpha(mask, x: 1, y: 38), 255, "bottom-left stays")
        XCTAssertEqual(try alpha(mask, x: 40, y: 20), 255, "the middle stays")
    }

    func testTheMaskFollowsAResize() throws {
        let h = host(ThemedBackdropView(palette: system, in: Capsule()))
        h.frame.size = CGSize(width: 160, height: 60)
        settle(h)
        let effect = try XCTUnwrap(effect(in: h))
        let mask = try XCTUnwrap(effect.maskImage)
        XCTAssertEqual(mask.size, CGSize(width: 160, height: 60))
        XCTAssertEqual(try alpha(mask, x: 2, y: 2), 0)
        XCTAssertEqual(try alpha(mask, x: 80, y: 2), 255)
    }

    /// An animated theme re-renders at up to 30 Hz with the shape unchanged.
    func testAThemeFrameKeepsTheMask() throws {
        let h = host(ThemedBackdropView(palette: system))
        let before = try XCTUnwrap(effect(in: h)?.maskImage)
        h.rootView = ThemedBackdropView(palette: system.with(primary: .red))
        settle(h)
        XCTAssertTrue(effect(in: h)?.maskImage === before)
    }

    // MARK: - Clicks

    /// The bare material takes a click as a filled surface does: inside the shape
    /// the click reaches the SwiftUI gesture, not the effect view.
    func testABareMaterialTakesClicksLikeAFilledSurface() {
        for p in [system, dracula] {
            var taps = 0
            let h = host(ThemedBackdropView(palette: p, in: Capsule()).onTapGesture { taps += 1 })
            let window = NSWindow(contentRect: h.frame, styleMask: .borderless,
                                  backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = h
            window.orderFrontRegardless()
            defer { window.close() }
            settle(h)
            click(window, at: CGPoint(x: 40, y: 20))
            XCTAssertEqual(taps, 1, "inside the capsule")
            click(window, at: CGPoint(x: 1, y: 1))
            XCTAssertEqual(taps, 1, "outside the capsule")
        }
    }

    // MARK: - helpers

    private func host<V: View>(_ view: V) -> NSHostingView<V> {
        let h = NSHostingView(rootView: view)
        h.sizingOptions = []
        h.frame = CGRect(origin: .zero, size: size)
        settle(h)
        return h
    }

    private func settle(_ h: NSView) {
        h.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        h.layoutSubtreeIfNeeded()
    }

    private func click(_ window: NSWindow, at point: CGPoint) {
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            guard let event = NSEvent.mouseEvent(
                with: type, location: point, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil,
                eventNumber: 0, clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0)
            else { return XCTFail("no \(type) event") }
            window.sendEvent(event)
        }
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
    }

    private func effect(in view: NSView) -> NSVisualEffectView? {
        if let v = view as? NSVisualEffectView { return v }
        for sub in view.subviews {
            if let hit = effect(in: sub) { return hit }
        }
        return nil
    }

    /// The mask's alpha at a point, top-left origin.
    private func alpha(_ image: NSImage, x: Int, y: Int) throws -> Int {
        let w = Int(image.size.width), h = Int(image.size.height)
        let rep = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        image.draw(in: CGRect(x: 0, y: 0, width: w, height: h))
        let color = try XCTUnwrap(rep.colorAt(x: x, y: y))
        return Int((color.alphaComponent * 255).rounded())
    }
}
