// A row's icon effect (`ListItem.iconEffect`): what a play draws, on which rows,
// and that the pointer coming onto the row starts one.
import XCTest
import TestSupport
import SwiftUI
import AppKit
import Palette
import PaletteKit
import ThemeKit
@testable import ThemeKitUI

@MainActor
final class ListIconEffectTests: XCTestCase {

    private let theme = resolve(Theme.dracula.spec)
    private let width: CGFloat = 200

    // MARK: - The play

    func testAPlayStartsAndEndsAtRest() {
        for effect in ListIconEffect.allCases {
            for t in [-1, 0, effect.duration, effect.duration + 1] {
                let pose = effect.pose(at: t)
                XCTAssertEqual(pose.scale, 1, accuracy: 1e-9, "\(effect) at \(t)")
                XCTAssertEqual(pose.opacity, 1, accuracy: 1e-9, "\(effect) at \(t)")
            }
        }
    }

    func testBounceMovesTheSizeAndPulseTheOpacity() {
        func poses(_ e: ListIconEffect) -> [(scale: Double, opacity: Double)] {
            stride(from: 0, through: e.duration, by: 0.01).map { e.pose(at: $0) }
        }
        let bounce = poses(.bounce), pulse = poses(.pulse)
        XCTAssertEqual(bounce.map(\.scale).max()!, 1.24, accuracy: 0.005)
        XCTAssertEqual(bounce.map(\.scale).min()!, 0.90, accuracy: 0.005)
        XCTAssertEqual(ListIconEffect.bounce.pose(at: 0.18).scale, 1.24, "the turn itself, between two stretches")
        XCTAssertTrue(bounce.allSatisfy { $0.opacity == 1 })
        XCTAssertEqual(pulse.map(\.opacity).min()!, 0.30, accuracy: 0.001, "the image never goes away")
        XCTAssertTrue(pulse.allSatisfy { $0.scale == 1 })
    }

    /// The words a config file uses.
    func testRawValues() {
        XCTAssertEqual(ListIconEffect(rawValue: "bounce"), .bounce)
        XCTAssertEqual(ListIconEffect(rawValue: "pulse"), .pulse)
    }

    // MARK: - What a frame draws

    private func items(_ effect: ListIconEffect?) -> [ListItem<String>] {
        ["a", "b"].map {
            ListItem(id: $0, image: phosphorImage("square", pt: 18), primary: "Row").animatingIcon(effect)
        }
    }

    private func shot(_ effect: ListIconEffect?, _ preview: ListPreview<String>) -> (px: [UInt8], w: Int, h: Int) {
        let r = rasterizeHosted(ThemedListView(items: items(effect), palette: theme, preview: preview),
                                width: width, height: 60)
        XCTAssertGreaterThan(r.w, 0, "the hosted view produced no bitmap")
        return r
    }

    /// The icon of the row at `row`: how wide its ink is in points, and how far its
    /// strongest pixel is from the background.
    private func icon(_ r: (px: [UInt8], w: Int, h: Int), row: Int) -> (width: CGFloat, strength: Int) {
        let s = CGFloat(r.w) / width
        var lo = Int.max, hi = Int.min, strength = 0
        for y in Int(CGFloat(row) * 30 * s) ..< Int(CGFloat(row + 1) * 30 * s) {
            for x in 0 ..< Int(42 * s) {
                let i = (y * r.w + x) * 4
                let d = (0 ..< 3).map { abs(Int(r.px[i + $0]) - Int(r.px[$0])) }.max()!
                strength = max(strength, d)
                if d > 24 { lo = min(lo, x); hi = max(hi, x) }
            }
        }
        return (hi < lo ? 0 : CGFloat(hi - lo + 1) / s, strength)
    }

    /// The seconds into a play at which it is farthest from rest.
    private func peak(_ e: ListIconEffect) -> FrozenFrame {
        .seconds(stride(from: 0, through: e.duration, by: 0.01).max {
            func away(_ t: Double) -> Double { let p = e.pose(at: t); return abs(p.scale - 1) + abs(p.opacity - 1) }
            return away($0) < away($1)
        }!)
    }

    func testTheHoveredRowsIconIsDrawnInItsPose() {
        let rest = icon(shot(nil, ListPreview().hovering("a")), row: 0)
        XCTAssertGreaterThan(rest.width, 10)

        let bounce = shot(.bounce, ListPreview().hovering("a").holdingIconEffect(at: peak(.bounce)))
        XCTAssertGreaterThan(icon(bounce, row: 0).width, rest.width + 1)
        XCTAssertEqual(icon(bounce, row: 1).width, rest.width, "the other row rests")

        let pulse = shot(.pulse, ListPreview().hovering("a").holdingIconEffect(at: peak(.pulse)))
        XCTAssertLessThan(icon(pulse, row: 0).strength, rest.strength * 8 / 10)
        XCTAssertEqual(icon(pulse, row: 1).strength, rest.strength, "the other row rests")
    }

    /// An effect that is not playing draws the row byte for byte as without one.
    func testAnEffectAtRestDrawsNothing() {
        let plain = shot(nil, ListPreview().hovering("a"))
        for effect in ListIconEffect.allCases {
            XCTAssertEqual(shot(effect, ListPreview().hovering("a")).px, plain.px, "\(effect)")
        }
    }

    // MARK: - What starts a play

    @Observable final class Pointer { var row: String?; var highlight: String? }

    /// One live row in an unordered window, its pointer driven by hand.
    private struct Row: View {
        let pointer: Pointer
        let style: ThemedListStyle
        let theme: ResolvedPalette
        var body: some View {
            ThemedListRow(item: ListItem(id: "a", image: phosphorImage("square", pt: 18), primary: "Row")
                              .animatingIcon(.bounce),
                          metrics: style.metrics, style: style, palette: theme, isSelected: false,
                          isHighlighted: pointer.highlight == "a", isHovered: pointer.row == "a")
        }
    }

    /// The widest the icon gets while `change` takes effect.
    private func widest(reduceMotion: Bool = false, hosted: Bool = false,
                        _ change: (Pointer) -> Void) -> (rest: CGFloat, widest: CGFloat) {
        var style = ThemedListStyle()
        style.highlightStyle = .outline        // no fill to read as ink
        style.hosted = hosted
        style.highlightFollowsHover = hosted
        let pointer = Pointer()
        let host = NSHostingView(rootView: Row(pointer: pointer, style: style, theme: theme)
            .frame(width: width, height: 30).background(Color.black)
            .environment(\._accessibilityReduceMotion, reduceMotion))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: 30),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        host.frame = NSRect(x: 0, y: 0, width: width, height: 30)
        window.contentView = host
        defer { window.contentView = nil }
        func measure() -> CGFloat {
            guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return 0 }
            host.cacheDisplay(in: host.bounds, to: rep)
            let s = CGFloat(rep.pixelsWide) / width
            // Between the cursor ring (1.5 pt in) and the title (from x = 44).
            let xs = (Int(5 * s) ..< Int(42 * s)).filter { x in
                (Int(4 * s) ..< Int(26 * s)).contains { (rep.colorAt(x: x, y: $0)?.brightnessComponent ?? 0) > 0.3 }
            }
            return xs.isEmpty ? 0 : CGFloat(xs.last! - xs.first! + 1) / s
        }
        func run(_ seconds: TimeInterval) -> CGFloat {
            let deadline = Date().addingTimeInterval(seconds)
            var most: CGFloat = 0
            while Date() < deadline {
                RunLoop.main.run(until: Date().addingTimeInterval(0.02))
                most = max(most, measure())
            }
            return most
        }
        let rest = run(0.2)
        change(pointer)
        return (rest, run(ListIconEffect.bounce.duration + 0.2))
    }

    func testThePointerComingOntoTheRowPlays() {
        let r = widest { $0.row = "a" }
        XCTAssertGreaterThan(r.rest, 10)
        XCTAssertGreaterThan(r.widest, r.rest + 1)
    }

    func testAHostedRowPlaysWhenTheFollowingHighlightArrives() {
        let r = widest(hosted: true) { $0.highlight = "a" }
        XCTAssertGreaterThan(r.widest, r.rest + 1)
    }

    /// A keyboard cursor on a list that hears of the pointer itself is not a hover.
    func testAHighlightAloneDoesNotPlay() {
        let r = widest { $0.highlight = "a" }
        XCTAssertEqual(r.widest, r.rest)
    }

    func testReduceMotionPlaysNothing() {
        let r = widest(reduceMotion: true) { $0.row = "a" }
        XCTAssertEqual(r.widest, r.rest)
    }
}
