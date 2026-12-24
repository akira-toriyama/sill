// TestSupport — one picture before and after a change. Gated on
// `canImport(XCTest)` for the reason ColorAssertions.swift gives.

#if canImport(XCTest)
import AppKit
import XCTest

/// Compare a picture with the one that the same test drew before a change. The
/// environment says which of the two runs this is:
///
/// - `RENDER_OUT=<dir>` writes the picture to `<dir>/<name>.png`.
/// - `RENDER_BASE=<dir>` compares it with `<dir>/<name>.png`: the same size, and
///   no pixel more than one 8-bit level apart, for the reason `assertSamePicture`
///   gives. Each picture reports the number of pixels apart and the widest
///   difference. A missing file is a failure.
///
/// Run the test in a worktree of `main` (copy it there if `main` does not have
/// it), then on the branch, on one machine:
///
///     RENDER_OUT=/path/to/before swift test --filter LookTests
///     RENDER_BASE=/path/to/before swift test --filter LookTests
///
/// The picture comes from `render` (a SwiftUI view, or a closure that draws in
/// a `CGContext`), `rasterizeHosted` (a SwiftUI view that `render` cannot draw)
/// or `rasterize` (an `NSView`). One with nothing drawn in it fails in every
/// run, because two blank pictures are the same. With neither variable that is
/// the only check, so the test can stay in the suite.
///
/// **Stop the clock of a picture that moves.** The two runs draw at two times,
/// so give the view a fixed time and a fixed seed (`frozen:`, a `preview…`
/// override, the app's own clock). A cycling colour or a pop-in that reads the
/// real time differs in every run.
public func comparePicture(_ name: String, _ picture: Raster,
                           file: StaticString = #filePath, line: UInt = #line) {
    func directory(_ key: String) -> URL? {
        ProcessInfo.processInfo.environment[key].map { URL(filePath: $0, directoryHint: .isDirectory) }
    }
    comparePicture(name, picture, out: directory("RENDER_OUT"), base: directory("RENDER_BASE"),
                   file: file, line: line)
}

func comparePicture(_ name: String, _ picture: Raster, out: URL?, base: URL?,
                    file: StaticString = #filePath, line: UInt = #line) {
    func fail(_ problem: String) { XCTFail("\(name): \(problem)", file: file, line: line) }
    guard picture.px.contains(where: { $0 != 0 }) else {
        return fail("nothing is drawn: \(picture.w) × \(picture.h) pixels, all transparent")
    }
    if let base, base.standardizedFileURL == out?.standardizedFileURL {
        return fail("RENDER_OUT and RENDER_BASE are one directory, so the next run would compare with itself")
    }
    // The comparison first: a failure must not keep the new picture from being written.
    if let base {
        let png = base.appending(path: "\(name).png")
        let before = Raster(png: png)
        if before.px.isEmpty {
            fail("no picture to compare with at \(png.path)")
        } else if (before.w, before.h) != (picture.w, picture.h) {
            fail("\(picture.w) × \(picture.h) pixels, and \(before.w) × \(before.h) before")
        } else {
            let (apart, widest) = pixelsApart(before.px, picture.px)
            let report = "\(apart) of \(picture.w * picture.h) pixels apart, the widest difference \(widest) of 255"
            if apart == 0 { print("\(name): \(report)") } else { fail(report) }
        }
    }
    if let out {
        do { try picture.write(png: out.appending(path: "\(name).png")) }
        catch { fail("not written: \(error.localizedDescription)") }
    }
}

extension Raster {
    /// Empty for a file that is missing or is not a picture.
    init(png: URL) {
        self.init((try? Data(contentsOf: png)).flatMap(NSBitmapImageRep.init(data:))?.cgImage)
    }

    /// The PNG holds straight alpha, and `init(png:)` gives the same bytes back:
    /// PictureComparisonTests measures every pair of a channel and an alpha.
    func write(png: URL) throws {
        let image = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                            provider: CGDataProvider(data: Data(px) as CFData)!,
                            decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
        try FileManager.default.createDirectory(at: png.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!.write(to: png)
    }
}
#endif
