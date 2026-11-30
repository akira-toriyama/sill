// TestSupport — the hosted-view rasteriser the list and grid seam tests share.
//
// OUTSIDE `canImport(XCTest)` on purpose, unlike ColorAssertions.swift: this is
// the half of a render test that a CommandLineTools `swift build` compiles and
// a throwaway executable target can run (CLAUDE.md, "Build / test"). So it
// cannot call XCTFail. A view that yields no bitmap comes back as an empty
// raster, and the test's own shim asserts on that.

import AppKit
import SwiftUI

/// Rasterise `view` at `width` × `height` points through `NSHostingView` +
/// `cacheDisplay` into premultiplied RGBA8, sRGB, at the backing scale — `w`
/// and `h` are device pixels. Empty (`w == 0`) when AppKit produced no bitmap.
///
/// One rasteriser, not one comparator: the tests that read these pixels keep
/// their own `differs` / probe helpers, which answer different questions under
/// the same name (a tolerance, exact bytes, a rect at a scale).
@MainActor
public func rasterizeHosted<V: View>(_ view: V, width: CGFloat, height: CGFloat)
    -> (px: [UInt8], w: Int, h: Int) {
    let host = NSHostingView(rootView: AnyView(view.frame(width: width, height: height)))
    host.frame = NSRect(x: 0, y: 0, width: width, height: height)
    host.layoutSubtreeIfNeeded()
    _ = host.fittingSize
    host.layoutSubtreeIfNeeded()
    guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return ([], 0, 0) }
    host.cacheDisplay(in: host.bounds, to: rep)
    guard let img = rep.cgImage else { return ([], 0, 0) }
    var buf = [UInt8](repeating: 0, count: img.width * img.height * 4)
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    buf.withUnsafeMutableBytes { raw in
        let ctx = CGContext(data: raw.baseAddress, width: img.width, height: img.height,
                            bitsPerComponent: 8, bytesPerRow: img.width * 4, space: cs,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: img.width, height: img.height))
    }
    return (buf, img.width, img.height)
}
