// `NSColor(_: HexColor)` in a file that imports Effects AND PaletteKit. The two
// re-export one declaration (ColorBridge). Compiling at all is the proof: with a
// copy in each module, the call below is "ambiguous use of 'init(_:)'".
// HexColorPaletteKitOnlyTests holds the PaletteKit-only file, and
// EffectsTests/ReExportTests the Effects-only one.
import XCTest
import AppKit
import Effects
import PaletteKit

@MainActor
final class HexColorBridgeTests: XCTestCase {
    func testBothImportsSeeOneInitializer() {
        XCTAssertEqual(NSColor(HexColor(0x336699, 0.5)), NSColor(hex: 0x336699, 0.5))
    }
}
