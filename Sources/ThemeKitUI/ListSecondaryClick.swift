// ThemeKitUI — the standalone list's SECONDARY-CLICK seam
// (`ThemedListView.onSecondaryClick(_:)`).
//
// SwiftUI has no secondary-click gesture on macOS: `onTapGesture` and
// `SpatialTapGesture` take the primary button only, and `.contextMenu` opens a
// NATIVE `NSMenu`, not a themed one. So the list watches right mouse-downs with a
// local `NSEvent` monitor (the same plumbing `ThemedMenu` / `ThemedComboBox` use
// for their outside-click) and resolves the TARGET from the rows' own hover: the
// row or section header the pointer is over is exactly the one the standalone
// rows already report through `onHover`. No geometry, no `NSView` — the list
// cannot see its window, and does not need to.
//
// Observe-only: the event is never swallowed, so a host's own monitors (a shell's
// outside-click dismiss, say) still see it. Installed only while a host has
// attached an action AND the list is on screen. A `hosted` list (combo / menu)
// takes no SwiftUI hover — its host owns the mouse — so the seam is inert there.

import AppKit

@MainActor
final class ListSecondaryClick<ID: Hashable & Sendable> {
    /// The enabled row or section header under the pointer, fed by the same hover
    /// edges `ThemedListView.handleHover` reports (nil once the pointer leaves it).
    var hovered: ID?

    private var action: ((ID, CGPoint) -> Void)?
    // `nonisolated(unsafe)`: read in the nonisolated `deinit` to remove the
    // monitor (the ThemedMenu pattern); dead in the owner by then.
    nonisolated(unsafe) private var monitor: Any?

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
                self?.fire(at: screen)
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

    deinit { removeMonitorSafely(monitor) }
}
