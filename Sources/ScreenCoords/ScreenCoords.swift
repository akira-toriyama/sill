import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

// ScreenCoords — global screen positions between the two systems macOS uses:
//
//   • CG      y grows DOWN from the TOP-left corner of the primary screen.
//             `CGEvent`, `CGWindowList` and AX positions.
//   • AppKit  y grows UP from the BOTTOM-left corner of the primary screen.
//             `NSScreen`, `NSWindow`, `NSEvent.mouseLocation`.
//
// Both hang off the PRIMARY screen, so its height converts a position on any
// screen. `primaryHeight` is the height of the screen whose AppKit frame has
// its origin at (0, 0). `NSScreen.main` is a different screen whenever the key
// window is not on the primary one. The caller reads the height, which keeps
// this module usable from a `*Core`.

/// The AppKit position of a CG point.
public func appKitPoint(fromCG point: CGPoint, primaryHeight: CGFloat) -> CGPoint {
    flip(point, primaryHeight)
}

/// The AppKit frame of a CG rect. The origin moves from the top-left corner of
/// the rect to its bottom-left corner.
public func appKitRect(fromCG rect: CGRect, primaryHeight: CGFloat) -> CGRect {
    flip(rect, primaryHeight)
}

/// The CG position of an AppKit point.
public func cgPoint(fromAppKit point: CGPoint, primaryHeight: CGFloat) -> CGPoint {
    flip(point, primaryHeight)
}

/// The CG bounds of an AppKit rect. The origin moves from the bottom-left
/// corner of the rect to its top-left corner.
public func cgRect(fromAppKit rect: CGRect, primaryHeight: CGFloat) -> CGRect {
    flip(rect, primaryHeight)
}

// The flip is its own inverse, so both directions share it.

private func flip(_ point: CGPoint, _ primaryHeight: CGFloat) -> CGPoint {
    CGPoint(x: point.x, y: primaryHeight - point.y)
}

private func flip(_ rect: CGRect, _ primaryHeight: CGFloat) -> CGRect {
    CGRect(x: rect.minX, y: primaryHeight - rect.maxY,
           width: rect.width, height: rect.height)
}
