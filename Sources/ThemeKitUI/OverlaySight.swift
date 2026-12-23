import AppKit
import SwiftUI

/// Whether the window of an `OverlayShell` can be seen, as AppKit last said.
///
/// SwiftUI does not stop a `TimelineView(.animation)` whose window is ordered out
/// or covered: it goes on drawing 60 frames a second (macOS 26 VM, 2026-12-23).
/// `StillableCanvas` reads this through the environment and pauses its clock.
///
/// The occlusion state, not `show(at:)` and `hide()`: a panel that rides a parent
/// (`ChildOverlayGlue`) leaves the screen with the parent, and nobody calls the
/// shell. True until the first notification, so that a process that delivers none
/// draws as before.
@MainActor @Observable
final class OverlaySight: NSObject {
    private(set) var isSeen = true

    init(of window: NSWindow) {
        super.init()
        NotificationCenter.default.addObserver(
            self, selector: #selector(occlusionChanged),
            name: NSWindow.didChangeOcclusionStateNotification, object: window)
    }

    @objc private func occlusionChanged(_ note: Notification) {
        guard let window = note.object as? NSWindow else { return }
        let seen = window.occlusionState.contains(.visible)
        if seen != isSeen { isSeen = seen }
    }
}

/// What an `OverlayShell` hosts: the caller's content, told whether it is seen.
struct OverlayContent<Content: View>: View {
    var content: Content
    let sight: OverlaySight

    var body: some View { content.environment(\.isOverlaySeen, sight.isSeen) }
}

private struct IsOverlaySeenKey: EnvironmentKey {
    static let defaultValue = true
}

extension EnvironmentValues {
    /// False while the `OverlayShell` around this view is off screen or wholly
    /// covered. True outside an `OverlayShell`.
    var isOverlaySeen: Bool {
        get { self[IsOverlaySeenKey.self] }
        set { self[IsOverlaySeenKey.self] = newValue }
    }
}
