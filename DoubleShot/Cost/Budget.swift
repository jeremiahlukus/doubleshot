import Foundation

/// The daily limit and alert thresholds.
///
/// Stored at `~/.claude/usage-budget.json`, deliberately the same file the
/// `claude_cost` statusline reads, so changing the limit here moves both.
/// Unknown keys in that file are preserved on write.
struct Budget: Equatable {
    var dailyLimit: Double = 50
    var thresholds: [Int] = [50, 80, 100]

    static let presets: [Double] = [25, 50, 100, 200]

    static var url: URL {
        URL(fileURLWithPath: NSHomeDirectory())
            .appendingPathComponent(".claude/usage-budget.json")
    }

    static func load(from url: URL = Budget.url) -> Budget {
        var budget = Budget()
        guard let data = try? Data(contentsOf: url),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return budget }

        if let limit = (root["daily_limit"] as? NSNumber)?.doubleValue, limit > 0 {
            budget.dailyLimit = limit
        }
        if let raw = root["thresholds"] as? [Any] {
            let parsed = raw.compactMap { ($0 as? NSNumber)?.intValue }.filter { $0 > 0 }
            if !parsed.isEmpty { budget.thresholds = parsed.sorted() }
        }
        return budget
    }

    func save(to url: URL = Budget.url) throws {
        var root: [String: Any] = [:]
        if let data = try? Data(contentsOf: url),
           let existing = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            root = existing
        }
        root["daily_limit"] = dailyLimit
        root["thresholds"] = thresholds

        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let data = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys])
        try data.write(to: url, options: .atomic)
    }

    /// Which threshold to announce for today's spend, given the ones already fired.
    ///
    /// Only the highest newly crossed threshold is announced, so a cold start that
    /// lands past 100% doesn't stack three notifications at once; every crossed
    /// threshold is still marked fired. Returns nil when nothing new was crossed.
    func thresholdToAnnounce(cost: Double, alreadyFired: Set<Int>) -> (announce: Int, fired: Set<Int>)? {
        guard dailyLimit > 0 else { return nil }
        let pct = cost / dailyLimit * 100
        let crossed = thresholds.filter { Double($0) <= pct && !alreadyFired.contains($0) }
        guard let highest = crossed.max() else { return nil }
        return (highest, alreadyFired.union(crossed))
    }

    /// Clamped to something a person could plausibly mean.
    static func sanitize(limit: Double) -> Double {
        guard limit.isFinite, limit > 0 else { return 1 }
        return min(max(limit, 1), 100_000)
    }
}
