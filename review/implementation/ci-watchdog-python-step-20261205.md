# CI watchdog python-step review

Reviewer: StepFun Step 5 via `pi-stepfun`, 2026-12-05. Frozen earlier candidate; owner-death-before-go finding was reproduced and corrected; completion-versus-timeout PID reuse remains open. Base: `7a6f0d0`. Static inspection; no independent execution is implied.

Static recheck only. No files changed or commands run. The supplied SHA-256 values were not independently recomputed.

## Findings

1. **Important: the watchdog timer starts before the `go` gate, so owner death during startup leaves an orphan watchdog.**
   - `lib/common.sh:234-268` publishes `ready` and immediately starts the timeout timer. It never waits for the caller’s `go`.
   - Only the writer has a cooperative startup timeout at `lib/common.sh:157-180`.
   - If the owner is killed after `ready` but before `go` (`lib/common.sh:368` or `:423`), the writer exits after about five seconds, but the watchdog sleeps for the full command timeout. The state file still says `run`, so it can later signal the stale writer PID.
   - Abrupt owner death is not covered by the graceful signal traps or tests.

2. **Important: normal completion reaps the target before stopping the watchdog, leaving a stale-PID signalling race.**
   - `lib/common.sh:373-375` and `:427-429` reap the writer with `wait`, then call `_ci_stop_watchdog`.
   - Meanwhile, the watchdog checks the still-`run` state and signals the target at `lib/common.sh:266-268`.
   - If timeout expiry races writer completion, the target can already have been reaped and its PID reused before the watchdog’s `TERM` or `KILL`. The state-file check does not close this window because `stop` is written only after `wait`.

## Fix verification

- The previous Python-wrapper orphan is fixed at the bounded call sites: `ci.sh:355`, `ci.sh:383`, and `lib/common.sh:1651` invoke `python3 -I` directly.
- External-command dispatch at `lib/common.sh:355-357` uses `exec` when `command -v` returns a path, while preserving shell-function commands.
- Watchdog timer cleanup and repeated-signal wait retry logic appear internally consistent for the graceful paths.
- The tests cover readiness failure, timer reaping, reentrant signals, interrupted waits, lock inheritance, and external Python dispatch. They do not cover owner death between `ready` and `go` or the completion/timeout PID-reuse race.

## Scope note

`ci.sh:43-49` intentionally stops only the watchdog on a parent-directed signal. The active writer is left running; the discovery test allows its fake writer to self-expire rather than requiring prompt termination. If cancellation must also clean up the writer, that remains a separate gap.

**Verdict: the Python orphan fix is correct, but I would not give a clean watchdog verdict because of the two lifecycle races above.**
