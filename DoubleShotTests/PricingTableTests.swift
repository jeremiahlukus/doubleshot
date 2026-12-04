import XCTest

final class PricingTableTests: XCTestCase {
    private let table = PricingTable.builtin

    private func dollars(_ model: String?, _ usage: TokenUsage, in table: PricingTable = .builtin) -> Double? {
        if case .priced(let value) = table.price(model: model, usage: usage) { return value }
        return nil
    }

    func testPricesInputAndOutputAtListRates() {
        let usage = TokenUsage(input: 1_000_000, output: 1_000_000)
        XCTAssertEqual(dollars("claude-opus-5", usage)!, 30, accuracy: 1e-9)
    }

    func testCacheWritesBillByTTL() {
        let usage = TokenUsage(cacheWrite5m: 1_000_000, cacheWrite1h: 1_000_000)
        // Opus 5 input is $5: 5m at 1.25x, 1h at 2x.
        XCTAssertEqual(dollars("claude-opus-5", usage)!, 5 * 1.25 + 5 * 2, accuracy: 1e-9)
    }

    func testCacheReadDefaultsToTenthOfInput() {
        let usage = TokenUsage(cacheRead: 1_000_000)
        XCTAssertEqual(dollars("claude-opus-5", usage)!, 0.5, accuracy: 1e-9)
    }

    func testExplicitCacheReadRateOverridesDefault() {
        let usage = TokenUsage(cacheRead: 1_000_000)
        XCTAssertEqual(dollars("claude-fable-5-2", usage)!, 0.20, accuracy: 1e-9)
        XCTAssertEqual(dollars("claude-opus-5-5", usage)!, 0.20, accuracy: 1e-9)
        XCTAssertEqual(dollars("claude-sonnet-5-5", usage)!, 0.10, accuracy: 1e-9)
    }

    func testFastModeUsesPremiumRates() {
        let usage = TokenUsage(input: 1_000_000, output: 1_000_000, isFast: true)
        XCTAssertEqual(dollars("claude-fable-5-2", usage)!, 96, accuracy: 1e-9)
        // No fast row: falls back to the standard rate rather than going unpriced.
        XCTAssertEqual(dollars("claude-sonnet-5", usage)!, 12, accuracy: 1e-9)
    }

    func testLongContextRateAppliesAboveThreshold() {
        let short = TokenUsage(input: 100_000, output: 1_000_000)
        XCTAssertEqual(dollars("claude-haiku-5-5", short)!, 0.01 + 0.50, accuracy: 1e-9)
        // Prompt size counts cached tokens too, not just the uncached remainder.
        let long = TokenUsage(input: 1, output: 1_000_000, cacheRead: 100_000)
        XCTAssertEqual(dollars("claude-haiku-5-5", long)!, 0.0000005 + 2.50 + 0.005, accuracy: 1e-9)
    }

    func testNormalizeStripsContextSuffixAndDateSnapshot() {
        XCTAssertEqual(PricingTable.normalize("claude-haiku-4-5-20251001"), "claude-haiku-4-5")
        XCTAssertEqual(PricingTable.normalize("claude-opus-5-5[1m]"), "claude-opus-5-5")
        XCTAssertNil(PricingTable.normalize("  "))
        XCTAssertNil(PricingTable.normalize(nil))
    }

    func testBareTierAliasesResolveToCurrentModels() {
        XCTAssertEqual(PricingTable.normalize("fable"), "claude-fable-5-2")
        XCTAssertEqual(PricingTable.normalize("opus"), "claude-opus-5-5")
        XCTAssertEqual(PricingTable.normalize("sonnet"), "claude-sonnet-5-5")
        XCTAssertEqual(PricingTable.normalize("haiku"), "claude-haiku-5-5")
    }

    func testUnknownModelIsUnpricedAndSyntheticIsExcluded() {
        let usage = TokenUsage(input: 10)
        guard case .unpriced = table.price(model: "claude-nonesuch-9", usage: usage) else {
            return XCTFail("expected unpriced")
        }
        guard case .excluded = table.price(model: "<synthetic>", usage: usage) else {
            return XCTFail("expected excluded")
        }
        guard case .excluded = table.price(model: nil, usage: usage) else {
            return XCTFail("expected excluded")
        }
    }

    /// Every model id seen in real transcripts so far. A new id landing here without
    /// a rate is exactly how the meter silently under-reports.
    func testEveryKnownTranscriptModelHasARate() {
        let seen = [
            "claude-fable-5-2", "claude-fable-5-1", "claude-fable-5",
            "claude-mythos-5-2", "claude-mythos-5-1", "claude-mythos-5",
            "claude-opus-5-5", "claude-opus-5", "claude-opus-4-8", "claude-opus-4-7",
            "claude-opus-4-6", "claude-opus-4-5",
            "claude-sonnet-5-5", "claude-sonnet-5", "claude-sonnet-4-6", "claude-sonnet-4-5",
            "claude-haiku-5-5", "claude-haiku-4-5",
        ]
        for model in seen {
            XCTAssertNotNil(table.rate(for: model, fastMode: false), "\(model) has no rate")
        }
    }

    func testOverrideFileMergesOverBuiltins() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("doubleshot-pricing-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        try Data(#"{"standard":{"claude-opus-5":[6,30],"claude-new-1":[1,2,0.05],"bad":[1]},"fast":{"claude-new-1":[2,4]}}"#.utf8)
            .write(to: url)

        let merged = PricingTable.load(from: url)
        XCTAssertEqual(merged.standard["claude-opus-5"], ModelRate(input: 6, output: 30))
        XCTAssertEqual(merged.standard["claude-new-1"], ModelRate(input: 1, output: 2, cacheRead: 0.05))
        XCTAssertEqual(merged.fast["claude-new-1"], ModelRate(input: 2, output: 4))
        XCTAssertNil(merged.standard["bad"])
        // Untouched built-ins survive the merge.
        XCTAssertEqual(merged.standard["claude-fable-5-2"], PricingTable.builtin.standard["claude-fable-5-2"])
    }

    func testMissingOverrideFileLeavesBuiltins() {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("nope-\(UUID().uuidString).json")
        XCTAssertEqual(PricingTable.load(from: url).standard, PricingTable.builtin.standard)
    }
}
