# 0001 · Cost metering

- **Status:** Accepted
- **Created:** 2026-12-04
- **Supersedes:** —

## Context

DoubleShot's headline number is what today's Claude Code usage would cost at Anthropic's
public API list rates, read from the transcripts under `~/.claude/projects`. The number
is only useful if it is complete, and it goes wrong quietly: a model with no rate adds
nothing to the total, a scan that misses subagent transcripts drops the largest cost
driver there is, and a response copied into a resumed session is billed twice. None of
those look like errors on screen — the meter just shows a smaller or larger number.

Two releases (1.0.1, 1.0.2) existed only because a newly released model id had no rate
and the total sat near $0. Rates live in `PricingTable.builtin`.

## Requirements

| ID | Requirement |
|---|---|
| 0001-R1 | A response MUST be priced as input and output tokens at its model's per-million-token list rates. |
| 0001-R2 | Cache writes MUST bill at 1.25× the input rate for 5-minute writes and 2× for 1-hour writes. |
| 0001-R3 | Cache reads MUST bill at 0.1× the input rate when the model has no explicit cache-read rate. |
| 0001-R4 | A model's explicit cache-read rate MUST replace the 0.1× default (Fable 5.2, Opus 5.5, Sonnet 5.5). |
| 0001-R5 | A fast-mode response MUST use the model's fast rate when it has one, and its standard rate otherwise. |
| 0001-R6 | A model with a long-context rate MUST use it once the prompt (uncached input + cache writes + cache reads) exceeds the threshold. |
| 0001-R7 | Model ids MUST be normalised by stripping the `[1m]` suffix and a trailing 8-digit date snapshot before lookup. |
| 0001-R8 | A bare tier name (`opus`, `sonnet`, `haiku`, `fable`) MUST resolve to the current model in that tier. |
| 0001-R9 | A response on a model with no rate MUST be counted as unpriced and MUST NOT add to any cost total. |
| 0001-R10 | `<synthetic>` messages MUST be excluded outright rather than reported as unpriced. |
| 0001-R11 | Every model id that has appeared in a real transcript MUST have a built-in rate. |
| 0001-R12 | Rates in `~/Library/Application Support/DoubleShot/pricing.json` MUST be merged over the built-ins, ignoring malformed entries. |
| 0001-R13 | A cache-write total with no TTL breakdown, or an all-zero one, MUST be billed as 5-minute writes rather than dropped. |
| 0001-R14 | The scan MUST include subagent transcripts nested below a session directory, and report their cost separately. |
| 0001-R15 | The same API response appearing in several transcripts MUST be counted once. |
| 0001-R16 | A record with no request or message id MUST NOT be deduplicated away. |
| 0001-R17 | Spend MUST be bucketed by local calendar day, with every day in the window present even when it has no spend. |
| 0001-R18 | A rescan MUST parse only bytes appended since the last scan, and MUST NOT reopen an unchanged file. |
| 0001-R19 | A partially written trailing line MUST be left unread until it is complete, then counted once. |
| 0001-R20 | A transcript that shrank MUST be re-read from the top, replacing what was counted from it before. |
| 0001-R21 | Cost MUST be attributed to the normalised model id and to the project directory the response was recorded in. |
| 0001-R22 | The panel and dashboard MUST show how many responses were unpriced whenever that count is above zero. |

## Non-goals

- Matching an invoice. This is a list-rate equivalent; subscription plans, batch discounts and partner pricing are not modelled.
- Counting usage that is not in `~/.claude/projects` (the desktop app, the API used directly).
- Fetching rates over the network. New models are added to `PricingTable.builtin` or `pricing.json`.
- Expressing a long-context rate in `pricing.json`; the override format is `[input, output, cacheRead?]` only.

## Verification

Resolved against the code by `python3 .specify/scripts/check_verification.py`. A `—`
row is a requirement with no automated test, and says why.

| ID | Test |
|---|---|
| 0001-R1 | `DoubleShotTests/PricingTableTests.swift` › `testPricesInputAndOutputAtListRates` |
| 0001-R2 | `DoubleShotTests/PricingTableTests.swift` › `testCacheWritesBillByTTL` |
| 0001-R3 | `DoubleShotTests/PricingTableTests.swift` › `testCacheReadDefaultsToTenthOfInput` |
| 0001-R4 | `DoubleShotTests/PricingTableTests.swift` › `testExplicitCacheReadRateOverridesDefault` |
| 0001-R5 | `DoubleShotTests/PricingTableTests.swift` › `testFastModeUsesPremiumRates` |
| 0001-R6 | `DoubleShotTests/PricingTableTests.swift` › `testLongContextRateAppliesAboveThreshold` |
| 0001-R7 | `DoubleShotTests/PricingTableTests.swift` › `testNormalizeStripsContextSuffixAndDateSnapshot` |
| 0001-R8 | `DoubleShotTests/PricingTableTests.swift` › `testBareTierAliasesResolveToCurrentModels` |
| 0001-R9 | `DoubleShotTests/TranscriptScannerTests.swift` › `testUnpricedModelIsCountedButAddsNoCost` |
| 0001-R10 | `DoubleShotTests/TranscriptScannerTests.swift` › `testSyntheticMessagesAreExcludedEntirely` |
| 0001-R11 | `DoubleShotTests/PricingTableTests.swift` › `testEveryKnownTranscriptModelHasARate` |
| 0001-R12 | `DoubleShotTests/PricingTableTests.swift` › `testOverrideFileMergesOverBuiltins` |
| 0001-R13 | `DoubleShotTests/TokenUsageTests.swift` › `testLumpSumCacheWriteCountsAsFiveMinute` |
| 0001-R14 | `DoubleShotTests/TranscriptScannerTests.swift` › `testCountsSubagentTranscriptsNestedBelowSession` |
| 0001-R15 | `DoubleShotTests/TranscriptScannerTests.swift` › `testDeduplicatesSameResponseAcrossTranscripts` |
| 0001-R16 | `DoubleShotTests/TranscriptScannerTests.swift` › `testRecordsWithoutAnIdAreNeverDeduplicated` |
| 0001-R17 | `DoubleShotTests/TranscriptScannerTests.swift` › `testBucketsByLocalDayAndFillsGaps` |
| 0001-R18 | `DoubleShotTests/TranscriptScannerTests.swift` › `testRescanReadsOnlyAppendedLines` |
| 0001-R19 | `DoubleShotTests/TranscriptScannerTests.swift` › `testPartialTrailingLineIsPickedUpOnceComplete` |
| 0001-R20 | `DoubleShotTests/TranscriptScannerTests.swift` › `testRewrittenShorterFileIsRereadFromTheTop` |
| 0001-R21 | `DoubleShotTests/TranscriptScannerTests.swift` › `testAttributesCostToModelAndProject` |
| 0001-R22 | — SwiftUI views (`DoubleShot/UI/PanelView.swift`, `DoubleShot/UI/DashboardView.swift`) with no UI test target; checked by hand. |

## Open questions

- The fast-mode cache-read rate for Fable/Mythos 5.2 ($0.40) is assumed to be 2× standard, by analogy with Opus 5.5; it has not been confirmed against a published rate.
- Bare tier names resolve to today's model, so an old transcript that recorded `opus` is repriced when the tier moves on. No real transcript has used a bare name yet.
