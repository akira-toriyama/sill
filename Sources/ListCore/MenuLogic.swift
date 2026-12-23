import Foundation

/// The pure intent a menu derives from a key code. AppKit-side conditionals
/// (does the highlighted row have a submenu? is there a parent level?) and the
/// side effects (open/close/dismiss/activate) stay in `ThemedMenu.handleKeyDown`.
public enum MenuKeyIntent: Sendable, Equatable {
    case moveDown, moveUp, openSubmenu, closeLevel, activate, escapeLevel, dismissTab, passThrough
}

/// How the menu LEVEL being keyed is laid out. A `.vertical` level (a drop-down /
/// submenu list) navigates ↑↓ and opens a child with → (beside it); a `.horizontal`
/// level (a toolbar / menu-bar root) navigates ←→ along the row and opens a child
/// with ↓ (below it). Orientation is per-LEVEL — a horizontal root's vertical child
/// still keys vertically — so the caller passes the active leaf's own orientation.
public enum MenuOrientation: Sendable, Equatable { case vertical, horizontal }

/// Map a macOS virtual key code to a menu intent (mirrors the switch in
/// `ThemedMenu.handleKeyDown`). Pure / Foundation-only. Orientation defaults to
/// `.vertical` (the historical behavior — an unchanged caller keeps its meaning).
///
/// The intent VOCABULARY is orientation-neutral (`moveDown` = "the next item",
/// `openSubmenu` = "open the child in the presentation's natural direction"); only
/// the key→intent MAPPING flips, so `handleKeyDown` needs no per-axis branching
/// beyond calling the leaf's own move/open helpers. `closeLevel` (←) is vertical-only
/// — on a horizontal bar ← is "previous item", and the top-level bar has no parent
/// level to close up to.
public func menuKeyIntent(keyCode: UInt16, orientation: MenuOrientation = .vertical) -> MenuKeyIntent {
    switch orientation {
    case .vertical:
        switch keyCode {
        case 125: return .moveDown      // ↓ next
        case 126: return .moveUp        // ↑ prev
        case 124: return .openSubmenu   // → open child (beside the row)
        case 123: return .closeLevel    // ← close one level
        case 36, 76, 49: return .activate   // ⏎ / keypad ⏎ / Space
        case 53: return .escapeLevel    // Esc
        case 48: return .dismissTab     // Tab
        default: return .passThrough
        }
    case .horizontal:
        switch keyCode {
        case 124: return .moveDown      // → next (along the bar)
        case 123: return .moveUp        // ← prev (along the bar)
        case 125: return .openSubmenu   // ↓ open child (below the item)
        case 36, 76, 49: return .activate   // ⏎ / keypad ⏎ / Space
        case 53: return .escapeLevel    // Esc
        case 48: return .dismissTab     // Tab
        default: return .passThrough    // ↑ (126) has no meaning on a top bar → host/IME safe
        }
    }
}

// MARK: - A menu that owns the keyboard

/// Map a keyDown to its intent in a menu no key gets past (`ThemedMenu.ownsKeyboard`).
/// The letters are free there, so `j` / ⌃N and `k` / ⌃P move along a `.vertical` level
/// as ↓ and ↑ do. Tab, which otherwise goes on to the host, means nothing, and neither
/// does a ⌘-chord on a letter. `characters` is the event's `charactersIgnoringModifiers`.
public func menuOwnedKeyIntent(keyCode: UInt16, characters: String?,
                               control: Bool = false, command: Bool = false,
                               orientation: MenuOrientation = .vertical) -> MenuKeyIntent {
    let intent = menuKeyIntent(keyCode: keyCode, orientation: orientation)
    if intent == .dismissTab { return .passThrough }
    guard intent == .passThrough, orientation == .vertical, !command else { return intent }
    switch characters?.lowercased() {
    case "j": return .moveDown
    case "k": return .moveUp
    default:  return control ? menuControlIntent(characters) : .passThrough
    }
}

/// ⌃N / ⌃P, the Emacs moves.
private func menuControlIntent(_ characters: String?) -> MenuKeyIntent {
    switch characters?.lowercased() {
    case "n": return .moveDown
    case "p": return .moveUp
    default:  return .passThrough
    }
}

// MARK: - Type to filter

/// What one keyDown means to a menu that filters by typing: it edits the filter
/// text, or it is one of the menu's own keys.
public enum MenuFilterKey: Sendable, Equatable {
    case insert(String)
    case deleteBackward
    case menu(MenuKeyIntent)
}

/// Map a keyDown to its meaning while a menu filters by typing. Printable
/// characters are text, so Space and `j`/`k` type instead of activating or moving;
/// ↑↓ and ⌃N/⌃P move. `characters` is the event's `charactersIgnoringModifiers`.
/// A key that means nothing here (Tab, a ⌘-chord, an F-key) is `.passThrough`.
public func menuFilterKey(keyCode: UInt16, characters: String?,
                          control: Bool = false, command: Bool = false) -> MenuFilterKey {
    switch keyCode {
    case 51: return .deleteBackward
    case 36, 76, 53, 123, 124, 125, 126: return .menu(menuKeyIntent(keyCode: keyCode))
    default: break
    }
    guard let characters, characters.count == 1,
          let scalar = characters.unicodeScalars.first?.value else { return .menu(.passThrough) }
    if control { return .menu(menuControlIntent(characters)) }
    // AppKit reports function keys as characters in U+F700–F8FF.
    let isText = scalar >= 0x20 && scalar != 0x7F && !(0xF700...0xF8FF).contains(scalar)
    return isText && !command ? .insert(characters) : .menu(.passThrough)
}

/// The part a row plays when a menu is filtered.
public enum MenuRowRole: Sendable, Equatable { case item, header, separator }

/// The rows of a menu whose label contains `query` (surrounding spaces ignored; an
/// empty query keeps every row). The match is `comboFilter`'s. The grouping survives:
/// a header stays while an item under it matches, and a separator stays only between
/// two groups that are still shown. A separator ends the group of the header above it.
public func menuFilter<Row>(_ rows: [Row], query: String,
                            role: (Row) -> MenuRowRole, label: (Row) -> String) -> [Row] {
    let query = query.trimmingCharacters(in: .whitespaces)
    guard !query.isEmpty else { return rows }
    var shown: [Row] = []
    var separator: Row?
    var header: Row?
    for row in rows {
        switch role(row) {
        case .separator:
            separator = shown.isEmpty ? nil : row
            header = nil
        case .header:
            header = row
        case .item:
            guard label(row).localizedStandardContains(query) else { continue }
            shown += [separator, header].compactMap { $0 } + [row]
            separator = nil
            header = nil
        }
    }
    return shown
}
