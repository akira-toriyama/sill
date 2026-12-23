import XCTest
import AppKit
import Palette
import PaletteKit
@testable import MarkdownKitUI

/// What the layout manager paints behind the glyphs: the pills, the boxes and their rules.
/// The attributed string alone does not show it, because AppKit decides the rectangles and
/// `InlineCodePillLayoutManager` changes some of them.
@MainActor
final class MarkdownDrawingTests: XCTestCase {

    // MARK: - Widths

    func testTableRulesAreAsWideAsAppKitLaysThemOut() throws {
        let table = "| A | B |\n|---|---|\n| 1 | 2 |"
        var inner = style()
        inner.tableOuterBorder = .clear
        XCTAssertEqual(try Drawing(table, inner).widths(at: "1"), [1, 1, 1])
        var outer = style()
        outer.border = .clear
        XCTAssertEqual(try Drawing(table, outer).widths(at: "1"), [2, 2])
    }

    func testTheBlockquoteBarIs4ptWide() throws {
        XCTAssertEqual(try Drawing("> quote", style()).widths(at: "quote"), [4])
    }

    func testOnlyInlineCodeReachesPastItsCharacters() throws {
        let drawing = try Drawing("run `code` now", style())
        let code = drawing.textRect(of: "code")
        let pill = try XCTUnwrap(drawing.runs(at: "code").first)
        XCTAssertEqual(pill.lowerBound, code.minX - 3, accuracy: 0.5)
        XCTAssertEqual(pill.upperBound, code.maxX + 3, accuracy: 0.5)
    }

    /// The frame of a table has the color of the pill, and here it goes around a cell that
    /// starts with inline code.
    func testAPillInATableLeavesTheRulesAlone() throws {
        var outer = style()
        outer.border = .clear
        let drawing = try Drawing("| A | B |\n|---|---|\n| `1` | 2 |", outer)
        let widths = drawing.widths(at: "1")
        XCTAssertEqual(widths.count, 3)
        XCTAssertEqual(widths.first, 2)
        XCTAssertEqual(widths[1], drawing.textRect(of: "1").width + 6, accuracy: 0.5, "the pill")
        XCTAssertEqual(widths.last, 2)
    }

    func testASelectionInInlineCodeIsNotDrawnAsAPill() throws {
        let drawing = try Drawing("run `code` now", style())
        let rect = NSRect(x: 40, y: 0, width: 20, height: 16)
        let selection = NSRange(location: 5, length: 2)
        let ink = try drawing.ink { layoutManager in
            withUnsafePointer(to: rect) {
                layoutManager.fillBackgroundRectArray($0, count: 1, forCharacterRange: selection,
                                                      color: .selectedTextBackgroundColor)
            }
        }
        XCTAssertEqual(ink.runs(atY: 0.25), [40...60], "the corners are square")
    }

    // MARK: - The thematic break

    func testAThematicBreakIsOneRuleAcrossTheText() throws {
        for width: CGFloat in [200, 380, 900] {
            let page = try Drawing("before\n\n---\n\nafter", style(), width: width).page()
            let rules = page.runs(atX: width / 2)
            XCTAssertEqual(rules.map { $0.upperBound - $0.lowerBound }, [1], "\(width)pt wide")
            XCTAssertEqual(page.runs(atY: try XCTUnwrap(rules.first).lowerBound), [5...width - 5])
        }
    }

    func testAThematicBreakStaysInsideTheQuoteOrListAroundIt() throws {
        let markdown = MarkdownStyle.default
        let quote = try Drawing("> a\n>\n> ---\n>\n> b", style()).page()
        let inQuote = try XCTUnwrap(quote.runs(atX: 160).first)
        XCTAssertEqual(quote.runs(atY: inQuote.lowerBound),
                       [5...9, 5 + markdown.blockquoteIndent ... 311], "the bar, then the rule")

        let last = try Drawing("> a\n>\n> ---", style()).page()
        XCTAssertGreaterThan(try XCTUnwrap(last.bottom(atX: 7)),
                             try XCTUnwrap(last.bottom(atX: 160)), "the bar reaches past the rule")

        for source in ["- a\n\n  ---\n\n  b", "- ***\n- b"] {
            let list = try Drawing(source, style()).page()
            let inList = try XCTUnwrap(list.runs(atX: 160).first)
            XCTAssertEqual(list.runs(atY: inList.lowerBound), [5 + markdown.listIndent ... 315],
                           source.debugDescription)
        }
    }

    /// The rule runs through the middle of a line of text that is not there, 8pt from its
    /// neighbours. The space before it goes when nothing is above it.
    func testAThematicBreakTakesTheHeightOfALineOfText() throws {
        let between = try Drawing("before\n\n---\n\nafter", style())
        XCTAssertEqual(between.textRect(of: "before").maxY, 20)
        XCTAssertEqual(try between.page().runs(atX: 160), [35...36])
        XCTAssertEqual(between.textRect(of: "after").minY, 55)

        let first = try Drawing("---\n\nafter", style())
        XCTAssertEqual(try first.page().runs(atX: 160), [7...8])
        XCTAssertEqual(first.textRect(of: "after").minY, 27)
    }

    // MARK: - Boxes in boxes

    func testABlockquoteKeepsTheBoxesInsideIt() throws {
        let quote = try Drawing("> outer\n>\n> > inner\n>\n> after", style())
        XCTAssertEqual(quote.widths(at: "outer"), [4])
        XCTAssertEqual(quote.widths(at: "inner"), [4, 4])
        XCTAssertEqual(quote.widths(at: "after"), [4])

        let code = try Drawing("> outer\n>\n> ```\n> code\n> ```\n>\n> after", style())
        XCTAssertEqual(code.widths(at: "outer"), [4])
        XCTAssertEqual(code.widths(at: "code"), [4, 290])
        XCTAssertEqual(code.widths(at: "after"), [4])

        var plainRules = style()
        plainRules.border = .clear
        let table = try Drawing("> outer\n>\n> | A | B |\n> |--:|---|\n> | 1 | 2 |", plainRules)
        XCTAssertEqual(table.widths(at: "1"), [4, 2, 2])
        XCTAssertEqual(table.textRect(of: "1").midY, table.textRect(of: "2").midY, "one row")
        XCTAssertEqual(table.textRect(of: "1").maxX, table.textRect(of: "A").maxX, accuracy: 0.5,
                       "the column keeps its alignment")
    }

    func testBoxesInAQuoteThreeDeep() throws {
        let drawing = try Drawing("> 1\n> > 2\n> > > 3\n> > >\n> > > ```\n> > > code\n> > > ```", style())
        XCTAssertEqual(drawing.widths(at: "3"), [4, 4, 4])
        XCTAssertEqual(drawing.widths(at: "code"), [4, 4, 4, 250])
    }

    func testTheBarReachesPastABoxAtTheEndOfTheQuote() throws {
        for source in ["> outer\n>\n> ```\n> last\n> ```", "> > last", "> - ```\n>   last\n>   ```",
                       "> | A |\n> |---|\n> | last |"] {
            let drawing = try Drawing(source, style())
            let runs = drawing.runs(at: "last")
            let bar = try XCTUnwrap(drawing.bottom(ofRun: try XCTUnwrap(runs.first)))
            let box = try XCTUnwrap(drawing.bottom(ofRun: try XCTUnwrap(runs.last)))
            XCTAssertGreaterThan(bar, box, source.debugDescription)
            XCTAssertLessThan(bar - box, 6, "an empty line under the box in \(source.debugDescription)")
        }
    }

    // MARK: - A box right after a list marker

    func testABoxRightAfterAMarkerIsDrawn() throws {
        let step = MarkdownStyle.default.listIndent
        let code = try Drawing("- ```\n  code\n  ```\n- next", style())
        XCTAssertEqual(code.runs(at: "code"), [5.5 + step ... 315.5])
        XCTAssertEqual(code.runs(at: "•"), [], "the marker is above the box")

        let quote = try Drawing("1. > quote\n2. next", style())
        XCTAssertEqual(quote.runs(at: "quote"), [5 + step ... 9 + step])

        var plainRules = style()
        plainRules.border = .clear
        let table = try Drawing("- | A | B |\n  |---|---|\n  | 1 | 2 |", plainRules)
        XCTAssertEqual(table.textRect(of: "A").midY, table.textRect(of: "B").midY, "one row")
        XCTAssertEqual(table.widths(at: "1"), [2, 2])

        let twoMarkers = try Drawing("- - ```\n    code\n    ```", style())
        XCTAssertEqual(twoMarkers.runs(at: "code"), [5.5 + step * 2 ... 315.5])
    }

    // MARK: - The indents of MarkdownStyle

    func testCodeBlockIndentIsTheDistanceFromTheBoxToTheCode() throws {
        let long = String(repeating: "x", count: 200)
        for indent in [MarkdownStyle.default.codeBlockIndent, 0, 30] {
            let drawing = try Drawing("```\n\(long)\n```", style(MarkdownStyle(codeBlockIndent: indent)))
            let box = try XCTUnwrap(drawing.runs(at: long).first)
            let code = drawing.textRect(of: long)
            XCTAssertEqual(box, 5.5...315.5, "the box does not move")
            XCTAssertEqual(code.minX, box.lowerBound + indent, accuracy: 0.01)
            XCTAssertLessThanOrEqual(code.maxX, box.upperBound - indent)
        }
    }

    func testBlockquoteIndentIsTheDistanceFromTheBarToTheText() throws {
        for indent in [MarkdownStyle.default.blockquoteIndent, 4, 40] {
            let drawing = try Drawing("> quote", style(MarkdownStyle(blockquoteIndent: indent)))
            XCTAssertEqual(drawing.runs(at: "quote"), [5...9], "the bar does not move")
            XCTAssertEqual(drawing.textRect(of: "quote").minX, 5 + indent, accuracy: 0.01)
        }
    }

    // MARK: - Helpers

    private func style(_ markdown: MarkdownStyle = .default) -> MarkdownRenderer.Style {
        MarkdownRenderer.Style(palette: resolve(.terminal), markdown: markdown)
    }
}

/// A rendered document in the text stack of `MarkdownTextView`, 320pt wide unless the test
/// says otherwise, and what its layout manager paints behind the glyphs.
@MainActor
private struct Drawing {
    private let storage: NSTextStorage
    private let layoutManager = InlineCodePillLayoutManager()
    private let container: NSTextContainer
    private var background: Ink!

    init(_ source: String, _ style: MarkdownRenderer.Style, width: CGFloat = 320) throws {
        container = NSTextContainer(size: NSSize(width: width, height: 10_000))
        storage = NSTextStorage(attributedString:
            MarkdownRenderer(style: style, highlighter: nil).render(source))
        storage.addLayoutManager(layoutManager)
        layoutManager.addTextContainer(container)
        layoutManager.ensureLayout(for: container)
        background = try ink { layoutManager in
            layoutManager.drawBackground(
                forGlyphRange: NSRange(location: 0, length: layoutManager.numberOfGlyphs), at: .zero)
        }
    }

    func textRect(of text: String) -> NSRect {
        let characters = (storage.string as NSString).range(of: text)
        precondition(characters.location != NSNotFound, "no \(text) in \(storage.string.debugDescription)")
        let glyphs = layoutManager.glyphRange(forCharacterRange: characters, actualCharacterRange: nil)
        return layoutManager.boundingRect(forGlyphRange: glyphs, in: container)
    }

    /// The painted stretches of the horizontal line through the middle of `text`'s first line.
    func runs(at text: String) -> [ClosedRange<CGFloat>] { background.runs(atY: lineY(of: text)) }

    func widths(at text: String) -> [CGFloat] { runs(at: text).map { $0.upperBound - $0.lowerBound } }

    /// Where the paint that `run` starts with ends, going down.
    func bottom(ofRun run: ClosedRange<CGFloat>) -> CGFloat? { background.bottom(atX: run.lowerBound + 0.5) }

    private func lineY(of text: String) -> CGFloat {
        let character = (storage.string as NSString).range(of: text).location
        precondition(character != NSNotFound, "no \(text) in \(storage.string.debugDescription)")
        let glyph = layoutManager.glyphIndexForCharacter(at: character)
        return layoutManager.lineFragmentUsedRect(forGlyphAt: glyph, effectiveRange: nil).midY
    }

    /// Everything on the page: the background and the glyphs.
    func page() throws -> Ink {
        try ink { layoutManager in
            let glyphs = NSRange(location: 0, length: layoutManager.numberOfGlyphs)
            layoutManager.drawBackground(forGlyphRange: glyphs, at: .zero)
            layoutManager.drawGlyphs(forGlyphRange: glyphs, at: .zero)
        }
    }

    func ink(_ draw: (NSLayoutManager) -> Void) throws -> Ink {
        let height = ceil(layoutManager.usedRect(for: container).maxY) + 20
        let rep = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(container.size.width) * 2, pixelsHigh: Int(height) * 2, bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0))
        let context = try XCTUnwrap(NSGraphicsContext(bitmapImageRep: rep)).cgContext
        context.translateBy(x: 0, y: height * 2)
        context.scaleBy(x: 2, y: -2)
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
        draw(layoutManager)
        return Ink(rep: rep)
    }

    /// A bitmap of two pixels to the point, so an edge on a half point is a whole pixel.
    struct Ink {
        let rep: NSBitmapImageRep

        func runs(atY y: CGFloat) -> [ClosedRange<CGFloat>] {
            var out: [ClosedRange<CGFloat>] = []
            var start: Int?
            for x in 0...rep.pixelsWide {
                let painted = x < rep.pixelsWide && isPainted(x, Int(y * 2))
                if painted, start == nil { start = x }
                if !painted, let first = start {
                    out.append(CGFloat(first) / 2 ... CGFloat(x) / 2)
                    start = nil
                }
            }
            return out
        }

        /// The painted stretches of the vertical line at `x`, from the top down.
        func runs(atX x: CGFloat) -> [ClosedRange<CGFloat>] {
            var out: [ClosedRange<CGFloat>] = []
            var start: Int?
            for y in 0...rep.pixelsHigh {
                let painted = y < rep.pixelsHigh && isPainted(Int(x * 2), y)
                if painted, start == nil { start = y }
                if !painted, let first = start {
                    out.append(CGFloat(first) / 2 ... CGFloat(y) / 2)
                    start = nil
                }
            }
            return out
        }

        func bottom(atX x: CGFloat) -> CGFloat? {
            (0..<rep.pixelsHigh).last { isPainted(Int(x * 2), $0) }.map { CGFloat($0 + 1) / 2 }
        }

        private func isPainted(_ x: Int, _ y: Int) -> Bool {
            (rep.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.02
        }
    }
}
