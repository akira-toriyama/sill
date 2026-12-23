import AppKit
import SwiftUI       // Color → NSColor bridge for the injected highlighter
import Markdown
import PaletteKit

/// Renders a GFM document (swift-markdown AST) into one `NSAttributedString` for the
/// floor-3 `NSTextView` host. Ported from glance's `MarkdownRenderer`: the whole
/// document is flattened into a single attributed string (so the host's one
/// `NSTextView` gives continuous selection), with `NSTextTable` carrying real
/// table/code-block/blockquote rules and `.backgroundColor` marking inline code for
/// `InlineCodePillLayoutManager`.
///
/// Two glance couplings are swapped for sill seams: colors come from a `Style` built
/// off a `ResolvedPalette` (roles + `ink` tiers), and syntax highlighting goes
/// through sill's pluggable `MarkdownHighlighter` (no Highlightr dependency in sill).
struct MarkdownRenderer {

    struct Style {
        var baseFontSize: CGFloat
        var bodyLineSpacing: CGFloat
        var foreground: NSColor
        var tertiary: NSColor               // blockquote / raw HTML / lang label / hr
        var primary: NSColor                // link
        var border: NSColor                 // table inner hairline
        var inlineCodeBackground: NSColor   // the pill fill
        var codeBlockBackground: NSColor
        var tableHeaderBackground: NSColor
        var tableOuterBorder: NSColor
        var blockquoteBar: NSColor
        var headingUnderline: NSColor
        var codeBlockCornerRadius: CGFloat
        var codeBlockIndent: CGFloat
        var blockquoteIndent: CGFloat
        var listIndent: CGFloat
        var codeBlockParagraphSpacing: CGFloat
        var headingScales: [CGFloat]

        /// Map a resolved sill palette + typography knobs into the renderer Style —
        /// glance's `rendererStyle` recipe (neutral white-alpha overlays come from the
        /// shared `ink` tier so they track the theme): wash ≈ inline pill / outer
        /// rule, subtle ≈ block / header bg / heading underline, strong ≈ blockquote
        /// bar.
        @MainActor
        init(palette: ResolvedPalette, markdown: MarkdownStyle) {
            baseFontSize = markdown.baseFontSize
            bodyLineSpacing = markdown.bodyLineSpacing
            foreground = palette.foreground
            tertiary = palette.tertiary
            primary = palette.primary
            border = palette.border
            inlineCodeBackground = palette.ink(.wash, of: .foreground)
            codeBlockBackground = palette.ink(.subtle, of: .foreground)
            tableHeaderBackground = palette.ink(.subtle, of: .foreground)
            tableOuterBorder = palette.ink(.wash, of: .foreground)
            blockquoteBar = palette.ink(.strong, of: .foreground)
            headingUnderline = palette.ink(.subtle, of: .foreground)
            codeBlockCornerRadius = markdown.pillCornerRadius
            codeBlockIndent = markdown.codeBlockIndent
            blockquoteIndent = markdown.blockquoteIndent
            listIndent = markdown.listIndent
            codeBlockParagraphSpacing = markdown.codeBlockParagraphSpacing
            headingScales = markdown.headingScales
        }
    }

    let style: Style
    let highlighter: MarkdownHighlighter?

    func render(_ text: String) -> NSAttributedString {
        let document = Document(parsing: text)
        var visitor = Visitor(style: style, highlighter: highlighter)
        let out = NSMutableAttributedString()
        let children = Array(document.children)
        for (index, child) in children.enumerated() {
            out.append(visitor.visit(child))
            // The SAME block-join policy the visitor applies to nested siblings —
            // this is the document's top level, not a second policy.
            visitor.appendBlockSeparator(to: out, after: index, of: children.count)
        }
        return out
    }

    /// `text` as it is, with no markup read: one run in the attributes that a
    /// markdown document gives its body, so a host that switches between the two
    /// keeps the same type.
    func renderPlain(_ text: String) -> NSAttributedString {
        NSAttributedString(string: text,
                           attributes: Visitor(style: style, highlighter: nil).bodyAttrs())
    }
}

private struct Visitor: MarkupVisitor {
    typealias Result = NSAttributedString

    let style: MarkdownRenderer.Style
    let highlighter: MarkdownHighlighter?

    private var bodyFont: NSFont { .systemFont(ofSize: style.baseFontSize) }
    private var monoFont: NSFont { .monospacedSystemFont(ofSize: style.baseFontSize, weight: .regular) }

    /// The list items around the block being visited. A blockquote counts from 0 again:
    /// it moves in as a whole, and its content is laid out inside it.
    var listDepth = 0

    /// Where the block being visited starts, from the left edge of the document or of the
    /// blockquote around it.
    private var indent: CGFloat { CGFloat(listDepth) * style.listIndent }

    private func bodyParagraph() -> NSMutableParagraphStyle {
        let p = NSMutableParagraphStyle()
        p.lineSpacing = style.bodyLineSpacing
        p.firstLineHeadIndent = indent
        p.headIndent = indent
        return p
    }

    /// Starts a box (code block, blockquote or table) where the text of the list item
    /// around it starts. The margin is the table's own, because AppKit ignores the margin
    /// of a cell when the table collapses its borders.
    private func moveIn(_ table: NSTextTable) {
        table.setWidth(indent, type: .absoluteValueType, for: .margin, edge: .minX)
    }

    /// The boxes (code block, blockquote or table) around a character, outermost first.
    private func boxes(in s: NSAttributedString, at index: Int) -> [NSTextBlock] {
        (s.attribute(.paragraphStyle, at: index, effectiveRange: nil) as? NSParagraphStyle)?.textBlocks ?? []
    }

    fileprivate func bodyAttrs() -> [NSAttributedString.Key: Any] {
        [.font: bodyFont, .foregroundColor: style.foreground, .paragraphStyle: bodyParagraph()]
    }

    /// The block-join policy, in one place: sibling blocks are separated by ONE
    /// body-attributed newline (each block carries its own paragraphSpacing, so
    /// "\n\n" would double the gap), and nothing follows the last sibling.
    ///
    /// `fileprivate`, not `private`, because `MarkdownRenderer.render` joins the
    /// DOCUMENT's top-level siblings and must use this same policy — it used to
    /// append a bare `"\n"` of its own, which is only invisible when the newline
    /// merges into the preceding block's last line. After a code block,
    /// blockquote or table (each ends with its own unconditional terminator) the
    /// separator starts a fresh line fragment and is sized by its OWN font, so a
    /// bare one collapsed the gap to 14.0pt against a body-attributed 20.0pt
    /// (measured 2026-08-03, system 13 + `bodyLineSpacing` 4).
    ///
    /// This is the block SEPARATOR only. The other bare `"\n"`s in this file are a
    /// different operation and must NOT be routed through here: the code-block and
    /// table-cell terminators are unconditional, and the cell's own paragraph style
    /// is stamped over them afterwards — they are deliberately unattributed. A
    /// blockquote sets the height of its own terminator.
    fileprivate func appendBlockSeparator(to out: NSMutableAttributedString,
                                          after index: Int, of count: Int) {
        guard index < count - 1 else { return }
        out.append(NSAttributedString(string: "\n", attributes: bodyAttrs()))
    }

    mutating func defaultVisit(_ markup: Markup) -> NSAttributedString {
        let out = NSMutableAttributedString()
        for child in markup.children { out.append(visit(child)) }
        return out
    }

    mutating func visitText(_ text: Markdown.Text) -> NSAttributedString {
        NSAttributedString(string: text.plainText, attributes: bodyAttrs())
    }

    mutating func visitSoftBreak(_ break_: SoftBreak) -> NSAttributedString {
        NSAttributedString(string: " ", attributes: bodyAttrs())
    }

    mutating func visitLineBreak(_ break_: LineBreak) -> NSAttributedString {
        NSAttributedString(string: "\n", attributes: bodyAttrs())
    }

    mutating func visitStrong(_ strong: Strong) -> NSAttributedString {
        let inner = NSMutableAttributedString()
        for child in strong.children { inner.append(visit(child)) }
        applyTrait(.boldFontMask, to: inner)
        return inner
    }

    mutating func visitEmphasis(_ emphasis: Emphasis) -> NSAttributedString {
        let inner = NSMutableAttributedString()
        for child in emphasis.children { inner.append(visit(child)) }
        applyTrait(.italicFontMask, to: inner)
        return inner
    }

    mutating func visitStrikethrough(_ strikethrough: Strikethrough) -> NSAttributedString {
        let inner = NSMutableAttributedString()
        for child in strikethrough.children { inner.append(visit(child)) }
        let r = NSRange(location: 0, length: inner.length)
        inner.addAttribute(.strikethroughStyle, value: NSUnderlineStyle.single.rawValue, range: r)
        return inner
    }

    /// Inline code: `.backgroundColor` marks the run; `InlineCodePillLayoutManager`
    /// rounds it into the pill.
    mutating func visitInlineCode(_ code: InlineCode) -> NSAttributedString {
        NSAttributedString(string: code.code, attributes: [
            .font: monoFont,
            .foregroundColor: style.foreground,
            .backgroundColor: style.inlineCodeBackground,
            .paragraphStyle: bodyParagraph(),
        ])
    }

    mutating func visitLink(_ link: Markdown.Link) -> NSAttributedString {
        let inner = NSMutableAttributedString()
        for child in link.children { inner.append(visit(child)) }
        let r = NSRange(location: 0, length: inner.length)
        if let dest = link.destination, let url = URL(string: dest) {
            inner.addAttribute(.link, value: url, range: r)
        }
        inner.addAttribute(.foregroundColor, value: style.primary, range: r)
        inner.addAttribute(.underlineStyle, value: NSUnderlineStyle.single.rawValue, range: r)
        return inner
    }

    mutating func visitImage(_ image: Markdown.Image) -> NSAttributedString {
        // No image fetch in a transient panel — show alt text / a `[image: …]` stub.
        var alt = ""
        for child in image.children {
            if let text = child as? Markdown.Text { alt += text.plainText }
        }
        let label = alt.isEmpty ? "image" : alt
        return NSAttributedString(string: "[image: \(label)]", attributes: bodyAttrs())
    }

    mutating func visitInlineHTML(_ inline: InlineHTML) -> NSAttributedString {
        NSAttributedString(string: inline.rawHTML, attributes: bodyAttrs())   // raw passthrough
    }

    mutating func visitParagraph(_ paragraph: Paragraph) -> NSAttributedString {
        let inner = NSMutableAttributedString()
        for child in paragraph.children { inner.append(visit(child)) }
        return inner   // trailing newline added by the caller (Document / Blockquote / ListItem)
    }

    mutating func visitHeading(_ heading: Heading) -> NSAttributedString {
        let level = max(1, min(6, heading.level))
        let scaleIndex = level - 1
        let scale = scaleIndex < style.headingScales.count ? style.headingScales[scaleIndex] : 1.0
        let size = style.baseFontSize * scale
        let font = NSFont.boldSystemFont(ofSize: size)

        let inner = NSMutableAttributedString()
        for child in heading.children { inner.append(visit(child)) }

        let p = bodyParagraph()
        p.paragraphSpacingBefore = size * 0.4
        p.paragraphSpacing = size * 0.45   // ~1 line of breathing room after a heading

        let r = NSRange(location: 0, length: inner.length)
        inner.addAttributes([.font: font, .foregroundColor: style.foreground, .paragraphStyle: p], range: r)
        // h1 / h2 get a GitHub-style subtle underline; h3+ would be noisy.
        if level <= 2 {
            inner.addAttributes([
                .underlineStyle: NSUnderlineStyle.single.rawValue,
                .underlineColor: style.headingUnderline,
            ], range: r)
        }
        return inner
    }

    mutating func visitCodeBlock(_ codeBlock: CodeBlock) -> NSAttributedString {
        var code = codeBlock.code
        if code.hasSuffix("\n") { code.removeLast() }

        // Background = a 1-cell NSTextTable so a paragraph rectangle is drawn:
        //   - `.backgroundColor` would tear into per-line pills across the line gap
        //   - a bare NSTextBlock collapses to one glyph wide without a width
        // (the same mechanism the GFM table uses.)
        let table = NSTextTable()
        table.numberOfColumns = 1
        table.layoutAlgorithm = .automaticLayoutAlgorithm
        table.collapsesBorders = true
        table.hidesEmptyCells = false
        moveIn(table)

        let block = CodeBlockBox(table: table, startingRow: 0, rowSpan: 1,
                                 startingColumn: 0, columnSpan: 1)
        block.cornerRadius = style.codeBlockCornerRadius
        block.backgroundColor = style.codeBlockBackground
        block.setWidth(12, type: .absoluteValueType, for: .padding)
        block.setWidth(style.codeBlockIndent, type: .absoluteValueType, for: .padding, edge: .minX)
        block.setWidth(style.codeBlockIndent, type: .absoluteValueType, for: .padding, edge: .maxX)
        block.setWidth(0, type: .absoluteValueType, for: .border)

        let codeP = NSMutableParagraphStyle()
        codeP.lineSpacing = 2
        codeP.lineBreakMode = .byCharWrapping   // code has no word boundaries
        codeP.textBlocks = [block]
        codeP.paragraphSpacing = style.codeBlockParagraphSpacing
        codeP.paragraphSpacingBefore = style.codeBlockParagraphSpacing

        let result = NSMutableAttributedString()

        // language label: right-aligned dim first paragraph inside the cell.
        if let lang = codeBlock.language?.trimmingCharacters(in: .whitespaces), !lang.isEmpty {
            let labelP = NSMutableParagraphStyle()
            labelP.alignment = .right
            labelP.lineSpacing = 0
            labelP.textBlocks = [block]
            let labelFont = NSFont.monospacedSystemFont(ofSize: style.baseFontSize * 0.78, weight: .regular)
            result.append(NSAttributedString(string: lang + "\n", attributes: [
                .font: labelFont,
                .foregroundColor: style.tertiary,
                .paragraphStyle: labelP,
            ]))
        }

        // Syntax highlight via sill's pluggable highlighter (bridged Color → NSColor);
        // nil ⇒ plain themed mono.
        let codeAttr: NSMutableAttributedString
        if let highlighted = highlighter?.highlight(code, language: codeBlock.language) {
            codeAttr = NSMutableAttributedString(attributedString: bridge(highlighted))
        } else {
            codeAttr = NSMutableAttributedString(string: code, attributes: [
                .font: monoFont, .foregroundColor: style.foreground])
        }
        codeAttr.append(NSAttributedString(string: "\n"))   // close the cell paragraph
        let codeRange = NSRange(location: 0, length: codeAttr.length)
        codeAttr.addAttribute(.paragraphStyle, value: codeP, range: codeRange)

        result.append(codeAttr)
        return result
    }

    mutating func visitHTMLBlock(_ html: HTMLBlock) -> NSAttributedString {
        NSAttributedString(string: html.rawHTML, attributes: [
            .font: monoFont, .foregroundColor: style.tertiary, .paragraphStyle: bodyParagraph()])
    }

    mutating func visitBlockQuote(_ blockQuote: BlockQuote) -> NSAttributedString {
        let inner = NSMutableAttributedString()
        let children = Array(blockQuote.children)
        let outerDepth = listDepth
        listDepth = 0
        for (index, child) in children.enumerated() {
            inner.append(visit(child))
            appendBlockSeparator(to: inner, after: index, of: children.count)
        }
        listDepth = outerDepth

        // GitHub-style left bar: 1-cell NSTextTable, only the left border thick+colored.
        let table = NSTextTable()
        table.numberOfColumns = 1
        table.collapsesBorders = false   // a 1-cell collapsed table can drop the border
        table.hidesEmptyCells = false
        moveIn(table)

        let block = NSTextTableBlock(table: table, startingRow: 0, rowSpan: 1,
                                     startingColumn: 0, columnSpan: 1)
        let bar: CGFloat = 4
        block.setWidth(0, type: .absoluteValueType, for: .border)
        block.setWidth(bar, type: .absoluteValueType, for: .border, edge: .minX)
        block.setBorderColor(style.blockquoteBar, for: .minX)
        block.setWidth(max(0, style.blockquoteIndent - bar), type: .absoluteValueType,
                       for: .padding, edge: .minX)
        block.setWidth(4, type: .absoluteValueType, for: .padding, edge: .maxX)
        block.setWidth(2, type: .absoluteValueType, for: .padding, edge: .minY)
        block.setWidth(2, type: .absoluteValueType, for: .padding, edge: .maxY)

        let closing = NSMutableParagraphStyle()
        closing.lineSpacing = style.bodyLineSpacing
        if inner.length > 0, !boxes(in: inner, at: inner.length - 1).isEmpty {
            // A box at the end has closed its own paragraph, but AppKit stops the bar at the
            // last line of text, short of the bottom of that box. The newline then stands on
            // a line of its own, too low to be seen, which takes the bar past the box.
            closing.lineSpacing = 0
            closing.maximumLineHeight = 1
        }
        inner.append(NSAttributedString(string: "\n", attributes: [.paragraphStyle: closing]))
        let r = NSRange(location: 0, length: inner.length)
        inner.enumerateAttribute(.paragraphStyle, in: r) { value, range, _ in
            // Go around the paragraph, which keeps its own style and the boxes it is in:
            // `textBlocks` runs from the outermost to the innermost.
            let content = value as? NSParagraphStyle ?? .default
            let p = content.mutableCopy() as! NSMutableParagraphStyle
            p.textBlocks.insert(block, at: 0)
            inner.addAttribute(.paragraphStyle, value: p, range: range)
            // The quote dims its text. A code block keeps the colors of its highlighter.
            if !(content.textBlocks.last is CodeBlockBox) {
                inner.addAttribute(.foregroundColor, value: style.tertiary, range: range)
            }
        }
        return inner
    }

    /// The marker of a bullet list at each depth; deeper lists keep the last one. All three
    /// are glyphs of the system font with one width, so the text starts equally far from
    /// each. The square that browsers use third (▪) comes from a wider fallback font.
    private static let bullets = ["•", "◦", "⁃"]

    mutating func visitUnorderedList(_ list: UnorderedList) -> NSAttributedString {
        let out = NSMutableAttributedString()
        let bullet = Self.bullets[min(listDepth, Self.bullets.count - 1)] + "  "
        let items = list.children.compactMap { $0 as? ListItem }
        for (index, item) in items.enumerated() {
            let prefix = listItemPrefix(item) ?? bullet
            out.append(renderListItem(item, prefix: prefix))
            appendBlockSeparator(to: out, after: index, of: items.count)
        }
        return out
    }

    mutating func visitOrderedList(_ list: OrderedList) -> NSAttributedString {
        let out = NSMutableAttributedString()
        let items = list.children.compactMap { $0 as? ListItem }
        let start = Int(list.startIndex)
        for (index, item) in items.enumerated() {
            out.append(renderListItem(item, prefix: "\(start + index).  "))
            appendBlockSeparator(to: out, after: index, of: items.count)
        }
        return out
    }

    private mutating func listItemPrefix(_ item: ListItem) -> String? {
        switch item.checkbox {   // GFM task list
        case .checked: return "☑  "
        case .unchecked: return "☐  "
        case .none: return nil
        }
    }

    private mutating func renderListItem(_ item: ListItem, prefix: String) -> NSAttributedString {
        let markerIndent = indent
        listDepth += 1
        defer { listDepth -= 1 }

        let content = NSMutableAttributedString()
        let children = Array(item.children)
        for (index, child) in children.enumerated() {
            content.append(visit(child))
            appendBlockSeparator(to: content, after: index, of: children.count)
        }

        // TextKit lays a paragraph out by the style of its first character, so the
        // marker's style is the one that the first line and its wrapped lines take.
        let p = bodyParagraph()
        p.firstLineHeadIndent = markerIndent
        // `- - a` puts two markers on one line, which wraps under the text of the inner one.
        if content.length > 0,
           let first = content.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle {
            p.headIndent = max(p.headIndent, first.headIndent)
        }

        // For the same reason, a box needs a paragraph of its own: on the marker's line it
        // would lose its first paragraph, and the box with it.
        let startsWithBox = content.length > 0 && !boxes(in: content, at: 0).isEmpty
        let out = NSMutableAttributedString(string: startsWithBox ? prefix + "\n" : prefix, attributes: [
            .font: bodyFont, .foregroundColor: style.foreground, .paragraphStyle: p])
        out.append(content)
        return out
    }

    mutating func visitThematicBreak(_ thematicBreak: ThematicBreak) -> NSAttributedString {
        let table = NSTextTable()
        table.numberOfColumns = 1
        table.collapsesBorders = false   // a 1-cell collapsed table can drop the border
        table.hidesEmptyCells = false
        moveIn(table)

        // The rule runs through the middle of the height of a line of text.
        let line = (bodyFont.ascender - bodyFont.descender).rounded()
        let above = ((line - 1) / 2).rounded(.down)
        // TextKit leaves out the space before the first paragraph of a text, but not the
        // margin of a box.
        let startsTheText = thematicBreak.parent is Markdown.Document && thematicBreak.indexInParent == 0
        let space = style.bodyLineSpacing * 2
        let block = NSTextTableBlock(table: table, startingRow: 0, rowSpan: 1,
                                     startingColumn: 0, columnSpan: 1)
        block.setWidth(startsTheText ? above : space + above, type: .absoluteValueType,
                       for: .margin, edge: .minY)
        block.setWidth(1, type: .absoluteValueType, for: .border, edge: .minY)
        block.setBorderColor(style.tertiary, for: .minY)

        let p = NSMutableParagraphStyle()
        p.lineSpacing = style.bodyLineSpacing
        p.minimumLineHeight = line - 1 - above
        p.maximumLineHeight = line - 1 - above
        p.paragraphSpacing = space
        p.textBlocks = [block]
        // Unlike the other boxes, this one does not end its own paragraph: the newline that
        // joins the next block does, so no empty line follows. A box needs a character, and
        // the space is it.
        return NSAttributedString(string: " ", attributes: [
            .font: bodyFont, .foregroundColor: style.tertiary, .paragraphStyle: p])
    }

    /// GFM table via NSTextTable + NSTextTableBlock — real rules, CJK-safe columns.
    mutating func visitTable(_ table: Markdown.Table) -> NSAttributedString {
        let head = Array(table.head.cells)
        let bodyRows: [[Markdown.Table.Cell]] = table.body.rows.map { Array($0.cells) }
        let columns = max(head.count, bodyRows.map { $0.count }.max() ?? 0)
        guard columns > 0 else { return NSAttributedString() }

        let textTable = NSTextTable()
        textTable.numberOfColumns = columns
        textTable.layoutAlgorithm = .automaticLayoutAlgorithm
        textTable.collapsesBorders = true
        textTable.hidesEmptyCells = false
        // outer frame heavier than inner: collapsed borders let the thicker win.
        textTable.setBorderColor(style.tableOuterBorder)
        textTable.setWidth(1.2, type: .absoluteValueType, for: .border)
        moveIn(textTable)

        let alignments = table.columnAlignments

        let out = NSMutableAttributedString()
        out.append(renderTableRow(head, columns: columns, rowIndex: 0, isHeader: true,
                                  table: textTable, alignments: alignments))
        for (rowOffset, row) in bodyRows.enumerated() {
            out.append(renderTableRow(row, columns: columns, rowIndex: rowOffset + 1,
                                      isHeader: false, table: textTable, alignments: alignments))
        }
        return out
    }

    /// GFM column alignment (`:--`/`:-:`/`--:`) → cell paragraph alignment; default left.
    private func cellAlignment(_ a: Markdown.Table.ColumnAlignment?) -> NSTextAlignment {
        switch a {
        case .center: return .center
        case .right: return .right
        case .left, .none: return .left
        }
    }

    private mutating func renderTableRow(_ cells: [Markdown.Table.Cell], columns: Int,
                                         rowIndex: Int, isHeader: Bool,
                                         table textTable: NSTextTable,
                                         alignments: [Markdown.Table.ColumnAlignment?]) -> NSAttributedString {
        let row = NSMutableAttributedString()
        for colIndex in 0..<columns {
            let block = makeTableCellBlock(table: textTable, row: rowIndex, column: colIndex, isHeader: isHeader)
            let p = NSMutableParagraphStyle()
            p.textBlocks = [block]
            p.lineSpacing = style.bodyLineSpacing
            p.alignment = cellAlignment(colIndex < alignments.count ? alignments[colIndex] : nil)

            let inner = NSMutableAttributedString()
            if colIndex < cells.count {
                for child in cells[colIndex].children { inner.append(visit(child)) }
            }
            if isHeader { applyTrait(.boldFontMask, to: inner) }
            inner.append(NSAttributedString(string: "\n"))   // cell paragraph terminator
            let r = NSRange(location: 0, length: inner.length)
            inner.addAttribute(.paragraphStyle, value: p, range: r)
            inner.enumerateAttribute(.font, in: r) { value, range, _ in
                if value == nil { inner.addAttribute(.font, value: bodyFont, range: range) }
            }
            row.append(inner)
        }
        return row
    }

    private func makeTableCellBlock(table: NSTextTable, row: Int, column: Int,
                                    isHeader: Bool) -> NSTextTableBlock {
        let block = NSTextTableBlock(table: table, startingRow: row, rowSpan: 1,
                                     startingColumn: column, columnSpan: 1)
        block.setBorderColor(style.border)
        block.setWidth(0.5, type: .absoluteValueType, for: .border)
        block.setWidth(8, type: .absoluteValueType, for: .padding)
        if isHeader { block.backgroundColor = style.tableHeaderBackground }
        return block
    }

    private func applyTrait(_ trait: NSFontTraitMask, to s: NSMutableAttributedString) {
        let r = NSRange(location: 0, length: s.length)
        s.enumerateAttribute(.font, in: r) { value, range, _ in
            let original = (value as? NSFont) ?? bodyFont
            s.addAttribute(.font, value: NSFontManager.shared.convert(original, toHaveTrait: trait), range: range)
        }
    }

    /// Bridge an injected highlighter's `AttributedString` (SwiftUI `Color` runs) into
    /// an `NSAttributedString` with the mono font + per-run `NSColor`. Avoids the lossy
    /// `NSAttributedString(AttributedString)` path (which drops SwiftUI-scope colors).
    private func bridge(_ highlighted: AttributedString) -> NSAttributedString {
        let out = NSMutableAttributedString()
        for run in highlighted.runs {
            let text = String(highlighted[run.range].characters)
            let color = run.foregroundColor.map { NSColor($0) } ?? style.foreground
            out.append(NSAttributedString(string: text, attributes: [.font: monoFont, .foregroundColor: color]))
        }
        return out
    }
}

/// The box of a code block: a rounded fill, where AppKit fills a square one.
private final class CodeBlockBox: NSTextTableBlock {
    var cornerRadius: CGFloat = 0

    override func drawBackground(withFrame frameRect: NSRect, in controlView: NSView?,
                                 characterRange charRange: NSRange, layoutManager: NSLayoutManager) {
        backgroundColor?.setFill()
        NSBezierPath(roundedRect: frameRect, xRadius: cornerRadius, yRadius: cornerRadius).fill()
    }
}
