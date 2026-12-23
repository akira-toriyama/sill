import SwiftUI
import AppKit
import PaletteKit

/// The floor-3 `NSTextView` host behind `MarkdownView` and `PlainTextView`: a single
/// TextKit 1 text view that renders the whole text (built by `MarkdownRenderer`) so
/// selection is continuous and the `InlineCodePillLayoutManager` can round inline code.
/// Content-sized (no scroll of its own — a consumer that needs clamping wraps it in a
/// `ScrollView`), so it drops into a SwiftUI layout like any view. Re-themes by
/// reassigning `palette` (the rendered attributed string is rebuilt in `updateNSView`).
struct MarkdownTextView: NSViewRepresentable {
    enum Content {
        case markdown(String, highlighter: MarkdownHighlighter?)
        case plain(String)
    }

    var palette: ResolvedPalette
    var content: Content
    var style: MarkdownStyle

    func makeNSView(context: Context) -> NSTextView {
        // Explicit TextKit 1 stack so InlineCodePillLayoutManager's
        // fillBackgroundRectArray override is in effect (NSTextView(frame:) picks
        // TextKit 2 and bypasses it).
        let textStorage = NSTextStorage()
        let layoutManager = InlineCodePillLayoutManager()
        textStorage.addLayoutManager(layoutManager)
        let container = NSTextContainer(size: NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        // `lineFragmentPadding` stays at AppKit's 5: the pill outset (3) and the half point
        // by which AppKit shifts a table reach past the text, and the view clips there.
        layoutManager.addTextContainer(container)

        let textView = SelectableTextView(frame: .zero, textContainer: container)
        textView.isEditable = false
        textView.isSelectable = true
        textView.drawsBackground = false
        textView.usesFindBar = true
        textView.textContainerInset = .zero
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        apply(to: textView)
        return textView
    }

    func updateNSView(_ textView: NSTextView, context: Context) {
        apply(to: textView)
    }

    /// Lay the text out at the proposed width and report the used height so SwiftUI
    /// sizes the view to its content (the consumer supplies the width).
    func sizeThatFits(_ proposal: ProposedViewSize, nsView textView: NSTextView,
                      context: Context) -> CGSize? {
        guard let width = proposal.width, width > 0, width.isFinite,
              let container = textView.textContainer,
              let layoutManager = textView.layoutManager else { return nil }
        container.containerSize = NSSize(width: width, height: CGFloat.greatestFiniteMagnitude)
        layoutManager.ensureLayout(for: container)
        let used = layoutManager.usedRect(for: container)
        return CGSize(width: width, height: ceil(used.height))
    }

    @MainActor
    private func apply(to textView: NSTextView) {
        let rendererStyle = MarkdownRenderer.Style(palette: palette, markdown: style)
        let rendered = switch content {
        case .markdown(let source, let highlighter):
            MarkdownRenderer(style: rendererStyle, highlighter: highlighter).render(source)
        case .plain(let text):
            MarkdownRenderer(style: rendererStyle, highlighter: nil).renderPlain(text)
        }
        textView.textStorage?.setAttributedString(rendered)
        // The view draws a link in these attributes, over the ones in the text.
        textView.linkTextAttributes?[.foregroundColor] = palette.primary
        (textView.layoutManager as? InlineCodePillLayoutManager)?.cornerRadius = style.pillCornerRadius
    }
}

/// `NSTextView` that copies the selection on ⌘C and opens the find bar on ⌘F even with
/// no host Edit menu in the responder chain — so both work in a non-activating popover
/// (glance) or a menu-less bench (prism), not only inside a full app menu bar.
final class SelectableTextView: NSTextView {
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command {
            switch event.charactersIgnoringModifiers {
            case "c" where selectedRange().length > 0:
                copy(nil)
                return true
            case "f" where openFindBar():
                return true
            default:
                break
            }
        }
        return super.performKeyEquivalent(with: event)
    }

    /// Returns whether ⌘F was this view's to take. AppKit offers a key equivalent to
    /// every view in the window, focused or not, so ⌘F is left to another text view that
    /// has the focus. It is also left alone with no scroll view for the find bar to sit in.
    private func openFindBar() -> Bool {
        guard let scrollView = enclosingScrollView else { return false }
        if let focused = window?.firstResponder as? NSText, focused !== self {
            guard let findBar = scrollView.findBarView, focused.isDescendant(of: findBar) else {
                return false
            }
            // Already in the search field. Several text views can share the scroll view and
            // its one find bar, and opening it again here would point it at the first.
            focused.selectAll(nil)
            return true
        }
        let sender = NSMenuItem()   // the action is read off the sender's tag
        sender.tag = NSTextFinder.Action.showFindInterface.rawValue
        performTextFinderAction(sender)
        return true
    }

    private var findBarObservation: NSKeyValueObservation?

    /// Every way to open the find bar comes through here: ⌘F above, and a host's Edit menu.
    override func performTextFinderAction(_ sender: Any?) {
        super.performTextFinderAction(sender)
        guard let scrollView = enclosingScrollView, scrollView.isFindBarVisible else { return }
        findBarObservation = scrollView.observe(\.isFindBarVisible) { [weak self] scrollView, _ in
            MainActor.assumeIsolated {
                if !scrollView.isFindBarVisible { self?.findBarDidClose() }
            }
        }
    }

    /// Done and Esc leave the focus with no view, so the arrow and Page keys would do
    /// nothing until the next click. This view takes it, unless another one has it.
    private func findBarDidClose() {
        findBarObservation = nil
        guard let window, window.firstResponder === window else { return }
        window.makeFirstResponder(self)
    }
}
