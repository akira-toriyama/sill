import AppKit
import SwiftUI
import XCTest
@testable import TestSupport

@MainActor
final class PictureComparisonTests: XCTestCase {
    private var before: URL!

    override func setUp() async throws {
        before = FileManager.default.temporaryDirectory.appending(path: "PictureComparisonTests-\(UUID())")
    }
    override func tearDown() async throws { try? FileManager.default.removeItem(at: before) }

    /// A grey square of `side` pixels, with one pixel `levels` brighter.
    private func grey(_ side: Int = 8, brighter levels: UInt8 = 0) -> Raster {
        render(width: CGFloat(side), height: CGFloat(side), scale: 1) {
            let (bytes, row) = ($0.data!.assumingMemoryBound(to: UInt8.self), $0.bytesPerRow)
            for y in 0..<side {
                for x in 0..<side {
                    for c in 0..<4 { bytes[y * row + x * 4 + c] = c == 3 ? 255 : 100 }
                }
            }
            bytes[3 * row + 5 * 4 + 1] += levels
        }
    }

    private func write(_ picture: Raster, as name: String = "square") {
        comparePicture(name, picture, out: before, base: nil)
    }

    private func assertFails(_ problem: String, _ compare: () -> Void) {
        let options = XCTExpectedFailure.Options()
        options.issueMatcher = { $0.compactDescription.contains(problem) }
        XCTExpectFailure(problem, options: options, failingBlock: compare)
    }

    func testOneLevelApartIsTheSamePicture() {
        write(grey())
        comparePicture("square", grey(), out: nil, base: before)
        comparePicture("square", grey(brighter: 1), out: nil, base: before)
    }

    func testOnePixelTwoLevelsApartFails() {
        write(grey())
        assertFails("square: 1 of 64 pixels apart, the widest difference 2 of 255") {
            comparePicture("square", grey(brighter: 2), out: nil, base: before)
        }
    }

    func testAnotherSizeFails() {
        write(grey())
        assertFails("square: 9 × 9 pixels, and 8 × 8 before") {
            comparePicture("square", grey(9), out: nil, base: before)
        }
    }

    func testNothingToCompareWithFails() throws {
        write(grey())
        assertFails("circle: no picture to compare with at \(before.path)/circle.png") {
            comparePicture("circle", grey(), out: nil, base: before)
        }
        try Data("not a picture".utf8).write(to: before.appending(path: "square.png"))
        assertFails("square: no picture to compare with") {
            comparePicture("square", grey(), out: nil, base: before)
        }
    }

    /// Two blank pictures are the same: a trail drawn outside its view passed.
    func testABlankPictureFails() {
        for size in [0, 8] as [CGFloat] {
            let blank = size == 0 ? Raster(nil) : render(width: size, height: size) { _ in }
            assertFails("square: nothing is drawn") {
                comparePicture("square", blank, out: before, base: nil)
            }
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: before.path))
    }

    /// Its next run would find its own picture and pass.
    func testOneDirectoryForBothFails() {
        write(grey())
        assertFails("one directory") { comparePicture("square", grey(), out: before, base: before) }
    }

    /// A variable that is not read would compare nothing and pass.
    func testTheEnvironmentNamesTheDirectories() {
        // The rest of the run reads the caller's own values.
        let given = ["RENDER_OUT", "RENDER_BASE"].map { ($0, ProcessInfo.processInfo.environment[$0]) }
        defer { for (key, value) in given { if let value { setenv(key, value, 1) } else { unsetenv(key) } } }
        unsetenv("RENDER_BASE")
        setenv("RENDER_OUT", before.path, 1)
        comparePicture("square", grey())
        unsetenv("RENDER_OUT")
        setenv("RENDER_BASE", before.path, 1)
        comparePicture("square", grey())
        assertFails("pixels apart") { comparePicture("square", grey(brighter: 2)) }
    }

    func testAPictureThatFailsIsStillWritten() {
        write(grey())
        let after = before.appending(path: "after")
        assertFails("pixels apart") {
            comparePicture("square", grey(brighter: 9), out: after, base: before)
        }
        XCTAssertEqual(Raster(png: after.appending(path: "square.png")).px, grey(brighter: 9).px)
    }

    /// Every alpha with every channel value that it can hold. A byte that moved
    /// here would add to the one level that the comparison allows.
    func testAPNGKeepsEveryByte() throws {
        let all = render(width: 256, height: 256, scale: 1) {
            let (bytes, row) = ($0.data!.assumingMemoryBound(to: UInt8.self), $0.bytesPerRow)
            for alpha in 0..<256 {
                for value in 0...alpha {
                    let i = alpha * row + value * 4
                    (bytes[i], bytes[i + 1]) = (UInt8(value), UInt8(alpha - value))
                    (bytes[i + 2], bytes[i + 3]) = (UInt8(value / 2), UInt8(alpha))
                }
            }
        }
        let file = before.appending(path: "all.png")
        try all.write(png: file)
        XCTAssertEqual(all.px[(200 * 256 + 150) * 4..<(200 * 256 + 151) * 4], [150, 50, 75, 200])
        let (apart, widest) = pixelsApart(all.px, Raster(png: file).px)
        XCTAssertEqual(apart, 0)
        XCTAssertEqual(widest, 0)
    }

    /// A drawing at the top left, y up and y down, through the context and
    /// through AppKit's current one.
    func testAClosureDrawsInPoints() {
        let up = render(width: 20, height: 10) {
            $0.setFillColor(.init(srgbRed: 1, green: 0, blue: 0, alpha: 1))
            $0.fill(CGRect(x: 0, y: 6, width: 4, height: 4))
        }
        let down = render(width: 20, height: 10, flipped: true) { _ in
            NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1).setFill()
            NSBezierPath(rect: NSRect(x: 0, y: 0, width: 4, height: 4)).fill()
        }
        XCTAssertEqual([up.w, up.h], [40, 20])
        XCTAssertEqual(up.at(dpx(3), dpx(3)).r, 1)
        XCTAssertEqual(up.at(dpx(3), dpx(5)).a, 0)
        assertSamePicture(up.px, down.px)
    }
}
