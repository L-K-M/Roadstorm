# CI watchdog armed-mistral review

Reviewer: Mistral Large 4 via `pi-mistral`, 2026-12-05. Frozen earlier candidate; scoped armed-gate review. Base: `7a6f0d0`. Static inspection; no independent execution is implied.

Read-only recheck complete. I read `work/agents/resume-watchdog-armed-integration/source/tools/ci/lib/common.sh` (watchdog lifecycle, lines ~100–460) and `.../tests/watchdog_safe_test.sh` in full. I could not verify the SHA-256 `0e6e69fa…` itself, since that requires running a command, which was out of scope; the content read is the armed-acknowledgment design described.

## Verdict: scoped pass — the armed gate closes the reported race

**Gate protocol (state file, 4 lines):** `run` (owner, `_ci_prepare_watchdog`) → `ready` (watchdog, before forking timer) → `go` (owner, only after `_ci_start_watchdog` confirms readiness) → `armed` (watchdog, only after its timer subshell is forked).

**Why the prior hole is closed:** both writers (`ci_run_bounded`, `ci_run_godot`) now gate on `_ci_wait_writer_go armed || exit 2`, requiring `ready`+`go`+`armed`. `armed` is appended by the watchdog only after the timer fork, and the timer fork only happens after the watchdog observed `go`. The owner appends `go` only after `_ci_wait_watchdog_ready` saw `ready`. So the writer cannot start unless a watchdog demonstrably forked a live timer.

**Stall/death directions all fail safe:**
- Owner stalled >~5 s before `go`: watchdog's go-gate (500 × 0.01 s) expires → exits 0, never forks timer, never appends `armed`; writer's armed-gate expires → exits 2. Writer never runs unguarded — exactly the reported scenario.
- Owner KILLed before `go` (tested by `owner-dies-before-go`): watchdog exits via gate expiry without a timer and without signalling; writer self-refuses. Asserted: no `timer-started`, watchdog exit marker present.
- Signal during startup: owner's `BUSY` defers the exit; `_ci_stop_watchdog` writes `stop`, TERMs the watchdog; watchdog's state/interrupted checkpoints before the timer fork call `_cwt_cleanup`, so no timer and no `armed`; writer's gate fails on `state != run`. Covered by `start-interrupted`, `ready-write-failure(-signal)`, `ready-race-failure`.
- TERM to the watchdog between timer fork and `armed` append: `_cwt_interrupted` checkpoint triggers cleanup before the append; writer refuses.

**Signal timing / status:** the owner-side wait-retry loop keys on the monotonic `_CI_WATCHDOG_SIGNAL_SEQ`, not on wait status, so repeated same-signal deliveries each force a re-wait for the real child status (tested by `wait-interrupted`, expecting two `waited … 143` and one `waited … 23`). Deferred exit fires only after the watchdog is reaped and the state file removed (`reentrant` case). Lock semantics preserved and tested: writer keeps fd 9, watchdog closes it (`lock-status`).

**New regression test:** `writer-waits-armed` drives `_ci_wait_writer_go armed` against a hand-built `run/ready/go` file and asserts the gate does not return early and returns 0 only once `armed` is appended — a direct regression for the reported defect. Complemented by `timer-waits-go`.

## Minor findings (none important)

1. If the owner is KILLed, neither the watchdog's gate-expiry exits nor the writer remove the mktemp state file — a stale `.ci-watchdog.XXXXXX` remains in `CI_LOG_DIR`. Hygiene only.
2. No test covers the literal "owner alive but stalled past the go-budget" timing; only owner-death is exercised. The behavior is fail-safe by construction, so this is a coverage gap, not a defect.
3. The watchdog appends `armed` without a `kill -0` liveness check on the just-forked timer; a dead timer collapses into the timeout path and TERMs the writer immediately — fail-safe direction, not a risk.
4. The preexisting completion-vs-timeout PID-reuse window (state file is not an absolute PID-reuse guard) remains open, as explicitly scoped.

No edits made; no commands run.
