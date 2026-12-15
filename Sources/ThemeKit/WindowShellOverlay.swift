// ThemeKit — the window shell's OVERLAY shape (t-srfy). An overlay is a shell that
// only SHOWS: it floats at a level above other windows, lets every click fall
// through to whatever is beneath it, never takes key, never activates its app and
// stays up while its app is inactive. Every app in the family hand-built the same
// window for it — facet's hover preview, DnD prediction veil and line-pets window,
// perch's hint canvases, halo's focus ring, wand's cast trail and bursts — and they
// differ only in level, Spaces and shadow. This file names that shape once:
//
//   * `WindowShellSpec.overlay(level:collectionBehavior:hasShadow:)` — the spec;
//   * `overlayLocalRect(_:in:)` — global screen rect → the overlay content's own
//     top-left space (the math every overlay that draws at screen positions needs);
//   * `ChildOverlayGlue` — rides an overlay on a parent window `outset` larger
//     than it, following its moves and resizes (facet's pets on the tree panel).
//
// The SwiftUI host that most overlays want is `OverlayShell` in ThemeKitUI. The
// property-by-property reasoning is docs/window-shell.md "The overlay shape".

import AppKit

// MARK: - The overlay spec

public extension WindowShellSpec {

    /// The Spaces an overlay joins unless the caller says otherwise: every Space,
    /// fixed in place through Mission Control, beside full-screen apps, and out of
    /// the ⌘-backtick window cycle, which an overlay can never be the target of.
    nonisolated static let overlayCollectionBehavior: NSWindow.CollectionBehavior =
        [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]

    /// A click-through overlay: borderless, `.nonactivatingPanel`, never key,
    /// `ignoresMouseEvents`, clear and non-opaque, and NOT hidden while its app is
    /// inactive (an `.accessory` app is never active, so the `NSPanel` default would
    /// keep the overlay off screen for good).
    ///
    /// - Parameters:
    ///   - level: where it floats. `.statusBar` (the default) sits over ordinary
    ///     windows and the menu bar; a host panel that must stay operable on top
    ///     raises itself above it (facet's tree panel).
    ///   - collectionBehavior: which Spaces it lives on. The default joins every
    ///     Space; a ring that should slide away with its desktop drops
    ///     `.canJoinAllSpaces` (halo).
    ///   - hasShadow: a window shadow traced from the content's alpha — for a
    ///     floating card (facet's hover preview). Off for a veil or a full-screen
    ///     canvas, where a shadow would outline the whole screen.
    static func overlay(level: NSWindow.Level = .statusBar,
                        collectionBehavior: NSWindow.CollectionBehavior = overlayCollectionBehavior,
                        hasShadow: Bool = false) -> WindowShellSpec {
        WindowShellSpec(keyMode: .never,
                        chrome: .borderless,
                        nonactivating: true,
                        level: level,
                        collectionBehavior: collectionBehavior,
                        clickThrough: true,
                        hasShadow: hasShadow,
                        isOpaque: false,
                        backgroundColor: .clear)
    }
}

// MARK: - Screen space → overlay content space

/// `rect`, given in AppKit's global screen space (origin at the bottom-left of the
/// primary display, +y up), re-expressed in the CONTENT space of an overlay whose
/// window frame is `overlayFrame`: origin at the overlay's top-left, +y down — the
/// space a hosted SwiftUI view draws in. Size is unchanged. Pure, so the flip is
/// unit-tested without a window.
///
/// The overlay's own frame is the reference, not a screen, so the same call serves
/// a card beside a row and a veil spanning every display (`screenUnionFrame()`).
public func overlayLocalRect(_ rect: CGRect, in overlayFrame: CGRect) -> CGRect {
    CGRect(x: rect.minX - overlayFrame.minX,
           y: overlayFrame.maxY - rect.maxY,
           width: rect.width,
           height: rect.height)
}

// MARK: - A child overlay that rides its parent

/// Rides an overlay window on a PARENT window as a child, `outset` points larger
/// than the parent on every side, so the overlay can draw ON and PAST the parent's
/// edge (sprites straddling a border) where the parent's own clipped content view
/// cannot.
///
/// `attach` copies the parent's `level` and Spaces onto the child (its
/// `collectionBehavior`, kept out of the window cycle — `childBehavior(of:)`), adds
/// it with `addChildWindow(_:ordered: .above)` (so it moves, orders and changes
/// Spaces with the parent) and keeps its frame at `parent.frame` grown by `outset`
/// on every parent move and resize — the per-tick resize included, so the overlay
/// never lags a live resize. The parent's own show / hide carries the child; do not
/// order an attached child in or out yourself.
///
/// Retain the glue for as long as the overlay rides; `detach()` (or attaching
/// elsewhere) removes the child and stops following. A level or collection-behavior
/// change on the parent posts no notification: call `sync()` after one.
@MainActor
public final class ChildOverlayGlue {
    // `nonisolated(unsafe)`: read in the nonisolated `deinit` to remove the
    // observers; dead in the owner by then (the `ScreenReconfigGlue` pattern).
    nonisolated(unsafe) private var tokens: [any NSObjectProtocol] = []
    private weak var child: NSWindow?
    private weak var parent: NSWindow?

    /// How far the child extends past the parent on every side, in points.
    public private(set) var outset: CGFloat = 0

    public init() {}

    /// Ride `child` on `parent`, `outset` points larger on every side. Replaces any
    /// previous attachment of this glue.
    public func attach(_ child: NSWindow, to parent: NSWindow, outset: CGFloat = 0) {
        detach()
        self.child = child
        self.parent = parent
        self.outset = outset
        sync()
        parent.addChildWindow(child, ordered: .above)
        let center = NotificationCenter.default
        for name in [NSWindow.didResizeNotification, NSWindow.didMoveNotification] {
            // queue nil: the block runs synchronously where AppKit posts — on the
            // main thread, inside the parent's own frame change, so the child is
            // already in place when that change draws.
            tokens.append(center.addObserver(forName: name, object: parent, queue: nil) { [weak self] _ in
                MainActor.assumeIsolated { self?.sync() }
            })
        }
    }

    /// Re-apply the parent's level, Spaces and grown frame to the child now. Runs by
    /// itself on every parent move / resize.
    public func sync() {
        guard let child, let parent else { return }
        if child.level != parent.level { child.level = parent.level }
        let behavior = Self.childBehavior(of: parent.collectionBehavior)
        if child.collectionBehavior != behavior { child.collectionBehavior = behavior }
        let frame = parent.frame.insetBy(dx: -outset, dy: -outset)
        if child.frame != frame { child.setFrame(frame, display: false) }
    }

    /// The child's collection behavior for a parent's: the parent's Spaces and
    /// Mission Control behavior, but never in the window cycle — an overlay can
    /// never be the target of ⌘-backtick, and `addChildWindow` itself adds
    /// `.ignoresCycle` to a child (measured on macOS 26, CI). The two cycle flags
    /// are exclusive, so the parent's `.participatesInCycle` gives way.
    nonisolated static func childBehavior(of parent: NSWindow.CollectionBehavior)
        -> NSWindow.CollectionBehavior {
        var behavior = parent
        behavior.remove(.participatesInCycle)
        behavior.insert(.ignoresCycle)
        return behavior
    }

    /// Stop following and remove the child from its parent. Idempotent.
    public func detach() {
        for token in tokens { NotificationCenter.default.removeObserver(token) }
        tokens = []
        if let child, let parent { parent.removeChildWindow(child) }
        child = nil
        parent = nil
    }

    deinit { for token in tokens { NotificationCenter.default.removeObserver(token) } }
}
