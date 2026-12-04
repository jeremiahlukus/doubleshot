import XCTest

final class TranscriptScannerTests: XCTestCase {
    private var root: URL!
    private let pricing = PricingTable.builtin

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("doubleshot-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    // MARK: - Fixtures

    private func stamp(_ date: Date = Date()) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.string(from: date)
    }

    /// One assistant record costing exactly $1 on Opus 5 (200K uncached input tokens).
    private func assistant(
        request: String?,
        model: String = "claude-opus-5",
        input: Int = 200_000,
        output: Int = 0,
        at date: Date = Date(),
        stop: String? = "end_turn",
        cwd: String = "/work/alpha"
    ) -> String {
        let requestField = request.map { #""requestId":"\#($0)","# } ?? ""
        let stopField = stop.map { #""\#($0)""# } ?? "null"
        return #"{"type":"assistant",\#(requestField)"timestamp":"\#(stamp(date))","cwd":"\#(cwd)","message":{"model":"\#(model)","stop_reason":\#(stopField),"usage":{"input_tokens":\#(input),"output_tokens":\#(output)}}}"#
    }

    @discardableResult
    private func write(_ lines: [String], to relative: String, trailingNewline: Bool = true) throws -> URL {
        let url = root.appendingPathComponent(relative)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let text = lines.joined(separator: "\n") + (trailingNewline ? "\n" : "")
        try Data(text.utf8).write(to: url)
        return url
    }

    private func append(_ text: String, to url: URL) throws {
        let handle = try FileHandle(forWritingTo: url)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(text.utf8))
    }

    private func scanner() -> TranscriptScanner { TranscriptScanner(root: root, pricing: pricing) }

    // MARK: - Cost

    func testCountsSubagentTranscriptsNestedBelowSession() throws {
        try write([assistant(request: "a")], to: "proj/session.jsonl")
        try write([assistant(request: "b")], to: "proj/session/subagents/agent-1.jsonl")

        let today = scanner().scan(windowDays: 1).today.totals
        XCTAssertEqual(today.cost, 2, accuracy: 1e-9)
        XCTAssertEqual(today.subagentCost, 1, accuracy: 1e-9)
        XCTAssertEqual(today.responses, 2)
    }

    func testDeduplicatesSameResponseAcrossTranscripts() throws {
        try write([assistant(request: "same")], to: "proj/one.jsonl")
        try write([assistant(request: "same")], to: "proj/two.jsonl")

        let today = scanner().scan(windowDays: 1).today.totals
        XCTAssertEqual(today.responses, 1)
        XCTAssertEqual(today.cost, 1, accuracy: 1e-9)
    }

    func testRecordsWithoutAnIdAreNeverDeduplicated() throws {
        try write([assistant(request: nil), assistant(request: nil)], to: "proj/one.jsonl")
        XCTAssertEqual(scanner().scan(windowDays: 1).today.totals.responses, 2)
    }

    func testUnpricedModelIsCountedButAddsNoCost() throws {
        try write([assistant(request: "a", model: "claude-nonesuch-9")], to: "proj/one.jsonl")

        let today = scanner().scan(windowDays: 1).today.totals
        XCTAssertEqual(today.unpriced, 1)
        XCTAssertEqual(today.responses, 1)
        XCTAssertEqual(today.cost, 0)
        XCTAssertTrue(today.byModel.isEmpty)
    }

    func testSyntheticMessagesAreExcludedEntirely() throws {
        try write([assistant(request: "a", model: "<synthetic>")], to: "proj/one.jsonl")

        let today = scanner().scan(windowDays: 1).today.totals
        XCTAssertEqual(today.responses, 0)
        XCTAssertEqual(today.unpriced, 0)
    }

    func testAttributesCostToModelAndProject() throws {
        try write([
            assistant(request: "a", model: "claude-opus-5[1m]", cwd: "/work/alpha"),
            assistant(request: "b", model: "claude-sonnet-5", input: 500_000, cwd: "/work/beta"),
        ], to: "proj/one.jsonl")

        let today = scanner().scan(windowDays: 1).today.totals
        XCTAssertEqual(today.byModel["claude-opus-5"]!, 1, accuracy: 1e-9)
        XCTAssertEqual(today.byModel["claude-sonnet-5"]!, 1, accuracy: 1e-9)
        XCTAssertEqual(today.byProject["/work/alpha"]!, 1, accuracy: 1e-9)
        XCTAssertEqual(today.byProject["/work/beta"]!, 1, accuracy: 1e-9)
    }

    func testBucketsByLocalDayAndFillsGaps() throws {
        let calendar = Calendar.current
        let noonToday = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: Date())!
        let twoDaysAgo = calendar.date(byAdding: .day, value: -2, to: noonToday)!
        try write([assistant(request: "old", at: twoDaysAgo), assistant(request: "new", at: noonToday)],
                  to: "proj/one.jsonl")

        let snapshot = scanner().scan(windowDays: 3)
        XCTAssertEqual(snapshot.days.count, 3)
        XCTAssertEqual(snapshot.days.map(\.cost), [1, 0, 1])
        XCTAssertEqual(snapshot.days.first?.day, calendar.startOfDay(for: twoDaysAgo))
        XCTAssertEqual(snapshot.today.cost, 1, accuracy: 1e-9)
        XCTAssertEqual(snapshot.window.cost, 2, accuracy: 1e-9)
    }

    func testEntriesOutsideTheWindowAreDropped() throws {
        let old = Calendar.current.date(byAdding: .day, value: -5, to: Date())!
        try write([assistant(request: "old", at: old), assistant(request: "new")], to: "proj/one.jsonl")
        XCTAssertEqual(scanner().scan(windowDays: 2).window.responses, 1)
    }

    func testRescanReadsOnlyAppendedLines() throws {
        let url = try write([assistant(request: "a")], to: "proj/one.jsonl")
        let scanner = scanner()
        XCTAssertEqual(scanner.scan(windowDays: 1).today.totals.responses, 1)

        // Unchanged file: nothing is re-read.
        XCTAssertEqual(scanner.scan(windowDays: 1).filesScanned, 0)

        try append(assistant(request: "b") + "\n", to: url)
        let second = scanner.scan(windowDays: 1)
        XCTAssertEqual(second.filesScanned, 1)
        XCTAssertEqual(second.today.totals.responses, 2)
        XCTAssertEqual(second.today.cost, 2, accuracy: 1e-9)
    }

    func testPartialTrailingLineIsPickedUpOnceComplete() throws {
        let full = assistant(request: "b")
        let cut = full.index(full.startIndex, offsetBy: full.count / 2)
        let url = try write([assistant(request: "a"), String(full[..<cut])], to: "proj/one.jsonl",
                            trailingNewline: false)
        let scanner = scanner()
        XCTAssertEqual(scanner.scan(windowDays: 1).today.totals.responses, 1)

        try append(String(full[cut...]) + "\n", to: url)
        XCTAssertEqual(scanner.scan(windowDays: 1).today.totals.responses, 2)
    }

    func testRewrittenShorterFileIsRereadFromTheTop() throws {
        try write([assistant(request: "a"), assistant(request: "b"), assistant(request: "c")], to: "proj/one.jsonl")
        let scanner = scanner()
        XCTAssertEqual(scanner.scan(windowDays: 1).today.totals.responses, 3)

        try write([assistant(request: "z")], to: "proj/one.jsonl")
        let after = scanner.scan(windowDays: 1).today.totals
        XCTAssertEqual(after.responses, 1)
        XCTAssertEqual(after.cost, 1, accuracy: 1e-9)
    }

    func testDeletedTranscriptStopsCounting() throws {
        let url = try write([assistant(request: "a")], to: "proj/one.jsonl")
        let scanner = scanner()
        XCTAssertEqual(scanner.scan(windowDays: 1).today.totals.responses, 1)

        try FileManager.default.removeItem(at: url)
        XCTAssertEqual(scanner.scan(windowDays: 1).today.totals.responses, 0)
    }

    // MARK: - Activity

    private func activity(_ lines: [String], file: String = "proj/one.jsonl") throws -> ClaudeActivity {
        try write(lines, to: file)
        return scanner().scan(windowDays: 1).activity
    }

    func testToolUseStopReasonIsWorking() throws {
        XCTAssertEqual(try activity([assistant(request: "a", stop: "tool_use")]), .working)
    }

    func testMissingStopReasonIsWorking() throws {
        XCTAssertEqual(try activity([assistant(request: "a", stop: nil)]), .working)
    }

    func testToolResultIsWorking() throws {
        XCTAssertEqual(try activity([
            assistant(request: "a", stop: "end_turn"),
            #"{"type":"user","toolUseResult":{"stdout":"ok"}}"#,
        ]), .working)
    }

    func testHumanMessageIsWorking() throws {
        XCTAssertEqual(try activity([
            assistant(request: "a", stop: "end_turn"),
            #"{"type":"user","message":{"role":"user","content":"go"}}"#,
        ]), .working)
    }

    func testEndTurnIsWaiting() throws {
        XCTAssertEqual(try activity([assistant(request: "a", stop: "end_turn")]), .waiting)
    }

    func testStatelessRecordsAreSkippedToFindState() throws {
        XCTAssertEqual(try activity([
            assistant(request: "a", stop: "end_turn"),
            #"{"type":"system","content":"note"}"#,
            #"{"type":"attachment"}"#,
        ]), .waiting)
    }

    func testNoStatefulRecordsIsUnknown() throws {
        XCTAssertEqual(try activity([#"{"type":"system","content":"note"}"#]), .unknown)
        try FileManager.default.removeItem(at: root.appendingPathComponent("proj"))
        XCTAssertEqual(scanner().scan(windowDays: 1).activity, .unknown)
    }

    func testFinishedSubagentDoesNotMaskWorkingParent() throws {
        try write([assistant(request: "p", stop: "tool_use")], to: "proj/session.jsonl")
        // Written last, so it is the newest transcript — and it ended its turn.
        try write([assistant(request: "s", stop: "end_turn")], to: "proj/session/subagents/agent-1.jsonl")
        XCTAssertEqual(scanner().scan(windowDays: 1).activity, .working)
    }

    func testTranscriptsOutsideTheCohortWindowAreIgnored() throws {
        let stale = try write([assistant(request: "p", stop: "tool_use")], to: "proj/old.jsonl")
        try FileManager.default.setAttributes(
            [.modificationDate: Date().addingTimeInterval(-600)], ofItemAtPath: stale.path)
        try write([assistant(request: "s", stop: "end_turn")], to: "proj/new.jsonl")
        XCTAssertEqual(scanner().scan(windowDays: 1).activity, .waiting)
    }

    func testLastActivityIsNewestTranscriptWrite() throws {
        let old = try write([assistant(request: "a")], to: "proj/old.jsonl")
        let then = Date().addingTimeInterval(-600)
        try FileManager.default.setAttributes([.modificationDate: then], ofItemAtPath: old.path)
        let new = try write([assistant(request: "b")], to: "proj/new.jsonl")
        let newest = try FileManager.default.attributesOfItem(atPath: new.path)[.modificationDate] as! Date

        XCTAssertEqual(scanner().scan(windowDays: 1).lastActivity, newest)
    }
}
