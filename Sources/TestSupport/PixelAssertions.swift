// TestSupport — the comparison for two rasters that must show the same picture.
// Gated on `canImport(XCTest)` for the reason ColorAssertions.swift gives.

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
    let (apart, widest) = pixelsApart(a, b)
    XCTAssertEqual(apart, 0, "pixels more than one level apart (the widest by \(widest)): \(msg)",
                   file: file, line: line)
}

/// How many pixels of two rasters of one size are more than one 8-bit level
/// apart in some channel, and the widest difference of a channel.
func pixelsApart(_ a: [UInt8], _ b: [UInt8]) -> (count: Int, widest: Int) {
    guard a != b else { return (0, 0) }
    var count = 0, widest = 0
    a.withUnsafeBytes { a in
        b.withUnsafeBytes { b in
            // Whole pixels first: in a debug build, looking at every channel of
            // an 1800 × 1200 picture took 5 times as long (2.7 s against 0.5 s).
            let (aPixels, bPixels) = (a.bindMemory(to: UInt32.self), b.bindMemory(to: UInt32.self))
            for pixel in aPixels.indices where aPixels[pixel] != bPixels[pixel] {
                var most = 0
                for i in pixel * 4..<pixel * 4 + 4 { most = max(most, abs(Int(a[i]) - Int(b[i]))) }
                if most > 1 { count += 1 }
                widest = max(widest, most)
            }
        }
    }
    return (count, widest)
}
#endif
