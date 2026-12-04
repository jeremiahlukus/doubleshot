# 0002 · Daily budget and alerts

- **Status:** Accepted
- **Created:** 2026-12-04
- **Supersedes:** —

## Context

The daily limit turns the cost number into something you react to: the menu bar shows
spend against it, and crossing a threshold raises a notification. The limit is stored in
`~/.claude/usage-budget.json`, deliberately the same file the `claude_cost` terminal
status line reads, so the two can never disagree about what the limit is — but it also
means DoubleShot is writing a file it does not own.

## Requirements

| ID | Requirement |
|---|---|
| 0002-R1 | With no budget file, the limit MUST default to $50 with thresholds at 50%, 80% and 100%. |
| 0002-R2 | `daily_limit` and `thresholds` MUST be read from the shared budget file, with thresholds sorted ascending. |
| 0002-R3 | A non-positive limit or an unusable threshold list MUST fall back to the default rather than be applied. |
| 0002-R4 | Saving MUST preserve every key in the budget file that DoubleShot does not own. |
| 0002-R5 | A limit entered in the UI MUST be clamped to between $1 and $100,000, and non-finite input treated as $1. |
| 0002-R6 | When several thresholds are crossed at once, only the highest MUST be announced, and all of them marked fired. |
| 0002-R7 | A threshold that has already fired MUST NOT be announced again. |
| 0002-R8 | Fired thresholds MUST reset on a new local day, and when the limit is changed. |
| 0002-R9 | When notifications are not authorised or fail to deliver, the alert MUST be shown inline in the panel instead of dropped. |

## Non-goals

- Enforcement. Nothing here can stop a request; crossing 100% is a notification, not a blocked prompt.
- Weekly or monthly budgets.

## Verification

Resolved against the code by `python3 .specify/scripts/check_verification.py`. A `—`
row is a requirement with no automated test, and says why.

| ID | Test |
|---|---|
| 0002-R1 | `DoubleShotTests/BudgetTests.swift` › `testMissingFileLoadsDefaults` |
| 0002-R2 | `DoubleShotTests/BudgetTests.swift` › `testLoadsLimitAndSortedThresholds` |
| 0002-R3 | `DoubleShotTests/BudgetTests.swift` › `testInvalidValuesFallBackToDefaults` |
| 0002-R4 | `DoubleShotTests/BudgetTests.swift` › `testSavePreservesUnknownKeys` |
| 0002-R5 | `DoubleShotTests/BudgetTests.swift` › `testSanitizeClampsLimit` |
| 0002-R6 | `DoubleShotTests/BudgetTests.swift` › `testAnnouncesOnlyTheHighestNewlyCrossedThreshold` |
| 0002-R7 | `DoubleShotTests/BudgetTests.swift` › `testEachThresholdFiresAtMostOnce` |
| 0002-R8 | — held in `UserDefaults` by `DoubleShot/Cost/BudgetNotifier.swift`, which is not in the test target; checked by hand. |
| 0002-R9 | — depends on `UNUserNotificationCenter` authorisation state, which a unit test cannot set; checked by hand. |

## Open questions

- Unpriced responses add nothing to spend, so a day on an unpriced model can never trip a threshold. 0001-R11 is the only guard against that.
