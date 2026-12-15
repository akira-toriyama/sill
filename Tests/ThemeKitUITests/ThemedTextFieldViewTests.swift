// ThemeKitUI / ThemedTextFieldView bridge tests — the T1 controlled surface
// (sill deferred #17 completed): a controlled `Binding<String>`, the key-callback
// pass-through (onReturn/onEscape/onMoveUp/onMoveDown), and programmatic focus
// via a `Binding<Bool>`. The bridge is exercised through its Context-free seams
// (`makeField()` / `apply(to:)`) so no NSViewRepresentable.Context is needed;
// real-focus tests reuse the deterministic key-window + pump() recipe from
// ThemedTextFieldTests (main queue is FIFO — an expectation enqueued after the
// async focus reconcile proves it ran).

import XCTest
import AppKit
import SwiftUI
import Palette
import PaletteKit
import ThemeKit
@testable import ThemeKitUI

@MainActor
final class ThemedTextFieldViewTests: XCTestCase {

    private func palette() -> ResolvedPalette { resolve(.terminal) }

    private func pump() {
        let e = expectation(description: "focus reconcile")
        DispatchQueue.main.async { e.fulfill() }
        wait(for: [e], timeout: 2.0)
    }

    private func hostInKeyWindow(_ f: ThemedTextField) -> NSWindow {
        _ = NSApplication.shared
        f.frame = NSRect(x: 20, y: 20, width: 260, height: 40)
        let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 80),
                           styleMask: [.titled], backing: .buffered, defer: false)
        win.contentView?.addSubview(f)
        win.makeKeyAndOrderFront(nil)
        f.layoutSubtreeIfNeeded()
        return win
    }

    /// Field-side edits flow INTO the binding: a user keystroke (simulated via
    /// the notifying setText, the same path controlTextDidChange drives) lands
    /// in the bound model, and the optional onChange observer sees it too.
    func testControlledTypingUpdatesBinding() {
        var model = "ker"
        var observed: [String] = []
        let v = ThemedTextFieldView(palette: palette(),
                                    text: Binding(get: { model }, set: { model = $0 }),
                                    onChange: { observed.append($0) })
        let f = v.makeField()

        XCTAssertEqual(f.stringValue, "ker", "binding seeds the field")
        f.setText("kern", notifying: true)      // = a keystroke's onChange path
        XCTAssertEqual(model, "kern", "typing pushes field → binding")
        XCTAssertEqual(observed, ["kern"], "onChange observer sees the edit")
    }

    /// Model-side changes flow INTO the field while it is NOT focused —
    /// silently (no onChange echo, no binding re-entry).
    func testControlledModelPushWhenUnfocused() {
        var model = "a"
        var echoed = false
        let v = ThemedTextFieldView(palette: palette(),
                                    text: Binding(get: { model }, set: { model = $0 }),
                                    onChange: { _ in echoed = true })
        let f = v.makeField()

        model = "reset"
        v.apply(to: f)
        XCTAssertEqual(f.stringValue, "reset", "unfocused: model pushes into the field")
        XCTAssertFalse(echoed, "the model push must not echo onChange")
    }

    /// The seed-once protection SURVIVES in controlled mode: while the field is
    /// first responder (live typing), apply() must NOT clobber the field text
    /// with a stale model value.
    func testControlledModelPushSkippedWhileFocused() {
        var model = "typing"
        let v = ThemedTextFieldView(palette: palette(),
                                    text: Binding(get: { model }, set: { model = $0 }))
        let f = v.makeField()
        let win = hostInKeyWindow(f)
        win.makeFirstResponder(nil); pump()

        XCTAssertTrue(f.focus()); pump()
        XCTAssertTrue(f.isFirstResponderNow)

        model = "stale-model"
        v.apply(to: f)
        XCTAssertEqual(f.stringValue, "typing",
                       "focused: live typing must not be clobbered by the model")
    }

    /// The pre-existing uncontrolled init keeps its seed-once contract:
    /// apply() with a different `text` does NOT re-push it.
    func testUncontrolledStaysSeedOnce() {
        var v = ThemedTextFieldView(palette: palette(), text: "seed")
        let f = v.makeField()
        XCTAssertEqual(f.stringValue, "seed")

        v.text = "later"
        v.apply(to: f)
        XCTAssertEqual(f.stringValue, "seed", "uncontrolled text is seeded once, never re-pushed")
    }

    /// The trailing clear affordance (default onTrailingTap = clearText) empties
    /// the bound model too — the Esc-clear / clear-× search path.
    func testTrailingClearEmptiesBinding() {
        var model = "kernel"
        let v = ThemedTextFieldView(palette: palette(),
                                    text: Binding(get: { model }, set: { model = $0 }))
        let f = v.makeField()

        f.onTrailingTap?()
        XCTAssertEqual(f.stringValue, "")
        XCTAssertEqual(model, "", #"clear-× must land "" in the binding"#)
    }

    // MARK: - Key callbacks (onReturn / onEscape / ↑↓)

    /// All four key callbacks pass through to the AppKit field's seams with
    /// their handled-Bool contract intact.
    func testKeyCallbacksPassThrough() {
        var model = ""
        var fired: [String] = []
        let v = ThemedTextFieldView(palette: palette(),
                                    text: Binding(get: { model }, set: { model = $0 }),
                                    onReturn: { fired.append("return"); return true },
                                    onEscape: { fired.append("escape"); return true },
                                    onMoveUp: { fired.append("up"); return false },
                                    onMoveDown: { fired.append("down"); return true })
        let f = v.makeField()

        XCTAssertEqual(f.onReturn?(), true)
        XCTAssertEqual(f.onEscape?(), true)
        XCTAssertEqual(f.onMoveUp?(), false, "the handled-Bool is forwarded verbatim")
        XCTAssertEqual(f.onMoveDown?(), true)
        XCTAssertEqual(fired, ["return", "escape", "up", "down"])
    }

    /// A bridge without key callbacks leaves the field's seams nil, so arrows
    /// fall through to the field editor exactly as before (byte-identical
    /// default — the `?? false` path in doCommandBy).
    func testKeyCallbacksDefaultNil() {
        var model = ""
        let v = ThemedTextFieldView(palette: palette(),
                                    text: Binding(get: { model }, set: { model = $0 }))
        let f = v.makeField()
        XCTAssertNil(f.onReturn)
        XCTAssertNil(f.onEscape)
        XCTAssertNil(f.onMoveUp)
        XCTAssertNil(f.onMoveDown)
    }

    // MARK: - Programmatic focus (Binding<Bool>)

    /// focused=true grabs first responder on apply; flipping it false releases.
    func testFocusBindingGrabsAndReleases() {
        var model = ""
        var focus = false
        let v = ThemedTextFieldView(palette: palette(),
                                    text: Binding(get: { model }, set: { model = $0 }),
                                    focused: Binding(get: { focus }, set: { focus = $0 }))
        let f = v.makeField()
        let win = hostInKeyWindow(f)
        win.makeFirstResponder(nil); pump()
        XCTAssertFalse(f.isFirstResponderNow)

        focus = true
        v.apply(to: f); pump()
        XCTAssertTrue(f.isFirstResponderNow, "focused=true grabs first responder")

        focus = false
        v.apply(to: f); pump()
        XCTAssertFalse(f.isFirstResponderNow, "focused=false releases first responder")
    }

    /// User-driven focus flows BACK into the binding (via onFocusChange), so a
    /// host reading `focused` stays truthful.
    func testFocusBindingReflectsUserFocus() {
        var model = ""
        var focus = false
        let v = ThemedTextFieldView(palette: palette(),
                                    text: Binding(get: { model }, set: { model = $0 }),
                                    focused: Binding(get: { focus }, set: { focus = $0 }))
        let f = v.makeField()
        let win = hostInKeyWindow(f)
        win.makeFirstResponder(nil); pump()

        XCTAssertTrue(f.focus()); pump()           // a "user" focus, not the binding
        XCTAssertTrue(focus, "field focus reflects back into the binding")

        win.makeFirstResponder(nil); pump()
        XCTAssertFalse(focus, "resigning reflects back too")
    }

    // MARK: - The imperative handle (t-gdf2)

    private func editor(_ win: NSWindow) -> NSTextView? { win.firstResponder as? NSTextView }

    /// Start an IME conversion the way an input method does: marked text in the
    /// field editor (no committed text yet).
    private func compose(_ marked: String, in win: NSWindow) {
        editor(win)?.setMarkedText(marked,
                                   selectedRange: NSRange(location: (marked as NSString).length, length: 0),
                                   replacementRange: NSRange(location: NSNotFound, length: 0))
    }

    /// Before the view makes its field the handle is inert; making the field
    /// attaches it.
    func testHandleAttachesWhenTheFieldIsMade() {
        let h = ThemedTextFieldHandle()
        XCTAssertFalse(h.isAttached)
        XCTAssertFalse(h.setText("x", notifying: false), "no field yet: refused")
        XCTAssertFalse(h.focus(), "no field yet: refused")

        var model = "seed"
        let f = ThemedTextFieldView(palette: palette(),
                                    text: Binding(get: { model }, set: { model = $0 }))
            .handle(h).makeField()
        XCTAssertTrue(h.isAttached)
        XCTAssertEqual(f.stringValue, "seed")
    }

    /// The point of the handle: replace the text WHILE the field is focused —
    /// what the binding deliberately never does — keeping focus, silently.
    func testHandleSetTextWhileFocusedReplacesText() {
        var model = "typing"
        var echoes = 0
        let h = ThemedTextFieldHandle()
        let f = ThemedTextFieldView(palette: palette(),
                                    text: Binding(get: { model }, set: { model = $0 }),
                                    onChange: { _ in echoes += 1 })
            .handle(h).makeField()
        let win = hostInKeyWindow(f)
        XCTAssertTrue(h.focus()); pump()
        XCTAssertTrue(h.isFocused)

        XCTAssertTrue(h.setText("", notifying: false))
        XCTAssertEqual(f.stringValue, "")
        XCTAssertEqual(editor(win)?.string, "", "the live field editor shows the new text")
        XCTAssertTrue(h.isFocused, "replacing the text keeps the edit session")
        XCTAssertEqual(echoes, 0, "notifying: false is silent")
        XCTAssertEqual(model, "typing", "silent: the host owns its model")
    }

    /// `notifying: true` routes the new text through onChange into the binding,
    /// exactly like a keystroke.
    func testHandleSetTextNotifyingReachesTheBinding() {
        var model = "a"
        let h = ThemedTextFieldHandle()
        let f = ThemedTextFieldView(palette: palette(),
                                    text: Binding(get: { model }, set: { model = $0 }))
            .handle(h).makeField()
        _ = hostInKeyWindow(f)
        XCTAssertTrue(h.focus()); pump()
        XCTAssertTrue(h.setText("@dev or @web", notifying: true))
        XCTAssertEqual(model, "@dev or @web")
    }

    /// IME (floor 1): while a conversion is in progress the handle refuses to
    /// replace the text — the marked text and the conversion survive intact.
    func testHandleSetTextRefusedWhileComposing() {
        var model = ""
        var echoes: [String] = []
        let h = ThemedTextFieldHandle()
        let f = ThemedTextFieldView(palette: palette(),
                                    text: Binding(get: { model }, set: { model = $0 }),
                                    onChange: { echoes.append($0) })
            .handle(h).makeField()
        let win = hostInKeyWindow(f)
        XCTAssertTrue(h.focus()); pump()
        compose("かな", in: win)
        XCTAssertTrue(h.isComposing, "the field editor holds marked text")
        echoes.removeAll()

        XCTAssertFalse(h.setText("replaced", notifying: true), "refused mid-conversion")
        XCTAssertTrue(h.isComposing, "the conversion is still in progress")
        XCTAssertEqual(editor(win)?.string, "かな", "the marked text is untouched")
        XCTAssertEqual(editor(win)?.markedRange(), NSRange(location: 0, length: 2))
        XCTAssertTrue(echoes.isEmpty, "nothing reached onChange")
    }

    /// Begin editing with the whole value selected — the rename prefill.
    func testHandleFocusSelectingAll() {
        var model = "office"
        let h = ThemedTextFieldHandle()
        let f = ThemedTextFieldView(palette: palette(),
                                    text: Binding(get: { model }, set: { model = $0 }))
            .handle(h).makeField()
        let win = hostInKeyWindow(f)
        win.makeFirstResponder(nil); pump()

        XCTAssertTrue(h.focus(selectingAll: true)); pump()
        XCTAssertTrue(h.isFocused)
        XCTAssertEqual(editor(win)?.selectedRange(), NSRange(location: 0, length: 6))
    }

    /// On a field that is ALREADY editing, focusing again just (re)selects: no
    /// edit-session restart, so no `onEndEditing` the user never caused.
    func testHandleFocusSelectingAllWhileFocusedDoesNotRestartEditing() {
        var model = "office"
        let h = ThemedTextFieldHandle()
        let f = ThemedTextFieldView(palette: palette(),
                                    text: Binding(get: { model }, set: { model = $0 }))
            .handle(h).makeField()
        var ended = 0
        f.onEndEditing = { _ in ended += 1 }
        let win = hostInKeyWindow(f)
        XCTAssertTrue(h.focus()); pump()
        editor(win)?.setSelectedRange(NSRange(location: 6, length: 0))   // caret at the end
        ended = 0

        XCTAssertTrue(h.setText("renamed", notifying: false))
        XCTAssertTrue(h.focus(selectingAll: true)); pump()
        XCTAssertEqual(editor(win)?.selectedRange(), NSRange(location: 0, length: 7))
        XCTAssertEqual(ended, 0, "re-focusing a focused field must not end the edit session")
        XCTAssertTrue(h.isFocused)
    }

    /// IME (floor 1): a select-all request mid-conversion leaves the marked
    /// text and its range alone.
    func testHandleFocusKeepsMarkedTextWhileComposing() {
        var model = ""
        let h = ThemedTextFieldHandle()
        let f = ThemedTextFieldView(palette: palette(),
                                    text: Binding(get: { model }, set: { model = $0 }))
            .handle(h).makeField()
        let win = hostInKeyWindow(f)
        XCTAssertTrue(h.focus()); pump()
        compose("にほん", in: win)

        XCTAssertTrue(h.focus(selectingAll: true), "still focused")
        XCTAssertTrue(h.isComposing)
        XCTAssertEqual(editor(win)?.markedRange(), NSRange(location: 0, length: 3))
        XCTAssertEqual(editor(win)?.selectedRange(), NSRange(location: 3, length: 0),
                       "the caret stays where the conversion put it")
    }
}
