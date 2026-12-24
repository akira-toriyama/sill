// TestSupport — waits for tests of what happens over time, on a host that may stall.
//
// A loaded host can hold a test back for a second at any line. A wait of 0.3 s then
// ends after one turn of the run loop, before the timer or the frame it was meant
// for, and a longer one only fails less often. So wait for the event itself
// (`reaches`). Where nothing may happen, count what the host did get done: the turns
// of the run loop (`runMainLoop`).
//
// OUTSIDE `canImport(XCTest)` for the reason RasterProbe.swift gives.

import AppKit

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
