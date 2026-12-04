import XCTest

final class BudgetTests: XCTestCase {
    private var url: URL!

    override func setUp() {
        url = FileManager.default.temporaryDirectory
            .appendingPathComponent("doubleshot-budget-\(UUID().uuidString)/usage-budget.json")
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
    }

    private func writeFile(_ json: String) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(json.utf8).write(to: url)
    }

    func testMissingFileLoadsDefaults() {
        XCTAssertEqual(Budget.load(from: url), Budget(dailyLimit: 50, thresholds: [50, 80, 100]))
    }

    func testLoadsLimitAndSortedThresholds() throws {
        try writeFile(#"{"daily_limit":150,"thresholds":[100,25,75]}"#)
        XCTAssertEqual(Budget.load(from: url), Budget(dailyLimit: 150, thresholds: [25, 75, 100]))
    }

    func testInvalidValuesFallBackToDefaults() throws {
        try writeFile(#"{"daily_limit":-5,"thresholds":[0,-1,"x"]}"#)
        XCTAssertEqual(Budget.load(from: url), Budget())
    }

    func testSavePreservesUnknownKeys() throws {
        try writeFile(#"{"daily_limit":50,"statusline_color":"amber","nested":{"keep":true}}"#)
        try Budget(dailyLimit: 200, thresholds: [90]).save(to: url)

        let root = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
        XCTAssertEqual(root["statusline_color"] as? String, "amber")
        XCTAssertEqual((root["nested"] as? [String: Any])?["keep"] as? Bool, true)
        XCTAssertEqual(Budget.load(from: url), Budget(dailyLimit: 200, thresholds: [90]))
    }

    func testSaveCreatesMissingDirectory() throws {
        try Budget(dailyLimit: 75).save(to: url)
        XCTAssertEqual(Budget.load(from: url).dailyLimit, 75)
    }

    func testSanitizeClampsLimit() {
        XCTAssertEqual(Budget.sanitize(limit: 0), 1)
        XCTAssertEqual(Budget.sanitize(limit: -.infinity), 1)
        XCTAssertEqual(Budget.sanitize(limit: .nan), 1)
        XCTAssertEqual(Budget.sanitize(limit: 1e9), 100_000)
        XCTAssertEqual(Budget.sanitize(limit: 42.5), 42.5)
    }

    // MARK: - Thresholds

    private let budget = Budget(dailyLimit: 100, thresholds: [50, 80, 100])

    func testAnnouncesOnlyTheHighestNewlyCrossedThreshold() {
        let result = budget.thresholdToAnnounce(cost: 120, alreadyFired: [])
        XCTAssertEqual(result?.announce, 100)
        XCTAssertEqual(result?.fired, [50, 80, 100])
    }

    func testEachThresholdFiresAtMostOnce() {
        XCTAssertNil(budget.thresholdToAnnounce(cost: 60, alreadyFired: [50]))
        let next = budget.thresholdToAnnounce(cost: 85, alreadyFired: [50])
        XCTAssertEqual(next?.announce, 80)
        XCTAssertEqual(next?.fired, [50, 80])
    }

    func testNothingAnnouncedBelowTheFirstThreshold() {
        XCTAssertNil(budget.thresholdToAnnounce(cost: 49.99, alreadyFired: []))
        XCTAssertEqual(budget.thresholdToAnnounce(cost: 50, alreadyFired: [])?.announce, 50)
    }

    func testZeroLimitNeverAnnounces() {
        XCTAssertNil(Budget(dailyLimit: 0, thresholds: [50]).thresholdToAnnounce(cost: 10, alreadyFired: []))
    }
}
