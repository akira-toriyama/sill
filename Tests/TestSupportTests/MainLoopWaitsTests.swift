import XCTest
@testable import TestSupport

@MainActor
final class MainLoopWaitsTests: XCTestCase {
    func testARunOutlastsAStallAndTheTimersDueSooner() {
        var fired = false
        DispatchQueue.main.async { Thread.sleep(forTimeInterval: 0.5) }        // the stall
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { fired = true }
        runMainLoop(for: 0.2)
        XCTAssertTrue(fired)
    }
}
