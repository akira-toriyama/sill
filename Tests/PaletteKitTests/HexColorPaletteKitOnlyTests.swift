// `NSColor(_: HexColor)` in a file that imports PaletteKit and NOT Effects.
// Keep Effects out of the imports: compiling without it is the proof that
// PaletteKit re-exports ColorBridge (Package.swift turns MemberImportVisibility
// on for this target, so a module nobody imports here cannot supply the member).
import XCTest
import AppKit
import Palette
import PaletteKit

@MainActor
final class HexColorPaletteKitOnlyTests: XCTestCase {
    func testPaletteKitAloneSuppliesTheInitializer() {
        XCTAssertEqual(NSColor(HexColor(0x336699, 0.5)), NSColor(hex: 0x336699, 0.5))
    }
}
