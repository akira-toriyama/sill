// `GridLayout.gap` and `GridLayout.padding` are what a host computes a cell's size
// from before the grid is on screen (facet's overview grid does), so they have to be
// the spacing the cells are really laid out with.
//
// (CI-only: XCTest needs a full Xcode.)
import XCTest
import TestSupport
import SwiftUI
@testable import PaletteKit
import ThemeKitUI

@MainActor
final class GridLayoutTests: XCTestCase {

    private func cells(_ axis: Axis) -> [Int: CGRect] {
        var frames: [Int: CGRect] = [:]
        let grid = ThemedGridView(Array(0..<4), id: \.self, layout: .fixed(columns: 2), axis: axis,
                                  aspectRatio: 1, palette: pal) { id, _ in
            GeometryReader { geo in
                let _ = frames[id] = geo.frame(in: .global)
                Color.clear
            }
        }
        _ = rasterizeHosted(grid.fitsViewport(), width: 300, height: 300)
        return frames
    }

    func testThePublishedSpacingIsWhatTheCellsAreLaidOutWith() throws {
        for axis in [Axis.vertical, .horizontal] {
            let frames = cells(axis)
            let first = try XCTUnwrap(frames[0]), last = try XCTUnwrap(frames[3])
            XCTAssertEqual(first.origin, CGPoint(x: GridLayout.padding, y: GridLayout.padding), "\(axis)")
            XCTAssertEqual(last.minX - first.maxX, GridLayout.gap, accuracy: 0.01, "\(axis)")
            XCTAssertEqual(last.minY - first.maxY, GridLayout.gap, accuracy: 0.01, "\(axis)")
            XCTAssertEqual(300 - last.maxX, GridLayout.padding, accuracy: 0.01, "\(axis)")
        }
    }
}
