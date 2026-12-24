import AppKit
import SwiftUI
import TestSupport

/// Time counted in the frames that SwiftUI draws: a small view in an unordered window
/// that draws every one. A loaded host can take half a second over two frames, and the
/// last frame of an animation comes that late too. So a test there cannot say "nothing
/// is drawn for half a second", but "nothing is drawn while this draws 30 frames" holds
/// on any host. It ticks under Reduce Motion too, which is on in the CI runners.
@MainActor
final class FrameClock {
    private final class Count { var frames = 0 }
    private let count = Count()
    private let window: NSWindow

    init() {
        let side: CGFloat = 20
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: side, height: side),
                          styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = NSHostingView(rootView: TimelineView(.animation) { [count] timeline in
            Canvas { ctx, _ in
                count.frames += 1
                let x = timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1)
                ctx.fill(Path(CGRect(x: x * side, y: 0, width: 1, height: side)), with: .color(.red))
            }
        }.frame(width: side, height: side))
    }

    /// Ordered out, the view would draw on.
    func stop() { window.contentView = nil }

    /// Runs the main run loop for `frames` frames, and returns whether they came.
    func pass(_ frames: Int) -> Bool {
        let goal = count.frames + frames
        return reaches { count.frames >= goal }
    }

    /// Whether `draws`, a count of what another view drew, comes to a stop within 90
    /// frames: it stays the same for 30. More frames would let a clock run on for seconds
    /// after a flash, and a loaded host draws fewer of them in the same time, not more.
    func seesTheEnd(of draws: () -> Int) -> Bool {
        for _ in 0 ..< 3 {
            let before = draws()
            guard pass(30) else { return false }
            if draws() == before { return true }
        }
        return false
    }
}
