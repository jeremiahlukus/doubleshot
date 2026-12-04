# 0003 · State-aware keep-awake

- **Status:** Accepted
- **Created:** 2026-12-04
- **Supersedes:** —

## Context

Auto mode keeps the Mac awake while Claude Code is mid-turn and lets it sleep the moment
Claude is waiting on you. A timer cannot do this: a 40-minute build and a finished turn
both look like "nothing written for a while". So the state is read off the tail of the
live transcripts instead, and the decision errs towards working — a false "waiting" drops
the assertion mid-run, which is the failure this replaces, while a false "working" costs
at most the cap.

Lid-closed mode is a separate mechanism (`pmset -a disablesleep`), and is global system
state that outlives the app, so it carries its own safeguards.

## Requirements

| ID | Requirement |
|---|---|
| 0003-R1 | An assistant record with `stop_reason: tool_use` as the last stateful record MUST read as working. |
| 0003-R2 | An assistant record with no `stop_reason` MUST read as working. |
| 0003-R3 | A tool result as the last stateful record MUST read as working. |
| 0003-R4 | A human message as the last stateful record MUST read as working. |
| 0003-R5 | An assistant record with `stop_reason: end_turn` as the last stateful record MUST read as waiting. |
| 0003-R6 | Records that carry no turn state (system, attachment) MUST be skipped when looking for the last state. |
| 0003-R7 | With no transcripts, or nothing stateful in the tail, the state MUST be unknown. |
| 0003-R8 | A transcript that ended its turn MUST NOT mask another, written within 120 seconds of it, that is still working. |
| 0003-R9 | Transcripts last written more than 120 seconds before the newest MUST NOT affect the state. |
| 0003-R10 | Liveness MUST be the newest write to any transcript. |
| 0003-R11 | In Auto, working MUST hold regardless of how long nothing has been written, up to the 45-minute cap, and release past it. |
| 0003-R12 | In Auto, waiting MUST release immediately, with no grace period. |
| 0003-R13 | In Auto, unknown MUST hold for 10 minutes after the last write and release after that. |
| 0003-R14 | Off MUST hold nothing; On MUST hold until turned off or until its auto-off timer expires. |
| 0003-R15 | Both power assertions MUST be released when the app quits. |
| 0003-R16 | Lid-closed mode MUST write its marker file before arming, and a launch that finds the marker MUST restore lid sleep. |
| 0003-R17 | Lid-closed mode MUST disarm after 2 hours regardless of Claude's state. |

## Non-goals

- Looking at keyboard, mouse or system idle time. Only Claude's activity drives Auto.
- Scoping detection to one project. Any session under `~/.claude/projects` counts.
- Requiring AC power for lid-closed mode.

## Verification

Resolved against the code by `python3 .specify/scripts/check_verification.py`. A `—`
row is a requirement with no automated test, and says why.

| ID | Test |
|---|---|
| 0003-R1 | `DoubleShotTests/TranscriptScannerTests.swift` › `testToolUseStopReasonIsWorking` |
| 0003-R2 | `DoubleShotTests/TranscriptScannerTests.swift` › `testMissingStopReasonIsWorking` |
| 0003-R3 | `DoubleShotTests/TranscriptScannerTests.swift` › `testToolResultIsWorking` |
| 0003-R4 | `DoubleShotTests/TranscriptScannerTests.swift` › `testHumanMessageIsWorking` |
| 0003-R5 | `DoubleShotTests/TranscriptScannerTests.swift` › `testEndTurnIsWaiting` |
| 0003-R6 | `DoubleShotTests/TranscriptScannerTests.swift` › `testStatelessRecordsAreSkippedToFindState` |
| 0003-R7 | `DoubleShotTests/TranscriptScannerTests.swift` › `testNoStatefulRecordsIsUnknown` |
| 0003-R8 | `DoubleShotTests/TranscriptScannerTests.swift` › `testFinishedSubagentDoesNotMaskWorkingParent` |
| 0003-R9 | `DoubleShotTests/TranscriptScannerTests.swift` › `testTranscriptsOutsideTheCohortWindowAreIgnored` |
| 0003-R10 | `DoubleShotTests/TranscriptScannerTests.swift` › `testLastActivityIsNewestTranscriptWrite` |
| 0003-R11 | `DoubleShotTests/KeepAwakeDecisionTests.swift` › `testWorkingHoldsThroughLongSilenceUntilTheCap` |
| 0003-R12 | `DoubleShotTests/KeepAwakeDecisionTests.swift` › `testWaitingReleasesImmediately` |
| 0003-R13 | `DoubleShotTests/KeepAwakeDecisionTests.swift` › `testUnknownFallsBackToIdleGrace` |
| 0003-R14 | — `DoubleShot/Power/KeepAwakeManager.swift` takes real IOKit power assertions and is not in the test target; checked by hand. |
| 0003-R15 | — same reason as 0003-R14; confirmed with `pmset -g assertions`. |
| 0003-R16 | — `DoubleShot/Power/LidSleepController.swift` runs `sudo pmset`, which needs root and changes global state; verified by the closed-lid run described in the README. |
| 0003-R17 | — same reason as 0003-R16. |

## Open questions

- R14–R17 would become testable if the assertion and `pmset` calls sat behind a protocol. Not done yet.
