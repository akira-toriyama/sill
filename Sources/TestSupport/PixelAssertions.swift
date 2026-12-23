// TestSupport — the comparison for two `ImageRenderer` rasters that must show
// the same picture. Gated on `canImport(XCTest)` for the reason
// ColorAssertions.swift gives.

#if canImport(XCTest)
import XCTest

/// Assert that two rasters show the same picture: the same number of bytes, and
/// no channel more than one 8-bit level apart.
///
/// Do not compare the bytes themselves. `ImageRenderer` does not give one view
/// the same bytes every time: after a few renders in a process, 7 to 42 channel
/// values move by one level and then stay. That happened between the 2nd and
/// the 21st render, so two renders in a row can fall on both sides of it
/// (measured on macOS 26.7.3 with the button, chip, checkbox and tool bar).
/// `rasterizeHosted` gave the same bytes in all of 30 renders.
public func assertSamePicture(_ a: [UInt8], _ b: [UInt8], _ msg: String = "",
                              file: StaticString = #filePath, line: UInt = #line) {
    guard a.count == b.count else {
        return XCTFail("\(a.count) bytes against \(b.count): \(msg)", file: file, line: line)
    }
    var apart = 0, worst = 0
    for (x, y) in zip(a, b) where x != y {
        let d = abs(Int(x) - Int(y))
        worst = max(worst, d)
        if d > 1 { apart += 1 }
    }
    XCTAssertEqual(apart, 0, "channels more than one level apart (the widest by \(worst)): \(msg)",
                   file: file, line: line)
}
#endif
