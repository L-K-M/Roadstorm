# CI watchdog armed-step review

Reviewer: StepFun Step 5 via `pi-stepfun`, 2026-12-05. Frozen earlier candidate; its cancellation finding was reproduced and fixed. The armed-gate test was subsequently synchronized. Base: `7a6f0d0`. Static inspection; no independent execution is implied.

Scoped verdict: the expired-`go` bug is fixed on the normal production path.

- State progresses `run -> ready -> go -> armed`. The watchdog appends `armed` only after forking its timer (`tools/ci/lib/common.sh:243-262`).
- Both writers now require `armed` before execution (`common.sh:364,423-424`).
- Owner death before `go` leaves both gates to expire without forking a timer. Readiness, startup, and armed-write failures also fail closed.
- Exit-status handling and lock-fd ownership remain intact: the Godot writer retains the export lock, while the watchdog closes it before gating.

Important finding: a post-acknowledgment signal race still permits the writer to start after its watchdog has been stopped.

1. The writer reads `run/ready/go/armed` and returns from `_ci_wait_writer_go` (`common.sh:159-187`).
2. Before the writer executes `exec`, the owner receives a signal.
3. The signal trap calls `_ci_stop_watchdog`, which writes `stop`, terminates and reaps the watchdog, then exits (`common.sh:310-326`, `tools/ci/ci.sh:46-49`).
4. The already-released writer resumes and executes without a watchdog.

The state-file check cannot revoke an acknowledgment already consumed by the writer. This is distinct from the explicitly open completion-versus-timeout PID-reuse window. The new `writer-waits-armed` regression (`tools/ci/tests/watchdog_safe_test.sh:95-114,508-520`) does not exercise this stop-versus-exec interleaving.

Regression caveat: that test uses an unsynchronized `sleep 0.2` before appending `armed`. If the gate subshell is not scheduled during that interval, the old go-only implementation could false-pass because it would not read state until after `armed` was appended.

Read-only review only. No commands or tests were run, so the supplied SHA was not independently verified.
