import AppKit

/// `NSLayoutManager` subclass that paints `.backgroundColor`-attributed ranges
/// (= inline code) as a rounded "pill" instead of a square fill. Ported from
/// glance's `GlanceLayoutManager` — the AppKit floor-3 technique sill adopts so the
/// markdown stays natively selectable while inline code rounds (a SwiftUI
/// `textRenderer` pill cannot coexist with `.textSelection`; see the #17f spec).
///
/// AppKit sends every other background through the same method: the washes and the rules
/// of the `NSTextTable` boxes (code blocks / blockquotes / GFM tables), and the selection.
/// Those are drawn as AppKit draws them, because the outset that gives a pill room makes
/// a 1pt rule 7pt wide.
///
/// TextKit 1 only: the host builds the `NSTextStorage`/`NSTextContainer` stack
/// explicitly so this override is in effect (a plain `NSTextView(frame:)` would pick
/// TextKit 2 and bypass it).
final class InlineCodePillLayoutManager: NSLayoutManager {

    /// Pill corner radius — a shallow, one-character-ish rounding.
    var cornerRadius: CGFloat = 4
    /// Horizontal padding added on each side (negative inset = grow): the
    /// `.backgroundColor` attribute only spans the glyph advance, so widen it a touch
    /// to give the pill breathing room.
    var horizontalInset: CGFloat = -3
    /// Vertical inset (0 = line-height tight).
    var verticalInset: CGFloat = 0

    override func fillBackgroundRectArray(_ rectArray: UnsafePointer<NSRect>,
                                          count rectCount: Int,
                                          forCharacterRange charRange: NSRange,
                                          color: NSColor) {
        guard isInlineCode(charRange, filledWith: color) else {
            super.fillBackgroundRectArray(rectArray, count: rectCount,
                                          forCharacterRange: charRange, color: color)
            return
        }
        color.set()
        for i in 0..<rectCount {
            let rect = rectArray[i].insetBy(dx: horizontalInset, dy: verticalInset)
            NSBezierPath(roundedRect: rect, xRadius: cornerRadius, yRadius: cornerRadius).fill()
        }
    }

    /// The color alone cannot tell: the frame of a table has the color of the pill. But a
    /// box is filled for all of its characters, and the newline that ends it is never code.
    private func isInlineCode(_ charRange: NSRange, filledWith color: NSColor) -> Bool {
        guard let textStorage, charRange.length > 0, NSMaxRange(charRange) <= textStorage.length else {
            return false
        }
        var run = NSRange()
        let background = textStorage.attribute(.backgroundColor, at: charRange.location,
                                               longestEffectiveRange: &run, in: charRange)
        return run == charRange && (background as? NSColor) == color
    }
}
