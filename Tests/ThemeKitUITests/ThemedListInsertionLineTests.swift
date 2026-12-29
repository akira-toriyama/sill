// The line of a drop between two rows is ONE view of the list (projects t-jjss).
//
// While each row drew the line of its own edge, a line that moved was one view that
// went and another that came. macOS 27 takes the layer of the view that went out of
// the layer tree later than it puts the other in, and what it sent to the window
// server in between had both: 57 of 187 commits of a drag that scrolls the list
// (27.3.1), and 60 of 156 frames of that drag in wand's tome (27.3). No picture that
// the process draws of itself shows it, so these cases hold what makes it impossible:
// the line has one layer, which stays the same one wherever the line goes.
//
// (CI-only: XCTest needs a full Xcode.)
import XCTest
import TestSupport
import SwiftUI
import AppKit
import ListCore
import Palette
import PaletteKit
@testable import ThemeKitUI

@MainActor
final class ThemedListInsertionLineTests: XCTestCase {

    private let theme = resolve(Theme.dracula.spec)
    private let width: CGFloat = 300
    private let height: CGFloat = 200
    /// A row of the compact density.
    private let row: CGFloat = 26

    private struct Host: View {
        let items: [ListItem<Int>]
        let theme: ResolvedPalette
        var body: some View {
            var style = ThemedListStyle()
            style.density = .compact
            style.draggable = true
            style.dragMode = .reorderBetween
            style.showsScrollIndicators = false
            return ThemedListView<Int>(items: items, highlight: .constant(nil), style: style, palette: theme)
        }
    }

    private func bench(_ items: [ListItem<Int>]) -> OffscreenWindow {
        let window = OffscreenWindow(Host(items: items, theme: theme), width: width, height: height)
        addTeardownBlock { @MainActor in window.close() }
        return window
    }

    private func rows(_ count: Int, headerEvery section: Int? = nil) -> [ListItem<Int>] {
        (0 ..< count).map { i in
            if let section, i % section == 0 {
                return ListItem<Int>(id: i, primary: "Section \(i)", kind: .sectionHeader())
            }
            return ListItem<Int>(id: i, primary: "Row \(i)")
        }
    }

    /// The layers that draw an insertion line, with where each is in the window: as high
    /// as the line, and most of the list wide. Nothing else of this list is.
    private func lines(_ window: OffscreenWindow) -> [(layer: CALayer, y: CGFloat)] {
        var found: [(CALayer, CGFloat)] = []
        func walk(_ layer: CALayer, _ origin: CGPoint) {
            guard !layer.isHidden, layer.opacity > 0 else { return }
            let frame = layer.frame.offsetBy(dx: origin.x, dy: origin.y)
            if abs(frame.height - 2) < 0.01, frame.width > width * 2 / 3 { found.append((layer, frame.minY)) }
            for sub in layer.sublayers ?? [] {
                walk(sub, CGPoint(x: frame.minX - layer.bounds.minX, y: frame.minY - layer.bounds.minY))
            }
        }
        if let root = window.view.layer { walk(root, .zero) }
        return found
    }

    /// Drag to `y` and return the line that shows then.
    private func line(_ window: OffscreenWindow, draggedTo y: CGFloat,
                      file: StaticString = #filePath, line: UInt = #line) throws -> (layer: CALayer, y: CGFloat) {
        window.drag(to: CGPoint(x: 200, y: y))
        window.settle()
        let now = lines(window)
        XCTAssertEqual(now.count, 1, "the lines with the pointer at \(y)", file: file, line: line)
        return try XCTUnwrap(now.first, file: file, line: line)
    }

    func testTheLineIsTheSameLayerInEveryGap() throws {
        let window = bench(rows(20))
        window.press(CGPoint(x: 200, y: row * 1.5))                    // row 1
        let first = try line(window, draggedTo: row * 3 + 4)
        var places: Set<CGFloat> = [first.y]
        for gap in [4, 5, 6, 4, 3] {
            let now = try line(window, draggedTo: row * CGFloat(gap) + 4)
            XCTAssertTrue(now.layer === first.layer, "the line before row \(gap) is another layer")
            XCTAssertEqual(now.y, row * CGFloat(gap), accuracy: 0.5)
            places.insert(now.y)
        }
        XCTAssertEqual(places.count, 4, "the line did not move, so this proves nothing")
    }

    /// The same where the list scrolls under the pointer, and the rows of the gap are
    /// new ones each time: that is the drag that showed two lines.
    func testTheLineIsTheSameLayerWhileTheListScrolls() throws {
        let window = bench(rows(60, headerEvery: 30))
        window.press(CGPoint(x: 200, y: row * 1.5))                    // row 1
        let first = try line(window, draggedTo: 120)
        var places: Set<CGFloat> = []                                  // in the content, which scrolls
        for step in 0 ..< 12 {
            let now = try line(window, draggedTo: height - (step.isMultiple(of: 2) ? 4 : 2))
            XCTAssertTrue(now.layer === first.layer, "the line is another layer after \(step + 1) steps at the edge")
            places.insert(now.layer.frame.minY)
        }
        XCTAssertGreaterThan(places.count, 3, "the list did not scroll, so this proves nothing")
    }
}
