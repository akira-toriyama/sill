// ThemeKitUI — the standalone list's SECONDARY-CLICK seam
// (`ThemedListView.onSecondaryClick(_:)`).
//
// SwiftUI has no secondary-click gesture on macOS: `onTapGesture` and
// `SpatialTapGesture` take the primary button only, and `.contextMenu` opens a
// NATIVE `NSMenu`, not a themed one. So each row carries an AppKit gesture
// recognizer for the right mouse-down, attached through SwiftUI's own bridge
// (`NSGestureRecognizerRepresentable`). SwiftUI hit-tests it as it does the
// row's tap, so the target is the row that the click lands on.
//
// The target must not come from the rows' hover, as it once did. macOS 27 ends
// every hover in a hosting view when typing hides the cursor, and starts none
// until the cursor shows again: a right-click after a typed filter found no
// hovered row and reported nothing. macOS 26 keeps the hover while the cursor
// is hidden. Measured on 27.3 and 26.5, 2026-12-28 (projects t-v2by).
//
// A host's own monitors (a shell's outside-click dismiss, say) still see the
// event: local monitors run before any recognizer. A `hosted` list (combo /
// menu) carries no recognizer — its host owns the mouse.

import AppKit
import SwiftUI

/// Recognizes a right mouse-down, and nothing else: the left button stays with
/// the row's tap and drag.
final class SecondaryPressRecognizer: NSGestureRecognizer {
    /// Where the last press landed, in AppKit global screen coordinates.
    private(set) var screenPoint = CGPoint.zero

    override func rightMouseDown(with event: NSEvent) {
        screenPoint = event.window.map { $0.convertPoint(toScreen: event.locationInWindow) }
            ?? NSEvent.mouseLocation
        state = .recognized
    }
}

/// A right mouse-down on the view it is attached to: `action(screenPoint)`.
///
/// `action` nil turns the recognizer off, and the gesture stays attached. A row
/// has one modifier chain with and without the seam, so a host that attaches
/// the seam later does not make SwiftUI rebuild its rows (the reason
/// `RowPointer` gives for its own branch-free body).
struct SecondaryPress: NSGestureRecognizerRepresentable {
    let action: ((CGPoint) -> Void)?

    func makeNSGestureRecognizer(context: Context) -> SecondaryPressRecognizer {
        let recognizer = SecondaryPressRecognizer()
        recognizer.isEnabled = action != nil
        return recognizer
    }

    func updateNSGestureRecognizer(_ recognizer: SecondaryPressRecognizer, context: Context) {
        recognizer.isEnabled = action != nil
    }

    func handleNSGestureRecognizerAction(_ recognizer: SecondaryPressRecognizer, context: Context) {
        guard recognizer.state == .ended else { return }
        action?(recognizer.screenPoint)
    }
}
