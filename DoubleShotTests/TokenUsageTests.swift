import XCTest

final class TokenUsageTests: XCTestCase {
    private func decode(_ json: String) throws -> TokenUsage {
        try JSONDecoder().decode(TokenUsage.self, from: Data(json.utf8))
    }

    func testDecodesCacheWritesSplitByTTL() throws {
        let usage = try decode(#"""
        {"input_tokens":3,"output_tokens":7,"cache_read_input_tokens":11,
         "cache_creation_input_tokens":30,
         "cache_creation":{"ephemeral_5m_input_tokens":10,"ephemeral_1h_input_tokens":20}}
        """#)
        XCTAssertEqual(usage.input, 3)
        XCTAssertEqual(usage.output, 7)
        XCTAssertEqual(usage.cacheRead, 11)
        XCTAssertEqual(usage.cacheWrite5m, 10)
        XCTAssertEqual(usage.cacheWrite1h, 20)
        XCTAssertEqual(usage.total, 51)
    }

    func testLumpSumCacheWriteCountsAsFiveMinute() throws {
        let noBreakdown = try decode(#"{"cache_creation_input_tokens":40}"#)
        XCTAssertEqual(noBreakdown.cacheWrite5m, 40)
        XCTAssertEqual(noBreakdown.cacheWrite1h, 0)

        let emptyBreakdown = try decode(#"""
        {"cache_creation_input_tokens":40,
         "cache_creation":{"ephemeral_5m_input_tokens":0,"ephemeral_1h_input_tokens":0}}
        """#)
        XCTAssertEqual(emptyBreakdown.cacheWrite5m, 40)
    }

    func testSpeedFastMarksFastMode() throws {
        XCTAssertTrue(try decode(#"{"speed":"fast"}"#).isFast)
        XCTAssertFalse(try decode(#"{"speed":"standard"}"#).isFast)
        XCTAssertFalse(try decode("{}").isFast)
    }
}
