import XCTest
@testable import Dockfold

final class DockPaceTests: XCTestCase {
    private func interval(_ pace: DockPace = DockPace(), at now: TimeInterval = 100, moving: Bool = false, nearby: Bool = false,
                          unseen: Bool = false, visible: Bool = false, autohide: Bool = false) -> TimeInterval {
        pace.interval(at: now, moving: moving, nearby: nearby, unseen: unseen, visible: visible, autohide: autohide)
    }

    func testRestingDockIsCheckedRarely() {
        XCTAssertEqual(interval(visible: true), 2)
        XCTAssertEqual(interval(), 2) // A full-screen Space.
        XCTAssertEqual(interval(autohide: true), 1)
    }

    func testMotionAndANearbyPointerKeepTheirFrameRates() {
        for autohide in [false, true] {
            XCTAssertEqual(interval(moving: true, nearby: true, visible: true, autohide: autohide), 1.0 / 120)
            XCTAssertEqual(interval(nearby: true, visible: true, autohide: autohide), 1.0 / 60)
        }
    }

    func testChangesNothingReportsAreStillPolled() {
        XCTAssertEqual(interval(visible: true, autohide: true), 0.08) // About to hide.
        XCTAssertEqual(interval(unseen: true), 0.08)
        XCTAssertEqual(interval(unseen: true, autohide: true), 0.08)
    }

    func testAWakeWatchesForThreeSeconds() {
        var pace = DockPace()
        pace.wake(at: 100)
        XCTAssertEqual(interval(pace, at: 100, visible: true), 0.08)
        XCTAssertEqual(interval(pace, at: 102.9, autohide: true), 0.08)
        XCTAssertEqual(interval(pace, at: 103, visible: true), 2)
        pace.wake(at: 102)
        XCTAssertEqual(interval(pace, at: 104, visible: true), 0.08)
    }
}
