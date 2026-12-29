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
import TestSupport
@testable import ThemeKitUI
import XCTest

private extension Raster {
    /// A pixel as it is stored: these pictures are opaque.
    func bytes(_ x: Int, _ y: Int) -> (r: Int, g: Int, b: Int) {
        let i = (y * w + x) * 4
        return (Int(px[i]), Int(px[i + 1]), Int(px[i + 2]))
    }
}

@MainActor
final class ThemedPillCanvasTests: XCTestCase {

    private typealias Pill = ThemedPillCanvasView.Pill

    /// One theme per `FontKind`: mono, menu, rounded, system.
    private let themes = [Theme.dracula, .system, .rainbow, .clay].map { resolve($0.spec) }
    private var dracula: ResolvedPalette { themes[0] }
    private let shapes: [ThemedPillView.Shape] = [.pill, .square, .circle, .underline, .tag]

    /// The pill of perch's `docs/capabilities.md`, §3.
    private func perch(fontSize: CGFloat = 15) -> PillStyle {
        var style = PillStyle(fontSize: fontSize)
        style.padding = EdgeInsets(top: 9, leading: 12, bottom: 9, trailing: 12)
        style.fitsFontBox = true
        style.cornerRadius = 10
        style.missAlpha = 0.55
        style.badgeOffset = .zero
        return style
    }

    /// Every part of the look that has a setting, away from the kit's value.
    private var ownLook: PillStyle {
        var style = perch()
        style.badgeFont = .system(size: 10, weight: .semibold)
        style.matchedGlow = .init(radius: 3.5, alpha: 0.5)
        style.signalAlpha = 0.95
        style.idleBarAlpha = 0.55
        style.rimInset = 0
        style.rimGlow = .init(radius: 3, alpha: 0.7)
        return style
    }

    // MARK: Geometry

    func testTheThemesCoverEveryFontKind() {
        XCTAssertEqual(themes.map(\.font), [.mono, .menu, .rounded, .system])
    }

    func testFrameMatchesTheViewsOwnSize() {
        for (i, palette) in themes.enumerated() {
            for style in [PillStyle(), PillStyle(fontSize: 8), PillStyle(fontSize: 20.5), PillStyle(fontSize: 32),
                          perch(fontSize: 8), perch(), perch(fontSize: 32)] {
                for label in ["A", "GH", "WM", "AVB"] {
                    for shape in shapes {
                        var view = ThemedPillView(palette: palette, label: label, shape: shape)
                        view.style = style
                        let host = NSHostingView(rootView: view.environment(\.displayScale, 1))
                        let frame = ThemedPillCanvasView.frame(of: Pill(label: label, position: .zero),
                                                               shape: shape, style: style, palette: palette)
                        XCTAssertEqual(frame.size, host.fittingSize,
                                       "theme \(i), \(label) as \(shape), \(style)")
                    }
                }
            }
        }
    }

    /// The semibold font of a theme's kind, made without `PillLook` or `uiFont`.
    private func semibold(_ kind: FontKind, _ size: CGFloat) throws -> NSFont {
        let system = NSFont.systemFont(ofSize: size, weight: .semibold)
        switch kind {
        case .mono:           return .monospacedSystemFont(ofSize: size, weight: .semibold)
        case .system, .menu:  return system
        case .rounded:
            return try XCTUnwrap(NSFont(descriptor: XCTUnwrap(system.fontDescriptor.withDesign(.rounded)), size: size))
        }
    }

    /// The expected size is computed as perch did before sill drew its pills
    /// (`OverlayCanvas.pillRect` at perch fc06c5e).
    func testPerchsStyleGivesPerchsSize() throws {
        for (i, palette) in themes.enumerated() {
            for size in [8, 15, 20.5, 32] as [CGFloat] {
                let font = try semibold(palette.font, size)
                for label in ["A", "GH", "WM"] {
                    let text = (label as NSString).size(withAttributes: [.font: font]).width
                    XCTAssertEqual(
                        ThemedPillCanvasView.frame(of: Pill(label: label, position: .zero),
                                                   style: perch(fontSize: size), palette: palette).size,
                        CGSize(width: text.rounded(.up) + 24,
                               height: font.boundingRectForFont.height.rounded(.up) + 18),
                        "theme \(i), \(label) at \(size) pt")
                }
            }
        }
        // §3 gives these numbers: at 15 pt SF Mono has a 23 pt box and a 19 pt line.
        let pill = Pill(label: "GH", position: .zero)
        XCTAssertEqual(ThemedPillCanvasView.frame(of: pill, style: perch(), palette: dracula).height, 23 + 18)
        XCTAssertEqual(ThemedPillCanvasView.frame(of: pill, style: PillStyle(fontSize: 15), palette: dracula).height, 19 + 8)
    }

    func testCornerRadiusRoundsThePillAndTheTagsBody() {
        var tag = perch()
        tag.padding?.leading += 6   // the tag's point, which perch draws outside the pill
        for (shape, style, point) in [(ThemedPillView.Shape.pill, perch(), CGFloat(0)), (.tag, tag, 6)] {
            let pill = Pill(label: "GH", position: .zero)
            let frame = ThemedPillCanvasView.frame(of: pill, shape: shape, style: style, palette: dracula)
            let body = CGRect(x: point, y: 0, width: frame.width - point, height: frame.height)
            XCTAssertEqual(body.size, ThemedPillCanvasView.frame(of: pill, style: perch(), palette: dracula).size)
            let outline = ThemedPillCanvasView.outline(of: [pill], shape: shape, style: style, palette: dracula).cgPath
            // An arc of 10 pt passes 2.93 pt from each side; a capsule is 6 pt away there.
            for (x, y) in [(1.0, 1.0), (-1, 1), (1, -1), (-1, -1)] {
                let corner = CGPoint(x: x > 0 ? body.minX : body.maxX, y: y > 0 ? body.minY : body.maxY)
                XCTAssertTrue(outline.contains(CGPoint(x: corner.x + 3.2 * x, y: corner.y + 3.2 * y)), "\(shape)")
                XCTAssertFalse(outline.contains(CGPoint(x: corner.x + 2.6 * x, y: corner.y + 2.6 * y)), "\(shape)")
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

    private func raster(_ view: some View, _ size: CGSize, scale: CGFloat = 1) -> Raster {
        render(view.frame(width: size.width, height: size.height, alignment: .topLeading)
                   .background(Color(.sRGB, white: 0.4)), scale: scale)
    }

    /// The mean difference of a channel over `rect`, 0…255.
    private func difference(_ a: Raster, _ b: Raster, in rect: CGRect) -> Double {
        var sum = 0, n = 0
        for y in Int(rect.minY)..<Int(rect.maxY) {
            for x in Int(rect.minX)..<Int(rect.maxX) {
                let p = a.bytes(x, y), q = b.bytes(x, y)
                sum += abs(p.r - q.r) + abs(p.g - q.g) + abs(p.b - q.b); n += 3
            }
        }
        return Double(sum) / Double(n)
    }

    /// The bounds of the pixels that differ visibly, `nil` for none.
    private func changed(_ a: Raster, _ b: Raster) -> CGRect? {
        var box: CGRect?
        for y in 0..<a.h {
            for x in 0..<a.w {
                let p = a.bytes(x, y), q = b.bytes(x, y)
                guard max(abs(p.r - q.r), abs(p.g - q.g), abs(p.b - q.b)) > 40 else { continue }
                let pixel = CGRect(x: x, y: y, width: 1, height: 1)
                box = box?.union(pixel) ?? pixel
            }
        }
        return box
    }

    /// The same pill drawn by the view and by the canvas, its top-left at (20, 20) points.
    private func rasters(_ label: String, shape: ThemedPillView.Shape = .pill, state: ThemedPillView.State = .idle,
                         badge: String? = nil, effect: EffectSpec? = nil, style: PillStyle,
                         elevated: Bool = true, palette: ResolvedPalette, scale: CGFloat = 1)
        -> (frame: CGRect, view: Raster, canvas: Raster) {
        let origin = CGPoint(x: 20, y: 20)
        var view = ThemedPillView(palette: palette, label: label, shape: shape, state: state, typedCount: 1,
                                  badge: badge, surfaceAlpha: 0.7, elevated: elevated,
                                  borderEffect: effect, previewFrozen: true)
        view.style = style
        let pill = Pill(label: label, position: origin, typedCount: 1, state: state, badge: badge,
                        borderEffect: effect)
        let canvas = ThemedPillCanvasView(palette: palette, pills: [pill], shape: shape, style: style,
                                          surfaceAlpha: 0.7, elevated: elevated, previewFrozen: true)
        let frame = ThemedPillCanvasView.frame(of: pill, shape: shape, style: style, palette: palette)
        let size = CGSize(width: frame.maxX + 20, height: frame.maxY + 20)
        return (frame, raster(view.offset(x: origin.x, y: origin.y), size, scale: scale),
                raster(canvas, size, scale: scale))
    }

    /// The bounds, in points, of what `badge` adds to a pill.
    ///
    /// Drawn at 2x, unlike the comparisons. At 1x the sides of the 1 pt border fall on
    /// the middle of a pixel, and SwiftUI's renderer draws the right one up to 45 levels
    /// fainter in the first few pictures of a process (macOS 27.3), which would count as
    /// ink here. At 2x they fall between pixels, and the first picture has the same
    /// border as the rest.
    private func badgeInk(_ badge: String, style: PillStyle) throws
        -> (frame: CGRect, both: [(name: String, ink: CGRect)]) {
        let scale: CGFloat = 2
        let bare = rasters("GH", style: style, palette: dracula, scale: scale)
        let badged = rasters("GH", badge: badge, style: style, palette: dracula, scale: scale)
        let toPoints = CGAffineTransform(scaleX: 1 / scale, y: 1 / scale)
        return (bare.frame, [("view", try XCTUnwrap(changed(bare.view, badged.view)).applying(toPoints)),
                             ("canvas", try XCTUnwrap(changed(bare.canvas, badged.canvas)).applying(toPoints))])
    }

    /// Pills of every state, in and out of place, for a picture of the whole look.
    private func sampler(shape: ThemedPillView.Shape, style: PillStyle, palette: ResolvedPalette) -> Raster {
        var pills: [Pill] = []
        for (row, label) in ["A", "GH", "WM", "AVB"].enumerated() {
            for (column, state) in [ThemedPillView.State.idle, .matched, .miss].enumerated() {
                var pill = Pill(label: label,
                                position: CGPoint(x: 24.4 + CGFloat(column) * 110, y: 16.3 + CGFloat(row) * 60),
                                typedCount: column, state: state, badge: row == 0 ? "⌘" : nil)
                if row == 2 { pill.borderEffect = .neon }
                if row == 3 { pill.transform = CGAffineTransform(scaleX: 0.8, y: 0.8); pill.opacity = 0.6 }
                pills.append(pill)
            }
        }
        let views = pills.dropFirst(5).map { pill in
            var view = ThemedPillView(palette: palette, label: pill.label, shape: shape,
                                      state: pill.state, typedCount: pill.typedCount, badge: "⌘", borderEffect: pill.borderEffect,
                                      previewFrozen: true)
            view.style = style
            return view
        }
        // Not `raster`: `ImageRenderer` draws a shadow up to two 8-bit levels apart in
        // two runs. This is the way to the screen, and gives the same bytes.
        return rasterizeHosted(
            VStack(spacing: 20) {
                ThemedPillCanvasView(palette: palette, pills: pills, shape: shape, style: style, surfaceAlpha: 0.7,
                                     previewFrozen: true)
                    .frame(height: 250)
                HStack(spacing: 20) {
                    ForEach(views.indices, id: \.self) { views[$0] }
                }
                .frame(height: 50)
            }
            .background(Color(.sRGB, white: 0.4)),
            width: 640, height: 320)
    }

    /// The same bytes as before a change: see `comparePicture` for how to run it.
    func testTheLookIsTheOneBeforeTheChange() {
        for palette in themes {
            for shape in shapes {
                for (name, style) in [("sill", PillStyle()), ("perch", perch()), ("wide", PillStyle(fontSize: 20.5, rimWidth: 6))] {
                    comparePicture("pills-\(palette.font)-\(shape)-\(name)",
                                   sampler(shape: shape, style: style, palette: palette))
                }
            }
        }
    }

    func testCanvasDrawsThePillThatTheViewDraws() {
        for (i, palette) in themes.enumerated() {
            for shape in shapes {
                // A circle sits on half a point under an odd-width frame, where the
                // two rasterise its edge differently: "A" is even in the last theme.
                if shape == .circle, i != 3 { continue }
                for state in [ThemedPillView.State.idle, .matched, .miss] {
                    for effect in [nil, EffectSpec.neon] {
                        for (name, style) in [("sill", PillStyle()), ("perch", perch()), ("own", ownLook), ("wide", PillStyle(rimWidth: 6))] {
                            let (frame, a, b) = rasters(shape == .circle ? "A" : "AVB", shape: shape, state: state,
                                                            badge: "⌘", effect: effect, style: style, palette: palette)
                            // The most measured is 1.0, on a capsule's edge.
                            XCTAssertLessThan(difference(a, b, in: frame), 1.5, "theme \(i), \(shape), \(state), \(effect == nil ? "static" : "neon"), \(name)")
                        }
                    }
                }
            }
        }
    }

    func testMissAlphaReplacesTheSurface() throws {
        let error = try XCTUnwrap(dracula.error.usingColorSpace(.sRGB))
        for alpha in [0.55, 0.85] {
            var style = perch()
            style.missAlpha = alpha
            let (frame, view, canvas) = rasters("GH", state: .miss, style: style, elevated: false, palette: dracula)
            for (name, r) in [("view", view), ("canvas", canvas)] {
                // Between the border and the label.
                let p = r.bytes(Int(frame.midX), Int(frame.minY) + 5)
                for (channel, value) in [(p.r, error.redComponent), (p.g, error.greenComponent),
                                         (p.b, error.blueComponent)] {
                    let expected = 255 * (alpha * Double(value) + (1 - alpha) * 0.4)
                    XCTAssertEqual(Double(channel), expected, accuracy: 2, "\(name) at \(alpha)")
                }
            }
        }
    }

    func testBadgeOffsetPlacesTheBadge() throws {
        for (offset, inside) in [(CGSize.zero, true), (PillStyle().badgeOffset, false)] {
            var style = perch()
            style.badgeOffset = offset
            let (frame, both) = try badgeInk("⌘", style: style)
            for (name, ink) in both {
                XCTAssertEqual(frame.contains(ink), inside, "\(name): the badge at \(ink) in \(frame)")
                XCTAssertEqual(ink.maxX, frame.maxX - 3 + offset.width, accuracy: 1.5, name)
            }
        }
    }

    func testAPillThatIsNotElevatedHasNoShadow() {
        for elevated in [true, false] {
            let (frame, view, canvas) = rasters("GH", style: perch(), elevated: elevated, palette: dracula)
            for (name, r) in [("view", view), ("canvas", canvas)] {
                // Past the border, which reaches half a point out.
                let outside = [r.bytes(Int(frame.midX), Int(frame.minY) - 3), r.bytes(Int(frame.midX), Int(frame.maxY) + 2)]
                XCTAssertEqual(outside.allSatisfy { $0 == (102, 102, 102) }, !elevated, name)
            }
        }
    }

    func testTheShadowFallsBelowThePill() {
        let (frame, view, canvas) = rasters("GH", style: PillStyle(), palette: dracula)
        for (name, r) in [("view", view), ("canvas", canvas)] {
            // Past the border, which reaches half a point out.
            let above = r.bytes(Int(frame.midX), Int(frame.minY) - 3), below = r.bytes(Int(frame.midX), Int(frame.maxY) + 2)
            XCTAssertLessThan(below.r, above.r, "\(name): the shadow is darker below the pill")
        }
    }

    func testTheLabelAndTheBadgeAreSemiboldInEveryFont() throws {
        func ink(_ font: Font) throws -> Int {
            let r = raster(Text(verbatim: "WM").font(font).foregroundColor(.white), CGSize(width: 60, height: 30))
            return stride(from: 0, to: r.px.count, by: 4).reduce(0) { $0 + Int(r.px[$1]) - 102 }
        }
        for palette in themes {
            let look = PillLook(palette: palette, style: PillStyle(fontSize: 15), accent: nil, surfaceAlpha: nil)
            for (name, font, size) in [("label", look.labelFont, CGFloat(15)),
                                       ("badge", look.badgeFont, palette.uiFont(.caption).pointSize)] {
                let drawn = try ink(font), semibold = try ink(Font(semibold(palette.font, size) as CTFont))
                XCTAssertEqual(drawn, semibold, "\(name) in \(palette.font)")
                XCTAssertGreaterThan(semibold, try ink(Font(palette.uiFont(size) as CTFont)),
                                     "\(palette.font): the two weights must differ, or the line above says nothing")
            }
        }
    }

    /// `rim-width` goes up to 30 pt in perch, wider than the pill is tall.
    func testAWideRimGrowsOutwardAndLeavesTheLabelOnTop() {
        let style = PillStyle(rimWidth: 30)
        let pill = Pill(label: "WM", position: CGPoint(x: 40, y: 40), borderEffect: .neon)
        let frame = ThemedPillCanvasView.frame(of: pill, style: style, palette: dracula)
        let size = CGSize(width: frame.maxX + 40, height: frame.maxY + 40)
        var view = ThemedPillView(palette: dracula, label: "WM", borderEffect: .neon, previewFrozen: true)
        view.style = style
        let canvas = ThemedPillCanvasView(palette: dracula, pills: [pill], style: style, previewFrozen: true)
        for (name, r) in [("view", raster(view.offset(x: 40, y: 40), size)),
                          ("canvas", raster(canvas, size))] {
            let rim = r.bytes(Int(frame.midX), Int(frame.minY) - 10)
            XCTAssertGreaterThan(rim.g - rim.b, 60, "\(name): the rim reaches 10 pt above the pill")
            var white = 0
            for y in Int(frame.minY)..<Int(frame.maxY) {
                for x in Int(frame.minX)..<Int(frame.maxX) {
                    let p = r.bytes(x, y)
                    if min(p.r, p.g, p.b) > 170 { white += 1 }
                }
            }
            XCTAssertGreaterThan(white, 20, "\(name): the label shows over the rim")
        }
    }

    /// The view's rim is a `Canvas`, and a window cuts a `Canvas` at its frame. `raster`
    /// does not, so this one draws the view as a window does.
    func testTheViewsRimIsWholeOutsideThePillsFrame() {
        for (name, inset, above) in [("a wide rim", nil as CGFloat?, CGFloat(1.5)), ("a rim on the outline", 0, 2.5)] {
            var style = perch()
            style.rimWidth = 6
            style.rimInset = inset
            var view = ThemedPillView(palette: dracula, label: "GH", elevated: false, borderEffect: .neon,
                                      borderGlow: .none, previewFrozen: true)
            view.style = style
            let frame = ThemedPillCanvasView.frame(of: Pill(label: "GH", position: CGPoint(x: 20, y: 20)),
                                                   style: style, palette: dracula)
            let size = CGSize(width: frame.maxX + 20, height: frame.maxY + 20)
            let r = rasterizeHosted(view.offset(x: 20, y: 20)
                                        .frame(width: size.width, height: size.height, alignment: .topLeading)
                                        .background(Color(.sRGB, white: 0.4)),
                                    width: size.width, height: size.height)
            let scale = CGFloat(r.w) / size.width
            XCTAssertGreaterThan(strength(r, frame.midX * scale, (frame.minY - above) * scale), 60,
                                 "\(name) is drawn \(above) pt above the pill")
        }
    }

    // MARK: A look of the app's own

    /// Both views with `change` made to perch's style, for a pill that shows nothing
    /// but its surface and the part in question.
    private func styled(shape: ThemedPillView.Shape = .pill, state: ThemedPillView.State = .idle,
                         badge: String? = nil, effect: EffectSpec? = nil,
                         _ change: (inout PillStyle) -> Void) -> (frame: CGRect, both: [(name: String, picture: Raster)]) {
        var style = perch()
        change(&style)
        let (frame, view, canvas) = rasters("GH", shape: shape, state: state, badge: badge, effect: effect,
                                            style: style, elevated: false, palette: dracula)
        return (frame, [("view", view), ("canvas", canvas)])
    }

    /// The pixel is `color` at `alpha` over the grey that `raster` draws on.
    private func assert(_ r: Raster, _ x: CGFloat, _ y: CGFloat, is color: NSColor, at alpha: Double, _ what: String,
                        line: UInt = #line) {
        let expected = sRGB(blend(color.withAlphaComponent(alpha), on: NSColor(srgbRed: 0.4, green: 0.4, blue: 0.4, alpha: 1)))
        let p = r.bytes(Int(x), Int(y))
        for (channel, value) in [(p.r, expected.r), (p.g, expected.g), (p.b, expected.b)] {
            XCTAssertEqual(Double(channel), value * 255, accuracy: 3, what, line: line)
        }
    }

    /// How far a pixel is from the grey that `raster` draws on.
    private func strength(_ r: Raster, _ x: CGFloat, _ y: CGFloat) -> Double {
        let p = r.bytes(Int(x), Int(y))
        return Double(max(abs(p.r - 102), abs(p.g - 102), abs(p.b - 102)))
    }

    func testMatchedGlowHasItsRadiusAndItsAlpha() {
        // 8 pt above the border: in the glow of 7 pt, out of that of 2 pt.
        func light(_ change: (inout PillStyle) -> Void) -> [Double] {
            let (frame, both) = styled(state: .matched, change)
            return both.map { strength($0.picture, frame.midX, frame.minY - 8) }
        }
        for (name, i) in [("view", 0), ("canvas", 1)] {
            XCTAssertGreaterThan(light { _ in }[i], 3, name)
            XCTAssertEqual(light { $0.matchedGlow.radius = 2 }[i], 0, name)
            XCTAssertEqual(light { $0.matchedGlow.alpha = 0 }[i], 0, name)
        }
    }

    func testSignalAlphaIsThatOfTheBordersTheRimAndTheBadge() {
        /// The outer half of a 2 pt line on the outline, with no glow.
        func line(_ state: ThemedPillView.State, effect: EffectSpec? = nil, _ alpha: Double) -> [Double] {
            let (frame, both) = styled(state: state, effect: effect) { style in
                style.signalAlpha = alpha
                style.matchedGlow.alpha = 0
                style.rimGlow = .init(radius: 0, alpha: 0)
                style.rimWidth = 2
                style.rimInset = 0
            }
            return both.map { strength($0.picture, frame.midX, frame.minY - 1) }
        }
        func badge(_ alpha: Double) -> [Double] {
            zip(styled { _ in }.both, styled(badge: "⌘") { $0.signalAlpha = alpha }.both).map { bare, badged in
                Double(zip(bare.picture.px, badged.picture.px).map { abs(Int($0) - Int($1)) }.max() ?? 0)
            }
        }
        let parts: [(String, (Double) -> [Double])] = [
            ("matched", { line(.matched, $0) }), ("miss", { line(.miss, $0) }),
            ("rim", { line(.idle, effect: .neon, $0) }), ("badge", badge),
        ]
        for (name, part) in parts {
            for (whole, half) in zip(part(1), part(0.5)) {
                XCTAssertGreaterThan(whole, 60, name)
                XCTAssertEqual(half, whole / 2, accuracy: 3, name)
            }
        }
    }

    func testIdleBarAlphaIsThatOfTheIdleBarOnly() {
        for (state, color, alpha) in [(ThemedPillView.State.idle, dracula.primary, 0.55),
                                      (.matched, dracula.primary, 1), (.miss, dracula.error, 1)] {
            let (frame, both) = styled(shape: .underline, state: state) { $0.idleBarAlpha = 0.55 }
            for (name, r) in both {
                assert(r, frame.midX, frame.maxY - 1, is: color, at: alpha, "\(name), \(state)")
            }
        }
    }

    func testBadgeFontIsTheBadgesOnly() throws {
        let own = Font.system(size: 10, weight: .semibold)
        let width = ("⌘⇧" as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 10, weight: .semibold)]).width
        var style = perch()
        style.badgeFont = own
        for (name, ink) in try badgeInk("⌘⇧", style: style).both {
            XCTAssertEqual(ink.width, width, accuracy: 2, name)
        }
        // Keep this after `badgeInk`: it needs the same bytes, and the first few pictures of
        // a process differ from the rest.
        for (a, b) in zip(styled { _ in }.both, styled { $0.badgeFont = own }.both) {
            XCTAssertEqual(a.picture.px, b.picture.px, "\(a.name): the label keeps the theme's font")
        }
    }

    func testRimInsetMovesTheRim() {
        /// How far above the pill the rim is still drawn, with its middle at `inset`.
        func reach(_ inset: CGFloat?, width: CGFloat) -> [Double] {
            let (frame, both) = styled(effect: .neon) { style in
                style.rimInset = inset
                style.rimWidth = width
                style.rimGlow = .init(radius: 0, alpha: 0)
            }
            return both.map { _, r in
                let whole = strength(r, frame.midX, frame.minY)
                return (1..<19).reduce(0) { $0 + strength(r, frame.midX, frame.minY - CGFloat($1)) / whole }
            }
        }
        for i in [0, 1] {
            XCTAssertEqual(reach(nil, width: 1.5)[i], 0, accuracy: 0.05, "the kit's rim is inside the outline")
            XCTAssertEqual(reach(nil, width: 6)[i], 2.25, accuracy: 0.3, "a wide one is around the same line")
            XCTAssertEqual(reach(0, width: 6)[i], 3, accuracy: 0.3, "0 is the outline")
            XCTAssertEqual(reach(3, width: 6)[i], 0, accuracy: 0.05)
        }
    }

    func testRimGlowTakesThePlaceOfTheBloom() {
        func light(_ glow: PillStyle.Glow?, above: CGFloat) -> [Double] {
            let (frame, both) = styled(effect: .neon) { $0.rimGlow = glow }
            return both.map { strength($0.picture, frame.midX, frame.minY - above) }
        }
        for i in [0, 1] {
            XCTAssertGreaterThan(light(nil, above: 6)[i], 4)
            XCTAssertEqual(light(.init(radius: 1, alpha: 0.7), above: 6)[i], 0)
            XCTAssertGreaterThan(light(.init(radius: 3, alpha: 0.7), above: 2)[i],
                                 light(.init(radius: 3, alpha: 0.2), above: 2)[i] + 5)
        }
    }

    // MARK: What a drawing keeps for the next

    func testKeptMakesAValueOnceAndForgetsWhenFull() {
        var kept = Kept<Int, String>(limit: 2), made: [Int] = []
        func value(_ key: Int) -> String { kept.value(for: key) { made.append(key); return "\(key)" } }
        XCTAssertEqual([1, 1, 2, 1, 2].map(value), ["1", "1", "2", "1", "2"])
        XCTAssertEqual(made, [1, 2])
        XCTAssertEqual(value(3), "3")
        XCTAssertEqual(kept.values.count, 1)
        XCTAssertEqual(value(1), "1")
        XCTAssertEqual(made, [1, 2, 3, 1])
    }

    /// The palette's colour is the same `NSColor` in both appearances.
    func testALabelInASystemColourFollowsTheAppearance() {
        let palette = resolve(Theme.system.spec)
        func ink(_ scheme: ColorScheme) -> Int {
            let r = raster(ThemedPillCanvasView(palette: palette, pills: [Pill(label: "WM", position: CGPoint(x: 4, y: 4))],
                                                surfaceAlpha: 0, elevated: false)
                .environment(\.colorScheme, scheme), CGSize(width: 70, height: 40))
            return stride(from: 0, to: r.px.count, by: 4).reduce(0) { $0 + Int(r.px[$1]) - 102 }
        }
        XCTAssertGreaterThan(ink(.dark), 0, "white on grey")
        XCTAssertLessThan(ink(.light), 0, "black on grey")
        XCTAssertGreaterThan(ink(.dark), 0, "white again")
    }

    // MARK: Layers

    /// A canvas in a window, and the layers that hold its pictures.
    @MainActor private final class Shown {
        private final class Model: ObservableObject {
            @Published var pills: [Pill] = []
            @Published var isShown = true
        }
        private struct Root: View {
            @ObservedObject var model: Model
            let palette: ResolvedPalette
            var body: some View {
                ZStack {
                    if model.isShown { ThemedPillCanvasView(palette: palette, pills: model.pills, elevated: false) }
                }
            }
        }
        private let model = Model(), window: NSWindow

        init(_ pills: [Pill], palette: ResolvedPalette) {
            model.pills = pills
            window = NSWindow(contentRect: NSRect(x: -5000, y: -5000, width: 200, height: 60),
                              styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: Root(model: model, palette: palette))
            window.orderBack(nil)
            XCTAssertTrue(reaches { !layers.isEmpty })
        }
        func close() { window.orderOut(nil) }

        func show(_ pills: [Pill], animation: Animation? = nil) {
            withAnimation(animation) { model.pills = pills }
        }
        /// As a host's `if` takes the canvas away.
        func hide(animation: Animation? = nil) {
            withAnimation(animation) { model.isShown = false }
        }
        /// The layers with nothing below them. A caller that keeps them also keeps a new
        /// layer from having the address of an old one.
        var layers: [CALayer] {
            func leaves(_ layer: CALayer) -> [CALayer] {
                (layer.sublayers ?? []).flatMap { $0.sublayers?.isEmpty == false ? leaves($0) : [$0] }
            }
            return leaves(window.contentView!.layer!)
        }
        var picture: Raster { rasterize(window.contentView!) }
    }

    func testEachPictureHasALayerOfItsOwnAndMotionKeepsIt() {
        let first = [Pill(label: "GH", position: CGPoint(x: 20, y: 20)), Pill(label: "GJ", position: CGPoint(x: 100, y: 20))]
        let shown = Shown(first, palette: dracula)
        defer { shown.close() }
        func getsANewLayer(_ pills: [Pill]) -> Bool {
            let before = shown.layers
            shown.show(pills)
            return reaches(within: 10) {
                let after = shown.layers
                return !after.isEmpty && !after.contains { layer in before.contains { $0 === layer } }
            }
        }
        var typed = first
        typed[0].typedCount = 1
        XCTAssertTrue(getsANewLayer(typed), "a key press")
        var moved = typed
        moved[1].transform = CGAffineTransform(translationX: 4, y: 0)
        XCTAssertTrue(getsANewLayer(moved), "the first frame of a motion")

        let layers = shown.layers, frame = shown.picture
        moved[1].transform = CGAffineTransform(translationX: 8, y: 0)
        moved[1].opacity = 0.5
        shown.show(moved)
        XCTAssertTrue(reaches { shown.picture.px != frame.px })
        XCTAssertTrue(shown.layers.elementsEqual(layers) { $0 === $1 }, "the next frame of it")
        XCTAssertTrue(getsANewLayer(typed), "at rest again")
    }

    func testAnAppsAnimationDoesNotFadeThePictures() {
        let a = [Pill(label: "GH", position: CGPoint(x: 20, y: 20))], b = [Pill(label: "WM", position: CGPoint(x: 110, y: 20))]
        let target = Shown(b, palette: dracula), shown = Shown(a, palette: dracula)
        defer { target.close(); shown.close() }
        shown.show(b, animation: .linear(duration: 600))
        XCTAssertTrue(reaches(within: 10) { shown.picture.px == target.picture.px }, "both pictures show")
    }

    /// The transition between the pictures stays inside the view. Where it does not, it is
    /// also the one that takes the view itself away, whatever the host sets on it.
    func testAHostsAnimationStillFadesTheCanvasOut() {
        let pills = [Pill(label: "GH", position: CGPoint(x: 20, y: 20))]
        let cut = Shown(pills, palette: dracula), faded = Shown(pills, palette: dracula)
        defer { cut.close(); faded.close() }
        cut.hide()
        XCTAssertTrue(reaches(within: 10) { cut.layers.isEmpty }, "with no animation it is gone at once")
        faded.hide(animation: .linear(duration: 600))
        runMainLoop(for: 0.2)
        XCTAssertFalse(faded.layers.isEmpty, "it is there for the 600 s of the fade")
    }

    func testOpacityAndHiddenPills() {
        let size = CGSize(width: 80, height: 60)
        func shot(_ opacity: Double) -> Raster {
            raster(ThemedPillCanvasView(palette: dracula, pills: [
                Pill(label: "GH", position: CGPoint(x: 40, y: 30), anchor: .center, opacity: opacity)]), size)
        }
        let whole = CGRect(origin: .zero, size: size)
        let empty = raster(ThemedPillCanvasView(palette: dracula, pills: []), size)
        let full = difference(shot(1), empty, in: whole)
        XCTAssertGreaterThan(full, 5)
        XCTAssertEqual(difference(shot(0.5), empty, in: whole), full / 2, accuracy: full * 0.1)
        XCTAssertEqual(difference(shot(0), empty, in: whole), 0)
    }
}
