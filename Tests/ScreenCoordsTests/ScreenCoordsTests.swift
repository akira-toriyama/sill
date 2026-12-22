import XCTest
import ScreenCoords

final class ScreenCoordsTests: XCTestCase {

    /// The primary screen is 1440×900.
    private let primaryHeight: CGFloat = 900

    /// Converts there and back, so one call pins both directions.
    private func assertPoint(cg: CGPoint, appKit: CGPoint, line: UInt = #line) {
        XCTAssertEqual(appKitPoint(fromCG: cg, primaryHeight: primaryHeight), appKit, line: line)
        XCTAssertEqual(cgPoint(fromAppKit: appKit, primaryHeight: primaryHeight), cg, line: line)
    }

    private func assertRect(cg: CGRect, appKit: CGRect, line: UInt = #line) {
        XCTAssertEqual(appKitRect(fromCG: cg, primaryHeight: primaryHeight), appKit, line: line)
        XCTAssertEqual(cgRect(fromAppKit: appKit, primaryHeight: primaryHeight), cg, line: line)
    }

    func testPrimaryScreen() {
        assertPoint(cg: CGPoint(x: 0, y: 0), appKit: CGPoint(x: 0, y: 900))
        assertPoint(cg: CGPoint(x: 10, y: 20), appKit: CGPoint(x: 10, y: 880))
        // The screen itself keeps its frame.
        assertRect(cg: CGRect(x: 0, y: 0, width: 1440, height: 900),
                   appKit: CGRect(x: 0, y: 0, width: 1440, height: 900))
        // The bottom edge is at 50 + 200 = 250 from the top, 650 from the bottom.
        assertRect(cg: CGRect(x: 100, y: 50, width: 300, height: 200),
                   appKit: CGRect(x: 100, y: 650, width: 300, height: 200))
    }

    /// 1920×1080 above the primary: CG y is negative, AppKit y is past 900.
    func testScreenAbove() {
        assertRect(cg: CGRect(x: 0, y: -1080, width: 1920, height: 1080),
                   appKit: CGRect(x: 0, y: 900, width: 1920, height: 1080))
        assertPoint(cg: CGPoint(x: 200, y: -1000), appKit: CGPoint(x: 200, y: 1900))
        assertRect(cg: CGRect(x: 200, y: -1000, width: 400, height: 300),
                   appKit: CGRect(x: 200, y: 1600, width: 400, height: 300))
    }

    /// 1920×1080 below the primary: CG y is past 900, AppKit y is negative.
    func testScreenBelow() {
        assertRect(cg: CGRect(x: 0, y: 900, width: 1920, height: 1080),
                   appKit: CGRect(x: 0, y: -1080, width: 1920, height: 1080))
        assertPoint(cg: CGPoint(x: 200, y: 1000), appKit: CGPoint(x: 200, y: -100))
        assertRect(cg: CGRect(x: 200, y: 1000, width: 400, height: 300),
                   appKit: CGRect(x: 200, y: -400, width: 400, height: 300))
    }

    /// 1280×800 to the left, top edges level: x is negative and stays as it is,
    /// and the screen's bottom edge is 100 above the primary's.
    func testScreenToTheLeft() {
        assertRect(cg: CGRect(x: -1280, y: 0, width: 1280, height: 800),
                   appKit: CGRect(x: -1280, y: 100, width: 1280, height: 800))
        assertPoint(cg: CGPoint(x: -1000, y: 30), appKit: CGPoint(x: -1000, y: 870))
        assertRect(cg: CGRect(x: -1000, y: 30, width: 500, height: 400),
                   appKit: CGRect(x: -1000, y: 470, width: 500, height: 400))
    }

    /// A window that crosses from the primary screen to the one above it.
    func testRectAcrossTwoScreens() {
        assertRect(cg: CGRect(x: 300, y: -150, width: 600, height: 400),
                   appKit: CGRect(x: 300, y: 650, width: 600, height: 400))
    }

    func testNullRectStaysNull() {
        XCTAssertTrue(appKitRect(fromCG: .null, primaryHeight: primaryHeight).isNull)
        XCTAssertTrue(cgRect(fromAppKit: .null, primaryHeight: primaryHeight).isNull)
    }
}
