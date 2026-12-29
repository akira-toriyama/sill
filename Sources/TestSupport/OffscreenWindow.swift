// TestSupport — a hosted view that receives real events, for tests that drive a
// gesture or a key binding instead of calling what it calls.
//
// OUTSIDE `canImport(XCTest)` for the reason RasterProbe.swift gives.

import AppKit
import SwiftUI

/// A view in a borderless window far off the screen, and the pointer and the
/// keyboard over it. Points are in the view's own space, y down.
@MainActor
public final class OffscreenWindow {
    /// Key only on request: a window that could be key and is not spends the
    /// first click on becoming it.
    private final class Window: NSWindow {
        var takesKey = false
        override var canBecomeKey: Bool { takesKey }
    }
    private let window: Window
    private let height: CGFloat
    private var clicks = 0
    private var isPressed = false

    public init<V: View>(_ view: V, width: CGFloat, height: CGFloat) {
        self.height = height
        window = Window(contentRect: NSRect(x: -5000, y: -5000, width: width, height: height),
                        styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: view)
        window.orderBack(nil)
        settle()
    }
    /// Also lets go of the mouse, far from the window: on macOS 27 no gesture begins in
    /// the next window while a press in this one has not ended.
    public func close() {
        if isPressed { release(CGPoint(x: -10_000, y: -10_000)) }
        window.orderOut(nil)
    }
    /// The pixels the view shows now.
    public var picture: Raster { rasterize(window.contentView!) }
    /// The hosting view, for what no picture shows: the layers that draw a thing, and
    /// the AppKit views that are in it.
    public var view: NSView { window.contentView! }

    /// Let SwiftUI lay out and deliver what the last change caused.
    public func settle() {
        window.contentView?.layoutSubtreeIfNeeded()
        runMainLoop(for: 0.15)
    }

    // MARK: pointer

    private func mouse(_ type: NSEvent.EventType, _ p: CGPoint) {
        if type == .leftMouseDown { clicks += 1 }
        isPressed = type != .leftMouseUp
        window.sendEvent(NSEvent.mouseEvent(
            with: type, location: NSPoint(x: p.x, y: height - p.y), modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
            context: nil, eventNumber: clicks, clickCount: 1, pressure: 1)!)
        runMainLoop(for: 0.02)
    }
    public func press(_ p: CGPoint) { mouse(.leftMouseDown, p) }
    /// Two events, so the drag is past a gesture's minimum distance and has settled.
    public func drag(to p: CGPoint) {
        mouse(.leftMouseDragged, CGPoint(x: p.x + 6, y: p.y))
        mouse(.leftMouseDragged, p)
    }
    public func release(_ p: CGPoint) { mouse(.leftMouseUp, p) }

    // MARK: keyboard

    /// Make the window key and move the focus into the view.
    public func focus() {
        window.takesKey = true
        window.makeKeyAndOrderFront(nil)
        window.selectNextKeyView(nil)
        settle()
    }
    /// Back to a window that takes a click without becoming key first.
    public func unfocus() { window.takesKey = false }

    public func key(_ code: UInt16, _ chars: String) {
        window.sendEvent(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
            context: nil, characters: chars, charactersIgnoringModifiers: chars,
            isARepeat: false, keyCode: code)!)
        runMainLoop(for: 0.05)
    }
}
