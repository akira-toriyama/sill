import AppKit
import SwiftUI
import TestSupport

/// An effect view in an unordered window, as in AnimatedBorderRestTests, and the number
/// of times it was drawn.
@MainActor
final class LiveEffect {
    /// Makes the view. The view must call `drawn` once per draw: the closure that places
    /// the effect does, because the view asks it on every draw.
    typealias Make = (_ drawn: @escaping () -> Void) -> any View

    private final class Counter { var draws = 0 }
    private let counter = Counter()
    private let window: NSWindow
    private let host: NSHostingView<AnyView>
    private let side: CGFloat = 60

    init(_ make: Make) {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: side, height: side),
                          styleMask: [.borderless], backing: .buffered, defer: false)
        host = NSHostingView(rootView: AnyView(EmptyView()))
        window.contentView = host
        show(make)
    }

    func show(_ make: Make) {
        let view = make { [counter] in counter.draws += 1 }
        // Reduce Motion is on on the hosted runner, and would stop the clock.
        host.rootView = AnyView(AnyView(view).frame(width: side, height: side)
            .environment(\._accessibilityReduceMotion, false))
        host.layoutSubtreeIfNeeded()
    }

    /// Out of its window the view stops. Ordered out, it would tick on.
    func close() { window.contentView = nil }

    /// Whether the view goes on to draw `times` more times.
    func draws(_ times: Int) -> Bool {
        let goal = counter.draws + times
        return reaches { counter.draws >= goal }
    }

    func rests(by clock: FrameClock) -> Bool { clock.seesTheEnd { counter.draws } }

    var picture: [UInt8] { rasterize(host).px }
    var isBlank: Bool { !picture.contains { $0 != 0 } }
}
