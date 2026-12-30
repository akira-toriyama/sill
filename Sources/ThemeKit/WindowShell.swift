// ThemeKit — public window-shell factory. The ONE parameterized AppKit "window
// shell" the family's five apps share (facet · wand · perch · glance · halo): a
// long-lived `NSPanel` whose key behavior, chrome, level, collection behavior and
// click-through are all knobs, plus the helpers a floating shell needs (fade,
// auto-size, screen-union, Esc / outside-click dismiss). The content is ALWAYS a
// SwiftUI view hosted through `NSHostingView` — this layer owns only the window
// SHELL (the AppKit floor policy's permitted "窓の殻"), never the contents.
//
// SEPARATE from the INTERNAL transient-popup machinery in ThemeKitUI's
// `PopupPanel.swift` (`themedPopupPanel` / `placePopup` / `PopupFade` — it moved up
// with the tooltip / combo / menu at the #17b M5 retire): a transient popup is
// `.popUpMenu`-level, never-key, and lives for one hover/open; a shell is
// long-lived and can take key on demand. The two share the fade (`PopupFade` runs
// `ShellFade`) and the tiny `removeMonitorSafely` idea (each module keeps its own
// internal copy — ThemeKit's lives in `Shared.swift`).
//
// Why a factory, not a controller: the existing transient widgets each COMPOSE the
// helpers their own way (tooltip ≠ combo ≠ menu), and the five apps' shells differ
// just as much (a click-through overlay ≠ a key-taking launcher ≠ a titled popover).
// So the shell ships as a factory + composable helpers, with no controller above
// them. One shape has a name of its own, the click-through OVERLAY of facet, perch,
// wand and halo: its spec, screen→content math and child glue are
// `WindowShellOverlay.swift`, its SwiftUI host ThemeKitUI's `OverlayShell`
// (docs/window-shell.md).

import AppKit
import QuartzCore
import Motion

// MARK: - WindowShellSpec (the knobs)

/// The full configuration of a window shell — a value type the caller fills and
/// hands to `makeWindowShell`. Every field maps to one AppKit window property the
/// apps' chrome inventory (2026-06-29) showed they each need differently.
@MainActor
public struct WindowShellSpec {

    /// Whether — and when — the shell may become the key window.
    /// - `never`: `canBecomeKey == false` (the transient-popup discipline; a row
    ///   click must not resign the host's first responder). The default.
    /// - `onDemand`: key only when a subview actually needs it (a text field /
    ///   field editor), via `becomesKeyOnlyIfNeeded`. facet's tree panel (which
    ///   gates it further by switching `ShellPanel.keyMode` between `.never` and
    ///   `.onDemand` at run time) + IME editing inside an otherwise-passive overlay.
    /// - `always`: a normal key-capable panel (an editable launcher window).
    public enum KeyMode { case never, onDemand, always }

    /// The window's frame chrome — its `styleMask` base, before `nonactivating`.
    /// glance is the app with a title bar: its panel is `.titled`, and
    /// `.borderless` under `--hud`.
    public enum Chrome {
        /// No title bar (overlays, popovers, launchers). The transient default.
        case borderless
        /// A titled window, optionally user-`resizable` and `closable`.
        case titled(resizable: Bool, closable: Bool)
        /// A translucent system HUD panel (`.hudWindow`).
        case hud
    }

    public var keyMode: KeyMode
    public var chrome: Chrome
    /// `.nonactivatingPanel` — the shell floats in front WITHOUT activating the app
    /// or stealing focus. True for every overlay/popup; turn off only for a window
    /// meant to come fully forward.
    public var nonactivating: Bool
    public var level: NSWindow.Level
    public var collectionBehavior: NSWindow.CollectionBehavior
    /// `ignoresMouseEvents` — a pure pass-through window: every click lands on
    /// whatever is beneath. The whole overlay shape around it is `.overlay(…)`.
    public var clickThrough: Bool
    public var hasShadow: Bool
    public var isOpaque: Bool
    public var backgroundColor: NSColor
    /// `hidesOnDeactivate` — order the shell out while its app is inactive, and
    /// back in when the app returns (AppKit does both). Default `false`: a shell
    /// is long-lived and persists across deactivation. Turn it on for a shell
    /// that only makes sense while its app is in front — an edit popover the app
    /// activated itself to take key + IME, which would otherwise float, dead,
    /// over whatever app the user switched to (the `NSPanel` default the shell
    /// overrides). A settable property, not an `init` label: the API differ reads
    /// a changed label set as the old initialiser being removed.
    public var hidesOnDeactivate: Bool = false
    /// `.resizable` on top of the chrome: the user drags any edge or corner and
    /// AppKit runs the live resize. `.titled(resizable:)` already sets it for a
    /// titled window; this is how a `.borderless` shell gets the OS edge resize,
    /// which no other chrome gives it (facet's tree panel). A settable property,
    /// not an `init` label, for the reason `hidesOnDeactivate` gives.
    public var resizable: Bool = false

    public init(keyMode: KeyMode = .never,
                chrome: Chrome = .borderless,
                nonactivating: Bool = true,
                level: NSWindow.Level = .floating,
                collectionBehavior: NSWindow.CollectionBehavior = [.canJoinAllSpaces,
                                                                   .stationary,
                                                                   .fullScreenAuxiliary],
                clickThrough: Bool = false,
                hasShadow: Bool = true,
                isOpaque: Bool = false,
                backgroundColor: NSColor = .clear) {
        self.keyMode = keyMode
        self.chrome = chrome
        self.nonactivating = nonactivating
        self.level = level
        self.collectionBehavior = collectionBehavior
        self.clickThrough = clickThrough
        self.hasShadow = hasShadow
        self.isOpaque = isOpaque
        self.backgroundColor = backgroundColor
    }

    /// The resolved `styleMask`: the chrome's base bits, `.resizable` when
    /// `resizable`, and `.nonactivatingPanel` when `nonactivating`. A HUD requires
    /// `.titled` + `.utilityWindow`.
    public var resolvedStyleMask: NSWindow.StyleMask {
        var mask: NSWindow.StyleMask
        switch chrome {
        case .borderless:
            mask = [.borderless]
        case let .titled(resizable, closable):
            mask = [.titled]
            if resizable { mask.insert(.resizable) }
            if closable { mask.insert(.closable) }
        case .hud:
            mask = [.hudWindow, .utilityWindow, .titled, .closable]
        }
        if resizable { mask.insert(.resizable) }
        if nonactivating { mask.insert(.nonactivatingPanel) }
        return mask
    }
}

// MARK: - ShellPanel (key behavior is the knob)

/// The shell's `NSPanel`. Unlike the transient `PopupPanel` (key forbidden), a
/// shell's key eligibility is driven by its `keyMode`, so the SAME class serves a
/// never-key click-through overlay and an always-key editable launcher. `canBecomeMain`
/// stays the `NSPanel` default (false) — a shell is auxiliary; the host stays main.
@MainActor
public final class ShellPanel: NSPanel {
    /// Set by `makeWindowShell` from the spec; gates `canBecomeKey`. A host may
    /// change it at run time to let the panel take key only in some state (facet's
    /// tree panel: `.never` while passive, `.onDemand` in keyboard navigation).
    /// `becomesKeyOnlyIfNeeded` keeps what the spec set, so build such a panel
    /// with the mode it takes key in.
    public var keyMode: WindowShellSpec.KeyMode = .never
    public override var canBecomeKey: Bool { keyMode != .never }

    /// Decides what the close button does: false keeps the panel on screen. nil, or
    /// true, lets AppKit close it. `ShellDismissMonitor.onCloseButton` sets it.
    var shouldClose: (@MainActor () -> Bool)?

    /// AppKit asks the window itself when its delegate does not implement this, so
    /// the shell needs no delegate and the host keeps that slot. A host whose own
    /// delegate implements it is asked instead of the shell.
    @objc func windowShouldClose(_ sender: NSWindow) -> Bool { shouldClose?() ?? true }
}

/// Build a window shell from a spec. The returned panel has NO content — assign an
/// `NSHostingView` (SwiftUI) to `contentView` (the AppKit floor: shell here, all
/// content SwiftUI), then size + place + show it with the helpers below.
///
/// Mirrors `themedPopupPanel`'s always-on settings (`isFloatingPanel`, clear +
/// shadowed) but DIFFERS deliberately: `hidesOnDeactivate` defaults to false (a
/// shell persists across app deactivation, where a transient popup auto-hides;
/// `spec.hidesOnDeactivate` opts back in), and the
/// styleMask/level/collectionBehavior/key behavior all come from the spec.
@MainActor
public func makeWindowShell(_ spec: WindowShellSpec) -> ShellPanel {
    let p = ShellPanel(contentRect: .zero,
                       styleMask: spec.resolvedStyleMask,
                       backing: .buffered,
                       defer: false)
    p.keyMode = spec.keyMode
    p.isFloatingPanel = true
    p.becomesKeyOnlyIfNeeded = (spec.keyMode == .onDemand)
    p.hidesOnDeactivate = spec.hidesOnDeactivate   // default false: long-lived, survives deactivation
    p.level = spec.level
    p.ignoresMouseEvents = spec.clickThrough
    p.hasShadow = spec.hasShadow
    p.isOpaque = spec.isOpaque
    p.backgroundColor = spec.backgroundColor
    p.collectionBehavior = spec.collectionBehavior
    return p
}

// MARK: - Screen union

/// The bounding rect spanning a set of screen frames, in the global screen space.
/// PURE over an injected frame list so the union math is unit-testable WITHOUT real
/// hardware (a single display ⇒ just that frame; an empty list ⇒ `.zero`). The live
/// `screenUnionFrame()` feeds this `NSScreen.screens`; the hardware-only part is the
/// hotplug RE-EVALUATION (`ScreenReconfigGlue`), not this geometry.
public func unionFrame(of frames: [CGRect]) -> CGRect {
    guard let first = frames.first else { return .zero }
    return frames.dropFirst().reduce(first) { $0.union($1) }
}

/// The union of all attached displays' frames. Not a frame for a window: macOS draws a
/// window on one display only, so a scrim over the whole desktop is one shell per
/// display, each at its `NSScreen.frame` (docs/window-shell.md).
@MainActor
public func screenUnionFrame() -> CGRect {
    unionFrame(of: NSScreen.screens.map(\.frame))
}

/// Re-runs `onChange` whenever the display configuration changes (a monitor is
/// attached/detached/rearranged, resolution/arrangement edits), so an app that covers
/// every display can rebuild its shells, one per display.
@MainActor
public final class ScreenReconfigGlue {
    // `nonisolated(unsafe)`: read in the nonisolated `deinit` to remove the observer;
    // the token is dead in the owner by then, so there is no real concurrent access.
    nonisolated(unsafe) private var token: (any NSObjectProtocol)?

    public init() {}

    public func start(onChange: @escaping @MainActor () -> Void) {
        stop()
        token = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { onChange() }
            }
    }

    public func stop() {
        if let token { NotificationCenter.default.removeObserver(token) }
        token = nil
    }

    deinit { if let token { NotificationCenter.default.removeObserver(token) } }
}

/// Resize a shell to fit its content view's fitting size, pinning the TOP-LEFT so
/// growth flows down/right (a menu/popover grows from its anchored corner). Clamped
/// to `max` when given. Invalidates the borderless panel's cached silhouette shadow
/// (stale the instant a resize changes it — the #1 child-window bug, also baked into
/// `placePopup`). Call after the content's SwiftUI layout settles.
@MainActor
public func sizeShellToContent(_ panel: NSPanel, max maxSize: CGSize? = nil) {
    guard let content = panel.contentView else { return }
    var size = content.fittingSize
    if size.width <= 0 || size.height <= 0 {
        // An NSHostingView always reports a positive fittingSize; this fallback is for
        // a bare NSView. `intrinsicContentSize` is `noIntrinsicMetric` (-1) on a plain
        // view, so use it ONLY when positive — never collapse the panel to a negative
        // or zero frame; otherwise leave the current size untouched.
        let intrinsic = content.intrinsicContentSize
        guard intrinsic.width > 0, intrinsic.height > 0 else { return }
        size = intrinsic
    }
    if let maxSize {
        size.width = min(size.width, maxSize.width)
        size.height = min(size.height, maxSize.height)
    }
    let topLeft = CGPoint(x: panel.frame.minX, y: panel.frame.maxY)
    panel.setContentSize(size)
    panel.setFrameTopLeftPoint(topLeft)
    panel.invalidateShadow()
}

// MARK: - Fade (the transient popups' `PopupFade` runs on it too)

/// Order a shell in/out with a window-opacity fade. It fades the WHOLE window
/// (`animator().alphaValue`) — robust regardless of content layer-backing, and the
/// shadow goes with it. The fade-out's deferred `orderOut` is gated by the caller's
/// monotonic generation token (`shouldOrderOut`) so a quick re-show inside the fade
/// can't be clobbered by a stale `orderOut`. Duration defaults to the family's
/// standard enter step.
@MainActor
public struct ShellFade {
    public var duration: TimeInterval

    public init(duration: TimeInterval = ThemedTransition.Duration.enter) {
        self.duration = duration
    }

    /// Order `panel` front and bring it to full opacity. Uses `orderFrontRegardless`
    /// (a non-activating shell must appear without activating the app).
    public func fadeIn(_ panel: NSWindow, animated: Bool = true) {
        panel.alphaValue = animated ? 0 : 1
        panel.orderFrontRegardless()
        guard animated else { return }
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = duration
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = 1
        }
    }

    /// Fade `panel` to transparent, then `orderOut` — but only if `shouldOrderOut()`
    /// still holds after `duration` (same fade generation, still hidden).
    /// Resets `alphaValue` to 1 after ordering out so the next non-animated show is
    /// visible.
    ///
    /// A timer ends the fade, not the animation's completion handler: with the
    /// display asleep AppKit calls the handler only once the display wakes, and the
    /// panel stayed up until then (prism in a macOS 26 VM, 2026-12-22).
    public func fadeOut(_ panel: NSWindow, animated: Bool = true,
                        shouldOrderOut: @escaping @MainActor () -> Bool = { true }) {
        guard animated else {
            if shouldOrderOut() { panel.orderOut(nil); panel.alphaValue = 1 }
            return
        }
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = duration
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = 0
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + duration) {
            guard shouldOrderOut() else { return }
            panel.orderOut(nil)
            panel.alphaValue = 1
        }
    }
}

/// Watches the ways a user dismisses a long-lived shell and calls one `dismiss` for
/// all of them. Two are on by default, in `start`: Esc, and a click in another window
/// of this app. The others are properties to set before `start`:
/// `onOtherAppClick`, `onCommandW` and `onCloseButton`. The table of all five is in
/// docs/window-shell.md.
///
/// Esc and ⌘W are SWALLOWED on dismiss (`return nil`); a click always lands in its
/// target window too. While an input method converts text, Esc and a click on its
/// candidate list are its own, and dismiss nothing. `dismiss` is asked to close the
/// shell, never told that it has closed: the panel stays on screen until the host
/// orders it out. Teardown is safe from any thread: `stop()` on main, and a `deinit`
/// backstop via `removeMonitorSafely`.
@MainActor
public final class ShellDismissMonitor {
    /// A click in another app, on the desktop, in the Dock or in the menu bar, with
    /// any mouse button. A click on a window of this process is not one, whatever a
    /// global monitor says (`landedInThisApp`). A shell that never takes key needs it:
    /// `didResignKey`, the other sign that the user went elsewhere, does not come.
    /// Default `false`.
    ///
    /// This knob and the two below are properties, not `start` labels: the API
    /// differ reads a changed label set as the old method being removed.
    public var onOtherAppClick = false
    /// ⌘W typed in the shell, so only while it is key. ⌘W in another window of this
    /// app stays that window's. Default `false`.
    public var onCommandW = false
    /// The title bar's close button, and `performClose`. AppKit closes the panel by
    /// itself and tells no one, so a host that ends with its shell outlives it; with
    /// this on, `dismiss` decides. For a `ShellPanel` whose delegate does not
    /// implement `windowShouldClose`. Default `false`.
    public var onCloseButton = false

    // `nonisolated(unsafe)`: read in the nonisolated `deinit` via `removeMonitorSafely`
    // (the transient combo/menu monitors use this same pattern); dead in the owner by
    // then, so no real concurrent access.
    nonisolated(unsafe) private var keyMon: Any?
    nonisolated(unsafe) private var clickMon: Any?
    nonisolated(unsafe) private var otherAppClickMon: Any?
    private weak var panel: NSWindow?

    public init() {}

    public func start(panel: NSWindow,
                      onEscape: Bool = true,
                      onOutsideClick: Bool = true,
                      dismiss: @escaping @MainActor () -> Void) {
        stop()
        self.panel = panel
        let onCommandW = onCommandW
        if onEscape || onCommandW {
            keyMon = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] ev in
                guard let self else { return ev }
                // 53 = Escape. A local monitor runs before the input method gets the key.
                let closes = (onEscape && ev.keyCode == 53 && !Self.holdsMarkedText(ev.window))
                    || (onCommandW && ev.window === self.panel && Self.isCommandW(ev))
                guard closes else { return ev }
                dismiss()
                return nil                                    // swallow it
            }
        }
        if onOutsideClick {
            clickMon = NSEvent.addLocalMonitorForEvents(
                matching: [.leftMouseDown, .rightMouseDown]) { [weak self] ev in
                    guard let self else { return ev }
                    if ev.window !== self.panel, !self.picksACandidate(ev.window) { dismiss() }
                    return ev                                   // never swallow the click
                }
        }
        if onOtherAppClick {
            otherAppClickMon = NSEvent.addGlobalMonitorForEvents(
                matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] ev in
                    if self?.landedInThisApp(ev) == false { dismiss() }
                }
        }
        if onCloseButton {
            assert(panel is ShellPanel, "onCloseButton needs a panel from makeWindowShell")
            // A monitor dropped without `stop()` leaves the panel closing as usual.
            (panel as? ShellPanel)?.shouldClose = { [weak self] in
                guard self != nil else { return true }
                dismiss()
                return false
            }
        }
    }

    /// A global monitor sees the events that go to other apps, and two that go to a
    /// window of this process: a press on the title bar of a shell whose app is inactive
    /// (macOS 26, 2026-12-23), and a click on Kotoeri's candidate list, which macOS
    /// hosts in a panel of this process (VMs of macOS 27.3 and 26.5, 2026-12-31).
    func landedInThisApp(_ ev: NSEvent) -> Bool {
        NSApp.window(withWindowNumber: ev.windowNumber) != nil
    }

    /// A click on the candidate list of an input method, which the local monitor reports
    /// like one on another window of this app. No public API names the list, so it is
    /// told by what it must be: up while the shell holds marked text, and unable to take
    /// key, or the click would end the conversion that it is for. A `ShellPanel` that
    /// never takes key is the app's own. The popup of a themed menu or dropdown passes
    /// for a list here: a click on it does not end the conversion either.
    func picksACandidate(_ window: NSWindow?) -> Bool {
        guard let window, !window.canBecomeKey, !(window is ShellPanel) else { return false }
        return Self.holdsMarkedText(panel)
    }

    private static func holdsMarkedText(_ window: NSWindow?) -> Bool {
        (window?.firstResponder as? any NSTextInputClient)?.hasMarkedText() == true
    }

    private static func isCommandW(_ ev: NSEvent) -> Bool {
        ev.modifierFlags.intersection([.command, .shift, .option, .control]) == .command
            && ev.charactersIgnoringModifiers?.lowercased() == "w"
    }

    public func stop() {
        if let keyMon { NSEvent.removeMonitor(keyMon) }
        if let clickMon { NSEvent.removeMonitor(clickMon) }
        if let otherAppClickMon { NSEvent.removeMonitor(otherAppClickMon) }
        (panel as? ShellPanel)?.shouldClose = nil
        keyMon = nil
        clickMon = nil
        otherAppClickMon = nil
        panel = nil
    }

    deinit {
        removeMonitorSafely(keyMon)
        removeMonitorSafely(clickMon)
        removeMonitorSafely(otherAppClickMon)
    }
}
