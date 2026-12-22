import XCTest
import AppKit
import SwiftUI
import Palette
import PaletteKit
@testable import MarkdownKitUI

/// The floor-3 text view itself, hosted the way an app hosts it: inside a SwiftUI
/// view tree, in a window that no menu serves.
@MainActor
final class SelectableTextTests: XCTestCase {

    private let palette = resolve(.terminal)

    // MARK: - Decorations stay inside the view

    /// AppKit draws the pill, the code block, the quote bar and the table rules past the
    /// glyphs they decorate, and the text view clips what falls outside its bounds.
    func testDecorationsAreNotClippedAtTheSides() throws {
        for source in ["`pill` first", "```\ncode\n```", "> quote",
                       "| A | B |\n|---|---|\n| 1 | 2 |"] {
            let textView = try host(MarkdownView(palette: palette, source: source)).textView
            let ink = try backgroundInk(of: textView, margin: 20)
            XCTAssertGreaterThanOrEqual(ink.lowerBound, 0, "left edge cut in \(source.debugDescription)")
            XCTAssertLessThanOrEqual(ink.upperBound, textView.bounds.width,
                                     "right edge cut in \(source.debugDescription)")
        }
    }

    // MARK: - Helpers

    private func host<V: View>(_ view: V) throws -> (window: NSWindow, textView: NSTextView) {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 320, height: 240),
                              styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        let hosting = NSHostingView(rootView: view)
        window.contentView = hosting
        hosting.layoutSubtreeIfNeeded()
        return (window, try XCTUnwrap(allTextViews(in: hosting).first))
    }

    private func allTextViews(in view: NSView) -> [NSTextView] {
        if let textView = view as? SelectableTextView { return [textView] }
        return view.subviews.flatMap { allTextViews(in: $0) }
    }

    /// The horizontal extent, in the text view's own coordinates, of everything the
    /// layout manager draws behind the glyphs, drawn on a canvas wider than the view so
    /// that nothing is clipped.
    private func backgroundInk(of textView: NSTextView, margin: Int) throws -> ClosedRange<CGFloat> {
        let layoutManager = try XCTUnwrap(textView.layoutManager)
        let width = Int(textView.bounds.width) + 2 * margin
        let height = Int(textView.bounds.height)
        let rep = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0))
        let context = try XCTUnwrap(NSGraphicsContext(bitmapImageRep: rep))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context.cgContext, flipped: true)
        let glyphs = NSRange(location: 0, length: layoutManager.numberOfGlyphs)
        layoutManager.drawBackground(forGlyphRange: glyphs, at: NSPoint(x: margin, y: 0))
        NSGraphicsContext.restoreGraphicsState()

        let columns = (0..<width).filter { x in
            (0..<height).contains { y in (rep.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0 }
        }
        let first = try XCTUnwrap(columns.first, "nothing was drawn behind the text")
        let last = try XCTUnwrap(columns.last)
        return CGFloat(first - margin)...CGFloat(last + 1 - margin)
    }
}
