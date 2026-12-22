import SwiftUI
import PaletteKit

/// The public themed front for text that is NOT markdown: it shows `text` exactly as
/// given, on the same floor-3 `NSTextView` as `MarkdownView`, so selection, ⌘C, ⌘F and
/// the 5pt side margin are the same and a host can offer both forms of one text.
/// Content-sized — wrap in a `ScrollView` for a clamped/scrolling popover.
public struct PlainTextView: View {
    @Environment(\.sillPalette) private var ambientPalette
    private let explicitPalette: ResolvedPalette?
    /// Explicit argument > ambient `.sillTheme(_:)` > the process default.
    public var palette: ResolvedPalette { explicitPalette ?? ambientPalette ?? pal }
    public var text: String
    /// Only `baseFontSize` and `bodyLineSpacing` apply: plain text has no blocks.
    public var style: MarkdownStyle

    public init(palette: ResolvedPalette? = nil,
                text: String,
                style: MarkdownStyle = .default) {
        self.explicitPalette = palette
        self.text = text
        self.style = style
    }

    public var body: some View {
        MarkdownTextView(palette: palette, content: .plain(text), style: style)
    }
}
