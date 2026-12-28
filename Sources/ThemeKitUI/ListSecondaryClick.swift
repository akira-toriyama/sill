// ThemeKitUI — the standalone list's SECONDARY-CLICK seam
// (`ThemedListView.onSecondaryClick(_:)`).
//
// SwiftUI has no secondary-click gesture on macOS: `onTapGesture` and
// `SpatialTapGesture` take the primary button only, and `.contextMenu` opens a
// NATIVE `NSMenu`, not a themed one. AppKit has two ways to learn of the click,
// and neither names the row on both macOS 26 and macOS 27. The list has both:
//
//   * A local `NSEvent` monitor for right mouse-downs (the same plumbing
//     `ThemedMenu` / `ThemedComboBox` use for their outside-click). Its target
//     is the row or section header that the rows' own hover reports. macOS 27
//     ends every hover in a hosting view when typing hides the cursor, and
//     starts none until the cursor shows again: a right-click after a typed
//     filter finds no hovered row.
//   * An `NSGestureRecognizer` on the stack of rows, attached through SwiftUI's
//     `NSGestureRecognizerRepresentable`. Its target is the row at the place of
//     the press, so it needs no hover. macOS 26 sends it no right mouse-down in
//     a window that is not key: wand's tome, facet's tree before it takes key.
//
// One press is reported once. The monitor runs first, as every local monitor
// does, and the recognizer reports only a press that the monitor did not.
// Measured on macOS 26.5 and 27.3, 2026-12-28 (projects t-v2by).
//
// No geometry, no `NSView` — the list cannot see its window, and does not need
// to. Observe-only: the event is never swallowed, so a host's own monitors (a
// shell's outside-click dismiss, say) still see it. The monitor is installed
// only while a host has attached an action AND the list is on screen. A
// `hosted` list (combo / menu) takes no SwiftUI hover and carries no
// recognizer — its host owns the mouse — so the seam is inert there.

import AppKit
import SwiftUI

@MainActor
final class ListSecondaryClick<ID: Hashable & Sendable> {
    /// The enabled row or section header under the pointer, fed by the same hover
    /// edges `ThemedListView.handleHover` reports (nil once the pointer leaves it).
    var hovered: ID?

    private var action: ((ID, CGPoint) -> Void)?
    // `nonisolated(unsafe)`: read in the nonisolated `deinit` to remove the
    // monitor (the ThemedMenu pattern); dead in the owner by then.
    nonisolated(unsafe) private var monitor: Any?
    /// The `timestamp` of the right mouse-down that the monitor reported last,
    /// so that the recognizer does not report the same press again.
    private var reportedPress: TimeInterval?

    /// A monitor is installed — true exactly while an action is bound.
    var isInstalled: Bool { monitor != nil }

    /// Bind the host's action (nil unbinds). Installs the monitor on the first
    /// action and removes it on nil, so a list without the seam pays nothing.
    func bind(_ action: ((ID, CGPoint) -> Void)?) {
        self.action = action
        if action != nil, monitor == nil {
            monitor = NSEvent.addLocalMonitorForEvents(matching: .rightMouseDown) { [weak self] ev in
                let screen = ev.window.map { $0.convertPoint(toScreen: ev.locationInWindow) }
                    ?? NSEvent.mouseLocation
                if self?.fire(at: screen) == true { self?.reportedPress = ev.timestamp }
                return ev                                   // observe only — never swallow
            }
        } else if action == nil, let m = monitor {
            NSEvent.removeMonitor(m)
            monitor = nil
        }
    }

    /// Report a secondary click at `screenPoint` (AppKit global coordinates) on
    /// the hovered row. Returns whether a row was under the pointer and an action
    /// was bound — a click on empty list space, or with no seam, reports nothing.
    @discardableResult
    func fire(at screenPoint: CGPoint) -> Bool {
        guard let id = hovered, let action else { return false }
        action(id, screenPoint)
        return true
    }

    /// Report the right mouse-down that the recognizer took on row `id`, unless
    /// the monitor has reported that press from the hover.
    func press(_ id: ID, _ press: SecondaryPress.Press) {
        guard press.timestamp != reportedPress, let action else { return }
        action(id, press.screenPoint)
    }

    deinit { removeMonitorSafely(monitor) }
}

/// Recognizes a right mouse-down, and nothing else: the left button stays with
/// the rows' tap and the list's drag.
final class SecondaryPressRecognizer: NSGestureRecognizer {
    private(set) var press = SecondaryPress.Press(screenPoint: .zero, timestamp: 0)

    private var pressInWindow = CGPoint.zero

    override func rightMouseDown(with event: NSEvent) {
        let point = event.window.map { $0.convertPoint(toScreen: event.locationInWindow) }
            ?? NSEvent.mouseLocation
        press = SecondaryPress.Press(screenPoint: point, timestamp: event.timestamp)
        pressInWindow = event.locationInWindow
        state = .recognized
    }

    /// Where the press landed: what SwiftUI's converter asks for. The base class
    /// answers with the origin of the view (measured on macOS 27.3).
    override func location(in view: NSView?) -> NSPoint {
        view?.convert(pressInWindow, from: nil) ?? pressInWindow
    }
}

/// A right mouse-down on the view it is attached to: `action(press, location)`,
/// with `location` in that view's own coordinates.
///
/// `action` nil turns the recognizer off, and the gesture stays attached. The
/// list has one modifier chain with and without the seam, so a host that attaches
/// the seam later does not make SwiftUI rebuild its rows (the reason
/// `RowPointer` gives for its own branch-free body).
struct SecondaryPress: NSGestureRecognizerRepresentable {
    struct Press {
        /// Where the press landed, in AppKit global screen coordinates.
        var screenPoint: CGPoint
        /// The event's `timestamp`: what tells one press from the next.
        var timestamp: TimeInterval
    }

    let action: ((Press, CGPoint) -> Void)?

    func makeNSGestureRecognizer(context: Context) -> SecondaryPressRecognizer {
        let recognizer = SecondaryPressRecognizer()
        recognizer.isEnabled = action != nil
        return recognizer
    }

    func updateNSGestureRecognizer(_ recognizer: SecondaryPressRecognizer, context: Context) {
        recognizer.isEnabled = action != nil
    }

    func handleNSGestureRecognizerAction(_ recognizer: SecondaryPressRecognizer, context: Context) {
        guard recognizer.state == .ended else { return }
        action?(recognizer.press, context.converter.localLocation)
    }
}
