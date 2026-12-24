// TestSupport — waits for tests of what happens over time, on a host that may stall.
//
// A loaded host can hold a test back for a second at any line. A wait of 0.3 s then
// ends after one turn of the run loop, before the timer or the frame it was meant
// for, and a longer one only fails less often. So wait for the event itself
// (`reaches`). Where nothing may happen, count what the host did get done: the turns
// of the run loop (`runMainLoop`) or the frames on screen (`FrameClock`).
//
// OUTSIDE `canImport(XCTest)` for the reason RasterProbe.swift gives.

import AppKit
import SwiftUI

/// Runs the main run loop until `condition` holds, and returns whether it did. The
/// limit only ends a test that is broken, so no wait that succeeds comes near it.
@MainActor
package func reaches(within limit: TimeInterval = 60, _ condition: () -> Bool) -> Bool {
    let end = Date().addingTimeInterval(limit)
    while !condition() {
        guard Date() < end else { return false }
        RunLoop.main.run(until: Date().addingTimeInterval(0.005))
    }
    return true
}

/// Runs the main run loop for `seconds` of its own time: as many turns as an idle
/// host makes in them, however long this one takes. On return the main queue has
/// also run every timer that was started before this call and due sooner. Dispatch
/// may fire a timer late by a tenth of its delay, so leave more than that between.
@MainActor
package func runMainLoop(for seconds: TimeInterval) {
    var isDue = false
    DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { isDue = true }
    let turn = 0.01
    for _ in 0 ..< Int((seconds / turn).rounded(.up)) {
        RunLoop.main.run(until: Date().addingTimeInterval(turn))
    }
    precondition(reaches { isDue }, "the main queue does not run here: is the test async?")
}

/// Time counted in the frames that SwiftUI draws: a small view in an unordered window
/// that draws every one. A loaded host can take half a second over two frames, and the
/// last frame of an animation comes that late too. So a test there cannot say "nothing
/// is drawn for half a second", but "nothing is drawn while this draws 30 frames" holds
/// on any host.
@MainActor
package final class FrameClock {
    private final class Count { var frames = 0 }
    private let count = Count()
    private let window: NSWindow

    package init() {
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
    package func stop() { window.contentView = nil }

    /// Runs the main run loop for `frames` frames, and returns whether they came.
    package func pass(_ frames: Int) -> Bool {
        let goal = count.frames + frames
        return reaches { count.frames >= goal }
    }

    /// Whether `draws`, a count of what another view drew, comes to a stop within 300
    /// frames: it stays the same for 30.
    package func seesTheEnd(of draws: () -> Int) -> Bool {
        for _ in 0 ..< 10 {
            let before = draws()
            guard pass(30) else { return false }
            if draws() == before { return true }
        }
        return false
    }
}
