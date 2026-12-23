// ThemeKitUI — OverlayShell: a click-through overlay window with SwiftUI content
// (t-srfy). The window is ThemeKit's overlay shell (`WindowShellSpec.overlay` —
// floor 2, the shell only); everything it shows is the hosted SwiftUI view. It
// owns the handful of lines every overlay repeated around that window, plus the
// traps they hide:
//
//   * the hosting view takes its size FROM the window (`sizingOptions = []`) — by
//     default an `NSHostingView` constrains its window to the content's ideal
//     size, which fights a caller that sets the overlay's frame from geometry
//     (a preview beside a row, a veil over a screen);
//   * no safe-area inset (`safeAreaRegions = []`), so content space is exactly the
//     window's — an overlay drawing at screen positions must not be pushed down
//     past a menu bar or a camera housing. Pair with `overlayLocalRect(_:in:)`;
//   * `orderFrontRegardless`, never `makeKey`/`orderFront`: shows while its app is
//     inactive (always, for an `.accessory` app) without activating it;
//   * the shadow, when on, is re-traced whenever the frame or content changes —
//     a borderless window caches its silhouette;
//   * line-pets in it stop walking while the window cannot be seen (`OverlaySight`).
//
// Free-standing overlays place themselves with `show(at:)`. One that rides a
// parent window instead goes through ThemeKit's `ChildOverlayGlue` with `panel`.

import AppKit
import SwiftUI
import ThemeKit

@MainActor
public final class OverlayShell<Content: View> {

    /// The overlay window — ThemeKit's `ShellPanel`, built from
    /// `WindowShellSpec.overlay`. Exposed for `ChildOverlayGlue`, a fade
    /// (`ShellFade`) or the window number; the overlay properties are not meant to
    /// be changed on it.
    public let panel: ShellPanel
    private let host: NSHostingView<OverlayContent<Content>>

    /// - Parameters mirror `WindowShellSpec.overlay(level:collectionBehavior:hasShadow:)`.
    public init(level: NSWindow.Level = .statusBar,
                collectionBehavior: NSWindow.CollectionBehavior = WindowShellSpec.overlayCollectionBehavior,
                hasShadow: Bool = false,
                rootView: Content) {
        panel = makeWindowShell(.overlay(level: level,
                                         collectionBehavior: collectionBehavior,
                                         hasShadow: hasShadow))
        host = NSHostingView(rootView: OverlayContent(content: rootView, sight: OverlaySight(of: panel)))
        host.sizingOptions = []
        host.safeAreaRegions = []
        panel.contentView = host
    }

    /// The hosted SwiftUI view. Setting it re-renders the overlay in place (and
    /// re-traces a shadow when the overlay is on screen).
    public var rootView: Content {
        get { host.rootView.content }
        set {
            host.rootView.content = newValue
            if panel.isVisible { retraceShadow() }
        }
    }

    /// Whether the overlay is on screen.
    public var isVisible: Bool { panel.isVisible }

    /// Place the overlay at `frame` — AppKit global screen space, bottom-left
    /// origin — and order it in front of its level without activating the app or
    /// taking key. Call again to move it; content updates go through `rootView`.
    public func show(at frame: CGRect) {
        panel.setFrame(frame, display: true)
        panel.orderFrontRegardless()
        retraceShadow()
    }

    /// Order the overlay out. A no-op when it is not on screen.
    public func hide() {
        guard panel.isVisible else { return }
        panel.orderOut(nil)
    }

    private func retraceShadow() {
        guard panel.hasShadow else { return }
        host.layoutSubtreeIfNeeded()
        panel.invalidateShadow()
    }
}
