// ColorBridge — the one `HexColor` → `NSColor` initializer.
//
// `Effects` and `PaletteKit` both re-export this module, so a file that imports
// either one, or both, sees a single `NSColor(_: HexColor)`. A public copy in
// each of them makes the call ambiguous in a file that imports both. A copy in
// `Effects` alone is out of reach of a file that imports only `PaletteKit` and
// builds with `MemberImportVisibility`.

#if canImport(AppKit)
import AppKit
import Palette

public extension NSColor {
    /// The sRGB color a pure `HexColor` (rgb + alpha) names.
    convenience init(_ hex: HexColor) {
        self.init(srgbRed: CGFloat(hex.r), green: CGFloat(hex.g),
                  blue: CGFloat(hex.b), alpha: CGFloat(hex.alpha))
    }
}
#endif
