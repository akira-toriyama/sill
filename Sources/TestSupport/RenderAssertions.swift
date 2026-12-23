// TestSupport — render a still SwiftUI view, and assert on the colour of its
// pixels. Gated on `canImport(XCTest)` for the reason ColorAssertions.swift
// gives.

#if canImport(XCTest)
import AppKit
import SwiftUI
import XCTest

/// `raster`, after a failure if its view yielded no picture. Two empty rasters
/// are equal, so a comparison alone would pass.
public func drawn(_ raster: Raster, file: StaticString = #filePath, line: UInt = #line) -> Raster {
    XCTAssertFalse(raster.px.isEmpty, "the view produced no picture", file: file, line: line)
    return raster
}

/// The device pixels per point of `render`, unless the caller asks for others.
public let renderScale: CGFloat = 2

/// A point coordinate as a device pixel of `render`.
public func dpx(_ pt: CGFloat) -> Int { Int(pt * renderScale) }

/// Rasterise `view` through `ImageRenderer`, at the size it takes when nothing
/// constrains it: `w` and `h` are its intrinsic size.
///
/// Not every view can be rendered this way. `ImageRenderer` draws nothing
/// inside a `ScrollView`, and an opaque placeholder for an
/// `NSViewRepresentable`; `rasterizeHosted` draws both.
@MainActor
public func render<V: View>(_ view: V, scale: CGFloat = renderScale,
                            file: StaticString = #filePath, line: UInt = #line) -> Raster {
    let renderer = ImageRenderer(content: view)
    renderer.scale = scale
    return drawn(Raster(renderer.cgImage), file: file, line: line)
}

/// `render` over an opaque background, for a wash too faint to read by itself
/// (`Raster.at`). `blend` gives the colour to expect.
@MainActor
public func renderOn<V: View>(_ background: NSColor, _ view: V,
                              file: StaticString = #filePath, line: UInt = #line) -> Raster {
    render(ZStack { Color(nsColor: background); view }, file: file, line: line)
}

public extension Raster {
    /// The pixel furthest from the colour `background` in a band of points, at
    /// `renderScale`: a probe for a hairline or a glyph on an opaque fill, which
    /// does not depend on the exact pixels that it covers.
    func mostDistinct(from background: NSColor, x: ClosedRange<CGFloat>, y: ClosedRange<CGFloat>) -> RGBA {
        let f = sRGB(background)
        var best = (d: -1.0, c: (r: 0.0, g: 0.0, b: 0.0, a: 0.0))
        for py in max(0, dpx(y.lowerBound))..<min(h, dpx(y.upperBound)) {
            for px in max(0, dpx(x.lowerBound))..<min(w, dpx(x.upperBound)) {
                let c = at(px, py)
                let d = abs(c.r - f.r) + abs(c.g - f.g) + abs(c.b - f.b)
                if d > best.d { best = (d, c) }
            }
        }
        return best.c
    }
}

/// Assert that a pixel has the hue of `expected`. The alpha is not compared.
public func assertHue(_ got: RGBA, is expected: NSColor, _ msg: String, tolerance: Double = 0.03,
                      file: StaticString = #filePath, line: UInt = #line) {
    let e = sRGB(expected)
    XCTAssertEqual(got.r, e.r, accuracy: tolerance, "\(msg) (r)", file: file, line: line)
    XCTAssertEqual(got.g, e.g, accuracy: tolerance, "\(msg) (g)", file: file, line: line)
    XCTAssertEqual(got.b, e.b, accuracy: tolerance, "\(msg) (b)", file: file, line: line)
}

/// Assert that a pixel is off the hue of `unexpected` in at least one channel.
public func assertHueDiffers(_ got: RGBA, from unexpected: NSColor, _ msg: String, tolerance: Double = 0.03,
                             file: StaticString = #filePath, line: UInt = #line) {
    let e = sRGB(unexpected)
    let widest = max(abs(got.r - e.r), abs(got.g - e.g), abs(got.b - e.b))
    XCTAssertGreaterThan(widest, tolerance, msg, file: file, line: line)
}
#endif
