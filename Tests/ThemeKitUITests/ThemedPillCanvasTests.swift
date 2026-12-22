// ThemedPillCanvasView: the same pill as ThemedPillView, placed and drawn by hand.
// The comparisons render at 1x through ImageRenderer, where SwiftUI rounds a text
// to whole points as the canvas does. `NSHostingView.cacheDisplay` is no use here:
// it clips the stroke of a `Capsule` view at the view's edges.
//
// (CI-only: XCTest needs a full Xcode.)
import AppKit
@testable import Effects
import Palette
import PaletteKit
import SwiftUI
@testable import ThemeKitUI
import XCTest

@MainActor
final class ThemedPillCanvasTests: XCTestCase {

    private typealias Pill = ThemedPillCanvasView.Pill

    /// One theme per `FontKind`: mono, menu, rounded, system.
    private let themes = [Theme.dracula, .system, .rainbow, .clay].map { resolve($0.spec) }
    private var dracula: ResolvedPalette { themes[0] }
    private let shapes: [ThemedPillView.Shape] = [.pill, .square, .circle, .underline, .tag]

    // MARK: Geometry

    func testTheThemesCoverEveryFontKind() {
        XCTAssertEqual(themes.map(\.font), [.mono, .menu, .rounded, .system])
    }

    func testFrameMatchesTheViewsOwnSize() {
        for (i, palette) in themes.enumerated() {
            for size in [nil, 8, 20.5, 32] as [CGFloat?] {
                for label in ["A", "GH", "WM", "AVB"] {
                    for shape in shapes {
                        let style = PillStyle(fontSize: size)
                        var view = ThemedPillView(palette: palette, label: label, shape: shape)
                        view.style = style
                        let host = NSHostingView(rootView: view.environment(\.displayScale, 1))
                        let frame = ThemedPillCanvasView.frame(of: Pill(label: label, position: .zero),
                                                               shape: shape, style: style, palette: palette)
                        XCTAssertEqual(frame.size, host.fittingSize,
                                       "theme \(i), \(label) as \(shape) at \(size ?? 0) pt")
                    }
                }
            }
        }
    }

    func testAnchorPlacesThePill() {
        let at = CGPoint(x: 100, y: 50)
        func frame(_ anchor: UnitPoint) -> CGRect {
            ThemedPillCanvasView.frame(of: Pill(label: "GH", position: at, anchor: anchor), palette: dracula)
        }
        XCTAssertEqual(frame(.topLeading).origin, at)
        XCTAssertEqual(frame(.center).midX, at.x)
        XCTAssertEqual(frame(.center).midY, at.y)
        XCTAssertEqual(frame(.bottomTrailing).maxX, at.x)
        XCTAssertEqual(frame(.center).size, frame(.topLeading).size)
    }

    func testOutlineHoldsEverySurfaceAndNothingElse() {
        let pills = (0..<200).map { i in
            Pill(label: "GH", position: CGPoint(x: CGFloat(i % 20) * 60 + 30, y: CGFloat(i / 20) * 40 + 20),
                 anchor: .center)
        }
        for shape in shapes where shape != .underline {
            // Not `Path.contains`: over two rounded rectangles it also answers yes for
            // the gap between them, which neither a fill nor a clip covers.
            let outline = ThemedPillCanvasView.outline(of: pills, shape: shape, palette: dracula).cgPath
            for pill in pills {
                XCTAssertTrue(outline.contains(pill.position), "\(shape) at \(pill.position)")
                XCTAssertFalse(outline.contains(CGPoint(x: pill.position.x + 30, y: pill.position.y)),
                               "\(shape): the gap right of \(pill.position)")
            }
        }
    }

    func testOutlineIsWholeWherePillsOverlap() {
        let pills = [Pill(label: "GH", position: CGPoint(x: 50, y: 50), anchor: .center),
                     Pill(label: "GH", position: CGPoint(x: 60, y: 50), anchor: .center)]
        for shape in shapes where shape != .underline {
            // Just inside the second pill's left end, where a tag has its point.
            let end = ThemedPillCanvasView.frame(of: pills[1], shape: shape, palette: dracula).minX + 4
            XCTAssertTrue(ThemedPillCanvasView.outline(of: pills, shape: shape, palette: dracula)
                .cgPath.contains(CGPoint(x: end, y: 50)), "\(shape)")
        }
    }

    func testOutlineFollowsTheTransformAboutThePillsCentre() {
        var pill = Pill(label: "GH", position: CGPoint(x: 100, y: 100), anchor: .center)
        let rest = ThemedPillCanvasView.outline(of: [pill], palette: dracula).boundingRect
        pill.transform = CGAffineTransform(scaleX: 2, y: 2)
            .concatenating(CGAffineTransform(translationX: 0, y: 40))
        let moved = ThemedPillCanvasView.outline(of: [pill], palette: dracula).boundingRect
        XCTAssertEqual(moved.midX, rest.midX, accuracy: 0.01)
        XCTAssertEqual(moved.midY, rest.midY + 40, accuracy: 0.01)
        XCTAssertEqual(moved.width, rest.width * 2, accuracy: 0.01)
    }

    func testOutlineLeavesOutWhatHasNoSurface() {
        let shown = Pill(label: "GH", position: .zero)
        var hidden = shown; hidden.opacity = 0
        XCTAssertTrue(ThemedPillCanvasView.outline(of: [hidden], palette: dracula).isEmpty)
        XCTAssertTrue(ThemedPillCanvasView.outline(of: [shown], shape: .underline, palette: dracula).isEmpty)
        XCTAssertFalse(ThemedPillCanvasView.outline(of: [shown], palette: dracula).isEmpty)
    }

    // MARK: Clock

    func testOnlyAMovingRimNeedsAClock() {
        func moves(_ effect: EffectSpec?, state: ThemedPillView.State = .idle, opacity: Double = 1,
                   cyclesColors: Bool = true) -> Bool {
            let pill = Pill(label: "GH", position: .zero, state: state, borderEffect: effect, opacity: opacity)
            return ThemedPillCanvasView.hasMovingRim([Pill(label: "A", position: .zero), pill],
                                                     cyclesColors: cyclesColors)
        }
        XCTAssertFalse(moves(nil))
        XCTAssertTrue(moves(.neon))
        XCTAssertTrue(moves(.neon, state: .matched))
        XCTAssertFalse(moves(.neon, state: .miss), "a miss shows the error border, not the rim")
        XCTAssertFalse(moves(.neon, opacity: 0))
        XCTAssertFalse(moves(.neon, cyclesColors: false), "a steady colour does not move")
        XCTAssertTrue(moves(.rainbow, cyclesColors: false), "rainbow turns regardless")
    }

    // MARK: Pixels

    private struct Raster {
        var px: [UInt8]
        let w: Int, h: Int
        func at(_ x: Int, _ y: Int) -> (r: Int, g: Int, b: Int) {
            let i = (y * w + x) * 4
            return (Int(px[i]), Int(px[i + 1]), Int(px[i + 2]))
        }
    }

    private func raster(_ view: some View, _ size: CGSize) throws -> Raster {
        let renderer = ImageRenderer(content: view
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .background(Color(.sRGB, white: 0.4)))
        renderer.scale = 1
        let image = try XCTUnwrap(renderer.cgImage)
        var px = [UInt8](repeating: 0, count: image.width * image.height * 4)
        try px.withUnsafeMutableBytes { raw in
            let ctx = try XCTUnwrap(CGContext(
                data: raw.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8,
                bytesPerRow: image.width * 4, space: XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB)),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        }
        return Raster(px: px, w: image.width, h: image.height)
    }

    /// The mean difference of a channel over `rect`, 0…255.
    private func difference(_ a: Raster, _ b: Raster, in rect: CGRect) -> Double {
        var sum = 0, n = 0
        for y in Int(rect.minY)..<Int(rect.maxY) {
            for x in Int(rect.minX)..<Int(rect.maxX) {
                let p = a.at(x, y), q = b.at(x, y)
                sum += abs(p.r - q.r) + abs(p.g - q.g) + abs(p.b - q.b); n += 3
            }
        }
        return Double(sum) / Double(n)
    }

    func testCanvasDrawsThePillThatTheViewDraws() throws {
        let origin = CGPoint(x: 20, y: 20)
        for (i, palette) in themes.enumerated() {
            for shape in shapes {
                // A circle sits on half a point under an odd-width frame, where the
                // two rasterise its edge differently: "A" is even in the last theme.
                if shape == .circle, i != 3 { continue }
                for state in [ThemedPillView.State.idle, .matched, .miss] {
                    for effect in [nil, EffectSpec.neon] {
                        let label = shape == .circle ? "A" : "AVB"
                        let view = ThemedPillView(palette: palette, label: label, shape: shape, state: state,
                                                  typedCount: 1, badge: "⌘", surfaceAlpha: 0.7,
                                                  borderEffect: effect, previewFrozen: true)
                        let pill = Pill(label: label, position: origin, typedCount: 1, state: state,
                                        badge: "⌘", borderEffect: effect)
                        let frame = ThemedPillCanvasView.frame(of: pill, shape: shape, palette: palette)
                        let size = CGSize(width: frame.maxX + 20, height: frame.maxY + 20)
                        let a = try raster(view.offset(x: origin.x, y: origin.y), size)
                        let b = try raster(ThemedPillCanvasView(palette: palette, pills: [pill], shape: shape,
                                                                surfaceAlpha: 0.7, previewFrozen: true), size)
                        // The most measured is 1.0, on a capsule's edge.
                        XCTAssertLessThan(difference(a, b, in: frame), 1.5, "theme \(i), \(shape), \(state), \(effect == nil ? "static" : "neon")")
                    }
                }
            }
        }
    }

    /// `rim-width` goes up to 30 pt in perch, wider than the pill is tall.
    func testAWideRimGrowsOutwardAndLeavesTheLabelOnTop() throws {
        let style = PillStyle(rimWidth: 30)
        let pill = Pill(label: "WM", position: CGPoint(x: 40, y: 40), borderEffect: .neon)
        let frame = ThemedPillCanvasView.frame(of: pill, style: style, palette: dracula)
        let size = CGSize(width: frame.maxX + 40, height: frame.maxY + 40)
        var view = ThemedPillView(palette: dracula, label: "WM", borderEffect: .neon, previewFrozen: true)
        view.style = style
        let canvas = ThemedPillCanvasView(palette: dracula, pills: [pill], style: style, previewFrozen: true)
        for (name, r) in [("view", try raster(view.offset(x: 40, y: 40), size)),
                          ("canvas", try raster(canvas, size))] {
            let rim = r.at(Int(frame.midX), Int(frame.minY) - 10)
            XCTAssertGreaterThan(rim.g - rim.b, 60, "\(name): the rim reaches 10 pt above the pill")
            var white = 0
            for y in Int(frame.minY)..<Int(frame.maxY) {
                for x in Int(frame.minX)..<Int(frame.maxX) {
                    let p = r.at(x, y)
                    if min(p.r, p.g, p.b) > 170 { white += 1 }
                }
            }
            XCTAssertGreaterThan(white, 20, "\(name): the label shows over the rim")
        }
    }

    func testOpacityAndHiddenPills() throws {
        let size = CGSize(width: 80, height: 60)
        func shot(_ opacity: Double) throws -> Raster {
            try raster(ThemedPillCanvasView(palette: dracula, pills: [
                Pill(label: "GH", position: CGPoint(x: 40, y: 30), anchor: .center, opacity: opacity)]), size)
        }
        let whole = CGRect(origin: .zero, size: size)
        let empty = try raster(ThemedPillCanvasView(palette: dracula, pills: []), size)
        let full = difference(try shot(1), empty, in: whole)
        XCTAssertGreaterThan(full, 5)
        XCTAssertEqual(difference(try shot(0.5), empty, in: whole), full / 2, accuracy: full * 0.1)
        XCTAssertEqual(difference(try shot(0), empty, in: whole), 0)
    }
}
