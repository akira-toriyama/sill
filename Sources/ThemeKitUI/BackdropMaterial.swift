// ThemeKitUI — the window shell's blurred background (AppKit floor 2, t-b0qv).
//
// `ThemedBackdropView` puts this behind its fill when the palette carries a
// `vibrancyMaterial`. It blurs what is BEHIND THE WINDOW: the desktop, and other
// apps' windows. Over a clear shell SwiftUI's `Material` blurs that too, but in its
// own thin-to-thick scale: it cannot draw AppKit's semantic materials (`.menu`,
// `.hudWindow`, `.sidebar`), and `.menu` is what makes the `system` theme read as a
// native menu. Both were captured side by side over one striped window (macOS 26
// VM, 2026-12-22): `.ultraThinMaterial` and `.regularMaterial` keep the stripes'
// yellow, `.menu` washes it to a pale beige.
//
// Internal on purpose: `ThemedBackdropView` is the one way to it, so an app gets a
// blur by handing a palette over, never by building an `NSVisualEffectView`.

import SwiftUI
import AppKit

/// A behind-window material cut to `shape`.
struct BackdropMaterial<S: Shape>: NSViewRepresentable {
    let material: NSVisualEffectView.Material
    let shape: S

    func makeNSView(context: Context) -> BackdropMaterialNSView {
        let v = BackdropMaterialNSView()
        v.blendingMode = .behindWindow
        // The default follows the window's active state, and the apps that float a
        // shell are `.accessory`: never active, so the material would stay off.
        v.state = .active
        return v
    }

    func updateNSView(_ v: BackdropMaterialNSView, context: Context) {
        v.material = material
        v.outline = { shape.path(in: $0).cgPath }
    }
}

/// The effect view, cut to an outline that follows its size.
///
/// The cut is `maskImage`, not the layer's corner radius: the window server draws a
/// behind-window blur, and with the radius alone a rounded panel showed a
/// faint square edge.
final class BackdropMaterialNSView: NSVisualEffectView {
    /// The outline for a given bounds, in SwiftUI's space (top-left origin, +y down).
    var outline: ((CGRect) -> CGPath)? { didSet { cut() } }
    private var cutPath: CGPath?

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        cut()
    }

    /// Redraw the mask, only when the outline changed: an animated theme updates
    /// this view on every frame with the same shape at the same size.
    private func cut() {
        guard let outline, bounds.width > 0, bounds.height > 0 else { return }
        let path = outline(CGRect(origin: .zero, size: bounds.size))
        guard path != cutPath else { return }
        cutPath = path
        maskImage = NSImage(size: bounds.size, flipped: true) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.setFillColor(.black)
            ctx.addPath(path)
            ctx.fillPath()
            return true
        }
    }

    /// The backdrop is a picture: a click belongs to the SwiftUI surface over it.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
