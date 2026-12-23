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

    // MARK: - Plain text

    func testPlainTextShowsMarkupAsItIsInTheBodyAttributes() throws {
        let source = "# not a heading\n- **not** bold, `not` code\n\n| a | b |\n"
        let textView = try host(PlainTextView(palette: palette, text: source,
                                              style: MarkdownStyle(baseFontSize: 16))).textView
        let storage = try XCTUnwrap(textView.textStorage)
        XCTAssertEqual(storage.string, source)

        var run = NSRange()
        let attributes = storage.attributes(at: 0, effectiveRange: &run)
        XCTAssertEqual(run, NSRange(location: 0, length: storage.length), "plain text is one run")
        XCTAssertEqual(attributes[.font] as? NSFont, .systemFont(ofSize: 16))
        XCTAssertEqual(attributes[.foregroundColor] as? NSColor, palette.foreground)
        XCTAssertEqual((attributes[.paragraphStyle] as? NSParagraphStyle)?.lineSpacing,
                       MarkdownStyle.default.bodyLineSpacing)
    }

    func testPlainTextIsSelectableButNotEditable() throws {
        let textView = try host(PlainTextView(palette: palette, text: "alpha")).textView
        XCTAssertTrue(textView.isSelectable)
        XCTAssertFalse(textView.isEditable)
    }

    // MARK: - ⌘F

    func testCommandFOpensTheFindBar() throws {
        for view in [AnyView(PlainTextView(palette: palette, text: "alpha beta")),
                     AnyView(MarkdownView(palette: palette, source: "alpha **beta**"))] {
            let hosted = try host(ScrollView { view })
            let scrollView = try XCTUnwrap(hosted.textView.enclosingScrollView)
            XCTAssertFalse(scrollView.isFindBarVisible)
            XCTAssertTrue(hosted.window.performKeyEquivalent(with: commandF()))
            XCTAssertTrue(scrollView.isFindBarVisible)
        }
    }

    func testCommandFInTheFindBarSelectsTheSearchText() throws {
        let hosted = try host(ScrollView { PlainTextView(palette: palette, text: "alpha") })
        XCTAssertTrue(hosted.window.performKeyEquivalent(with: commandF()))
        let searchField = try XCTUnwrap(hosted.window.firstResponder as? NSText)
        XCTAssertNotIdentical(searchField, hosted.textView)

        searchField.string = "alp"
        searchField.selectedRange = NSRange(location: 3, length: 0)
        XCTAssertTrue(hosted.window.performKeyEquivalent(with: commandF()))
        XCTAssertIdentical(hosted.window.firstResponder, searchField)
        XCTAssertEqual(searchField.selectedRange, NSRange(location: 0, length: 3))
    }

    func testTheTextThatOpenedTheFindBarHasTheFocusOnceItCloses() throws {
        let hosted = try host(ScrollView {
            VStack {
                PlainTextView(palette: palette, text: "first")
                PlainTextView(palette: palette, text: "second")
            }
        })
        let scrollView = try XCTUnwrap(hosted.textView.enclosingScrollView)
        for opener in allTextViews(in: try XCTUnwrap(hosted.window.contentView)) {
            for close in [pressDone, pressEscape] {
                XCTAssertTrue(hosted.window.makeFirstResponder(opener))
                XCTAssertTrue(hosted.window.performKeyEquivalent(with: commandF()))
                XCTAssertNotIdentical(hosted.window.firstResponder, opener)
                try close(scrollView)
                XCTAssertFalse(scrollView.isFindBarVisible)
                XCTAssertIdentical(hosted.window.firstResponder, opener)
            }
        }

        // Hidden by the host, which leaves the focus alone, unlike Done and Esc.
        XCTAssertTrue(hosted.window.performKeyEquivalent(with: commandF()))
        XCTAssertTrue(hosted.window.makeFirstResponder(hosted.textView))
        scrollView.isFindBarVisible = false
        XCTAssertIdentical(hosted.window.firstResponder, hosted.textView)
    }

    func testCommandFGoesToTheFocusedTextOfTwo() throws {
        let hosted = try host(HStack {
            ScrollView { PlainTextView(palette: palette, text: "first") }
            ScrollView { PlainTextView(palette: palette, text: "second") }
        })
        let textViews = allTextViews(in: try XCTUnwrap(hosted.window.contentView))
        XCTAssertEqual(textViews.count, 2)
        for focused in textViews {
            XCTAssertTrue(hosted.window.makeFirstResponder(focused))
            XCTAssertTrue(hosted.window.performKeyEquivalent(with: commandF()))
            XCTAssertEqual(textViews.map { $0.enclosingScrollView?.isFindBarVisible },
                           textViews.map { $0 === focused })
            focused.enclosingScrollView?.isFindBarVisible = false
        }
    }

    /// With nowhere to put the find bar, the key stays free for the host.
    func testCommandFIsLeftAloneOutsideAScrollView() throws {
        let hosted = try host(PlainTextView(palette: palette, text: "alpha"))
        XCTAssertNil(hosted.textView.enclosingScrollView)
        XCTAssertFalse(hosted.window.performKeyEquivalent(with: commandF()))
    }

    // MARK: - Links

    /// The view's `linkTextAttributes` win over the colors in the text.
    func testLinksAreDrawnInTheThemesPrimary() throws {
        let textView = try host(MarkdownView(palette: palette, source: "[a](https://example.com)")).textView
        let attributes = try XCTUnwrap(textView.linkTextAttributes)
        XCTAssertEqual(attributes[.foregroundColor] as? NSColor, palette.primary)
        XCTAssertNotNil(attributes[.underlineStyle])
        XCTAssertNotNil(attributes[.cursor])
    }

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

    private func commandF() -> NSEvent {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0,
                         windowNumber: 0, context: nil, characters: "f",
                         charactersIgnoringModifiers: "f", isARepeat: false, keyCode: 3)!
    }

    private func pressDone(in scrollView: NSScrollView) throws {
        func buttons(in view: NSView) -> [NSButton] {
            (view as? NSButton).map { [$0] } ?? view.subviews.flatMap(buttons)
        }
        // The title is in the language of the system.
        let done = buttons(in: try XCTUnwrap(scrollView.findBarView))
            .first { $0.action == Selector(("_doneButton:")) }
        try XCTUnwrap(done).performClick(nil)
    }

    private func pressEscape(in scrollView: NSScrollView) throws {
        try XCTUnwrap(scrollView.window?.firstResponder).doCommand(by: #selector(NSResponder.cancelOperation))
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
