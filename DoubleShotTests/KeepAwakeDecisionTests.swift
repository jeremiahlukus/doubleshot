import XCTest

final class KeepAwakeDecisionTests: XCTestCase {
    private let grace: TimeInterval = 10 * 60
    private let cap: TimeInterval = 45 * 60

    private func holds(_ activity: ClaudeActivity, idle: TimeInterval) -> Bool {
        activity.shouldHold(idle: idle, idleGrace: grace, workingCap: cap)
    }

    func testWorkingHoldsThroughLongSilenceUntilTheCap() {
        XCTAssertTrue(holds(.working, idle: 0))
        XCTAssertTrue(holds(.working, idle: 40 * 60))
        XCTAssertTrue(holds(.working, idle: cap))
        XCTAssertFalse(holds(.working, idle: cap + 1))
    }

    func testWaitingReleasesImmediately() {
        XCTAssertFalse(holds(.waiting, idle: 0))
        XCTAssertFalse(holds(.waiting, idle: 5))
    }

    func testUnknownFallsBackToIdleGrace() {
        XCTAssertTrue(holds(.unknown, idle: grace))
        XCTAssertFalse(holds(.unknown, idle: grace + 1))
    }
}
