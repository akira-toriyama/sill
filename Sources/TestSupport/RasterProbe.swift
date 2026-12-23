// TestSupport — a view's pixels, and the hosted-view rasteriser that yields them.
//
// OUTSIDE `canImport(XCTest)` on purpose, unlike ColorAssertions.swift: this is
// the half of a render test that a CommandLineTools `swift build` compiles and
// a throwaway executable target can run (CLAUDE.md, "ビルドとテスト"). So it
// cannot call XCTFail. A view that yields no bitmap comes back as an empty
// raster, and the test passes it through `drawn` (RenderAssertions.swift), which
// fails on that.

import AppKit
import SwiftUI

/// Unpremultiplied sRGB, every channel 0…1.
public typealias RGBA = (r: Double, g: Double, b: Double, a: Double)

/// A picture as premultiplied RGBA8 in sRGB, top row first. `w` and `h` are
/// device pixels.
public struct Raster: Sendable {
    public let px: [UInt8], w: Int, h: Int

    /// Empty (`w == 0`) for a nil `image`.
    public init(_ image: CGImage?) {
        guard let image else { (px, w, h) = ([], 0, 0); return }
        var buf = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        buf.withUnsafeMutableBytes { raw in
            let ctx = CGContext(data: raw.baseAddress, width: image.width, height: image.height,
                                bitsPerComponent: 8, bytesPerRow: image.width * 4, space: cs,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        }
        (px, w, h) = (buf, image.width, image.height)
    }

    /// The colour of a DEVICE pixel, all 0 where nothing is drawn.
    ///
    /// The hue of a faint pixel is mostly rounding: at an alpha of 0.08 one
    /// 8-bit step is about 5% of a channel. Render a faint wash with `renderOn`
    /// and compare it with `blend`.
    public func at(_ x: Int, _ y: Int) -> RGBA {
        let i = (y * w + x) * 4
        let a = Double(px[i + 3]) / 255
        guard a > 0 else { return (0, 0, 0, 0) }
        return (Double(px[i]) / 255 / a, Double(px[i + 1]) / 255 / a, Double(px[i + 2]) / 255 / a, a)
    }
}

public extension Raster {
    /// How many pixels are visibly different in `other`: the differences of the
    /// three colour channels, 0…255 each, add up to more than 12. `hitsColor`
    /// says whether one of them is, in this raster, within `tolerance` per
    /// channel of `color`. Rasters of two sizes compare as not different.
    func visibleDifference(from other: Raster, matching color: NSColor? = nil,
                           tolerance: Int = 40) -> (count: Int, hitsColor: Bool) {
        guard w == other.w, h == other.h else { return (0, false) }
        let wanted = color.map(sRGB)
        func isWanted(_ i: Int) -> Bool {
            guard let wanted else { return false }
            return abs(Int(px[i]) - Int(wanted.r * 255)) <= tolerance
                && abs(Int(px[i + 1]) - Int(wanted.g * 255)) <= tolerance
                && abs(Int(px[i + 2]) - Int(wanted.b * 255)) <= tolerance
        }
        var count = 0, hitsColor = false
        for i in stride(from: 0, to: px.count, by: 4) {
            let dr = abs(Int(px[i]) - Int(other.px[i]))
            let dg = abs(Int(px[i + 1]) - Int(other.px[i + 1]))
            let db = abs(Int(px[i + 2]) - Int(other.px[i + 2]))
            guard dr + dg + db > 12 else { continue }
            count += 1
            hitsColor = hitsColor || isWanted(i)
        }
        return (count, hitsColor)
    }
}

/// Rasterise `view` at `width` × `height` points through `NSHostingView` +
/// `cacheDisplay`, at the backing scale.
@MainActor
public func rasterizeHosted<V: View>(_ view: V, width: CGFloat, height: CGFloat) -> Raster {
    let host = NSHostingView(rootView: AnyView(view.frame(width: width, height: height)))
    host.frame = NSRect(x: 0, y: 0, width: width, height: height)
    host.layoutSubtreeIfNeeded()
    _ = host.fittingSize
    host.layoutSubtreeIfNeeded()
    return rasterize(host)
}

/// The pixels `host` shows now, for a test that keeps its view hosted. The
/// caller lays it out.
@MainActor
public func rasterize(_ host: NSView) -> Raster {
    guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return Raster(nil) }
    host.cacheDisplay(in: host.bounds, to: rep)
    return Raster(rep.cgImage)
}

/// The components of `color`, to compare with `Raster.at`.
public func sRGB(_ color: NSColor) -> RGBA {
    let c = color.usingColorSpace(.sRGB)!
    return (Double(c.redComponent), Double(c.greenComponent), Double(c.blueComponent), Double(c.alphaComponent))
}

/// `over` drawn on the opaque `background` (source-over).
public func blend(_ over: NSColor, on background: NSColor) -> NSColor {
    let o = sRGB(over), b = sRGB(background)
    return NSColor(srgbRed: o.r * o.a + b.r * (1 - o.a),
                   green: o.g * o.a + b.g * (1 - o.a),
                   blue: o.b * o.a + b.b * (1 - o.a), alpha: 1)
}
