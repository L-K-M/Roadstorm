# CI watchdog owner-mistral review

Reviewer: Mistral Large 4 via `pi-mistral`, 2026-12-05. Frozen earlier candidate; its owner-stall finding led to the armed acknowledgment. Base: `7a6f0d0`. Static inspection; no independent execution is implied.

I reviewed both files read-only (no commands executed, no edits). Note on scope: the test lives at `source/tools/ci/tests/watchdog_safe_test.sh` (not `tests/`), and per your instruction I did not run `git`/`sha256sum`, so I reviewed the file contents as present in the worktree rather than verifying the commit hash myself.

## Does the fix close the reported race?

Yes. The race was: watchdog publishes `ready`, then immediately forks the timeout timer; if the owner is killed between `ready` and `go`, the timer later fires and `kill -TERM`s a target PID that may have been reused.

The new sequence in `_ci_start_watchdog`'s child is:

1. `_ci_watchdog_state_running` check, then append `ready`
2. `_ci_wait_writer_go || exit 0` — the watchdog now blocks on the same bounded gate the writer uses, **before** forking the timer
3. only then state/interrupt rechecks, timer fork, and later the `kill -TERM/KILL "$_cwt_target"`

`go` is appended only by the owner in `ci_run_godot`/`ci_run_bounded`, and only after `_ci_start_watchdog` returned success (i.e., the owner observed readiness and owns the writer as `$!`). If the owner dies before writing `go` (SIGKILL leaves the file at `run`/`ready`), the watchdog's gate spins its bounded budget (~500 × 0.01 s ≈ 5 s, or 5 × 1 s on POSIX-only sleep) and exits 0 with no timer forked and no signal sent. If the owner cleanly tears down, it writes `stop`, and the gate's `state = run` requirement fails immediately. Both paths are covered by the `owner-dies-before-go` and `timer-waits-go` test modes, which assert `timer-started` is absent. After `go`, a stale target PID is only possible via the pre-existing completion-vs-timeout window you declared out of scope (owner+writer both dead, PID recycled) — the new code does not widen it.

## Deadlocks

None introduced. The dependency is strictly one-directional: watchdog writes `ready` **before** gating on `go`; the owner waits for `ready` and only then writes `go`. There is no circular wait. Both gates (`_ci_wait_writer_go` in watchdog and writer, `_ci_wait_watchdog_ready` in owner) are bounded (~5 s), and every failure path (`stop` written, file removed, watchdog dead) makes the gates return failure rather than spin. The go-write failure path in `ci_run_godot`/`ci_run_bounded` stops the watchdog before `ci_die`, so the writer's gate sees `stop` and exits 2.

## Lost timeouts

One narrow residual: the watchdog's go-gate budget starts when it publishes `ready`; the owner writes `go` typically <10 ms later, so the 5 s budget is generous. But if the owner is stalled >5 s between observing `ready` and writing `go` (SIGSTOP, extreme scheduling), the watchdog gate expires, exits, and the owner then releases a writer with no watchdog — a lost timeout, not a stale signal. This errs on the safe side (no signal to a possibly-reused PID) and is very unlikely; worth documenting, not blocking.

## Signal / reap / lock

- The gate runs after `_ci_close_lock_fds` and before any timer fork, so the lock-fd posture is unchanged (lock-status test still exercises it).
- Signals during the gate only set `_cwt_interrupted` and bump the sequence (the trap does not exit); immediately after the gate the child checks state and `_cwt_interrupted` and routes to `_cwt_cleanup`, which reaps a sleep child if one exists. No orphan timer can be created by a signal arriving mid-gate.
- Reap logic (`wait` loops keyed on `_CI_WATCHDOG_SIGNAL_SEQ`) is untouched by this change; reentrant/wait-interrupted tests still target the same paths.

## Regression

The only behavior change for the normal path is that the writer and watchdog each wait for the owner's `go` line after start — a few ms of added startup latency, and a hard ~5 s ceiling on owner stall instead of running unsupervised. Exit-status propagation, timeout delivery to external writers vs. shell functions, and cleanup semantics are unchanged.

## Test scope observations

- `owner-dies-before-go` kills only the `$!`-captured worker; the worker's `kill()` mock intercepts signals aimed at its own PID (writer/supervisor files both `$$`), and the watchdog is left to self-expire through its bounded gate — the harness waits 10 s against the ~5 s gate, so no timing flake there. Assertions (`watchdog-exited` present, `timer-started` absent) match the fixed behavior.
- `timer-waits-go` proves the timer does not start within 0.3 s of readiness without `go`.
- The test does not (and per your scope should not) cover owner death after `go` — that remains the open completion-vs-timeout PID-reuse window.

**Verdict:** the go-gate fix correctly closes the ready→go stale-PID race, introduces no deadlock, no new signal/reap/lock failure, and no meaningful regression. One minor residual to note: a >5 s owner stall between ready and go silently loses the timeout (safe direction).
