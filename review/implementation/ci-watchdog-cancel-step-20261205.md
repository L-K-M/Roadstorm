# CI watchdog cancel-step review

Reviewer: StepFun Step 5 via `pi-stepfun`, 2026-12-05. Frozen final runtime scripts. The only later test change synchronizes the armed-gate regression. Base: `7a6f0d0`. Static inspection; no independent execution is implied.

**Scoped verdict: no important concrete defects found** in the reviewed cancellation changes at the supplied SHA.

- `_ci_handle_signal()` now keeps the watchdog alive while waiting for an active writer. Its wait loop retries after trap-induced interruptions and stops only after an uninterrupted `wait`, avoiding premature watchdog shutdown.
- The `go` publication and `_CI_ACTIVE_WRITER_RELEASED=1` assignment both occur while `_CI_WATCHDOG_BUSY=1`. A signal in that window is deferred until after the released flag is set, closing the apparent gate-release race.
- Before release, cancellation writes `stop`; the gated writer and watchdog then exit without starting the writer or timer.
- Nested signals only update the deferred status and sequence counter. They cannot re-enter cleanup or exit halfway through watchdog reaping.
- Normal writer statuses remain preserved. Export lock descriptors stay with the writer and are still closed in the watchdog.
- Released-writer cancellation remains bounded by the existing timeout plus grace period, rather than being immediately cancelled. An unreleased writer is bounded by the gate timeout, including the one-second POSIX sleep fallback.

The regression test exercises the previously failing armed-but-not-yet-executed window and checks writer supervision, status `143`, and state cleanup. It does not explicitly combine cancellation with a released writer that ignores TERM through the grace/KILL path, but the inspected control flow retains that protection.

The previously accepted completion-versus-timeout PID-reuse limitation remains open and is not worsened here.

Read-only static review only: no commands or tests run, no files edited.
