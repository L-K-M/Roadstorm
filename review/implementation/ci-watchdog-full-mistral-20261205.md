# CI watchdog full-mistral review

Reviewer: Mistral Large 4 via `pi-mistral`, 2026-12-05. Frozen earlier candidate; the timer-orphan finding was addressed. Its single-shell evidence statement was stale: both sh and Dash were run independently. Base: `7a6f0d0`. Static inspection; no independent execution is implied.

# Static review: watchdog lifecycle in frozen candidate 7f15ec5 (base 7a6f0d0)

Scope: `work/agents/resume-watchdog-integration/source/tools/ci/lib/common.sh` (watchdog section, lines ~68–330, plus `ci_run_bounded`/`ci_run_godot`/`ci_find_godot`), `tools/ci/tests/watchdog_safe_test.sh`, `tools/ci/tests/run_tests.sh`, ci.sh traps, and `strict-build.log`. Read-only; nothing executed. I compared against the base version of the same file in the main checkout.

## Verdict per review axis

**Readiness state — fixed.** Base returned from `_ci_start_watchdog` immediately after forking, so a fast writer could finish before the child installed its trap (the early-startup race). The candidate adds a two-line state file (`run` + `ready`, `_ci_watchdog_is_ready`, common.sh:122–131), a bounded readiness wait (`_ci_wait_watchdog_ready`, :133–152, ~5 s cap with a POSIX 1 s fallback), and the `ready` marker is appended only after the trap is installed and the timer PID is recorded (:199–203). Sound.

**Signal deferral — fixed.** `_CI_WATCHDOG_BUSY` is set before the writer fork in both callers (:280, :313), `_ci_exit_on_signal` records `_CI_WATCHDOG_DEFERRED_EXIT` instead of exiting while busy (:104–119), and `_ci_start_watchdog` runs `_ci_stop_watchdog` after readiness if an exit was deferred (:221–224); `_ci_stop_watchdog` performs the deferred exit only after reaping the watchdog and removing state (:240–248). ci.sh's traps (ci.sh:46–49, 2359–2360) match this contract. The `start-interrupted` test (rc 143 plus initialized-marker plus no leftover state file) is direct evidence.

**Direct timer signal disposition — fixed.** Timer children are inner subshells that reset HUP/INT/TERM and honor the inherited interrupted flag (:186–190, :211–215), so a pre-exec TERM terminates the timer by default disposition rather than being lost. The watchdog's cleanup now loops its `wait` on a signal-sequence counter instead of a single wait (:148–156), and `_ci_stop_watchdog` retries the wait only when the trap sequence advanced, never on child status (:205–213) — the loop terminates because a second `wait` on a reaped PID returns immediately.

**Startup failure — fixed.** Base called `ci_die` inside the watchdog (killing the whole shell, leaving the writer unsupervised). The candidate reserves the state file *before* forking the writer (`_ci_prepare_watchdog`, :158–170), bounds startup, and on failure KILLs + reaps the watchdog, removes state, returns 1; callers then kill the writer and `ci_die` (:284–288, :318–322).

**PID reuse — mitigated, residual acknowledged.** The target is always a direct child reaped by the parent before `_ci_stop_watchdog` runs, and the watchdog rechecks the state file immediately before each target signal (:205, :218). A residual window remains (watchdog past its recheck while the parent's `wait` returns and `stop` is being written), and the code explicitly documents the state file is "not an absolute PID-reuse guard" (:81–84). Bounded and honestly documented; not a practical defect under parent supervision.

**Lock ownership — correct.** Watchdog and bounded child close `_CI_LOCK_HELD` descriptors; the engine writer intentionally keeps them (:292–298). `lock-status` test asserts fd9=open in writer and parent, fd9=closed in the watchdog sleep, and exact statuses 23/37 preserved.

**Portability — good.** No `/bin/sh`-isms beyond POSIX; fractional-sleep probe with fallback; mktemp templates; test harness refuses to default to /tmp and requires an absolute private TMPDIR. Only one worker shell (`sh`) is exercised — the macOS/Linux/busybox claim is untested across shells.

**Timeouts — bounded.** Readiness ~5 s; harness sleeps are capped (`sleep 6`, `sleep 4`, fake sleeps capped at 3 s); `run_tests.sh` adds a live `ci_run_bounded` hang-kill timing case.

**Test evidence — code is strong, recorded evidence is missing.** `watchdog_safe_test.sh` is hermetic and pins only `$!`-owned children; the discovery case proves the former command-substitution sidecar is gone (in-shell bounded call, trap owns watchdog, no writer-signal, state and version tmp removed, rc 143). However, the candidate's `strict-build.log` ends at line 649 (`==> validate: tooling self-test`) with **no `[ci-selftest]`/PASS output** — the frozen log does not record the watchdog suite passing.

## Remaining defects / limitations

1. **Orphaned timer on failed startup (minor, benign):** the KILL path in `_ci_start_watchdog` (:209–216) can leave the timer `sleep` running up to the full timeout (default 300 s). It holds no lock fds and sends no signals once the watchdog is dead, so it is harmless but lingers.
2. **PID-reuse window** as above — real but tiny, and disclosed in comments.
3. **Tests are single-shell and partly white-box:** `reentrant`/`wait-interrupted` inject signals through mocked `wait` wrappers and a fake watchdog body, so they prove the stop/retry logic, not the production watchdog's own signal-during-sleep path (that is only covered indirectly via `start-interrupted`/`discovery`).
4. **Evidence gap:** no recorded passing run of `watchdog_safe_test.sh` in the frozen tree; `strict-build.log` is truncated before the self-test output.

Overall: the prior review's early-startup race and sidecar risks are genuinely fixed by the readiness handshake, pre-fork state reservation, in-shell bounded discovery call, and deferral machinery; no new correctness defects found in the reviewed sections, with the minor orphaned-timer note and the disclosed PID-reuse residual as the only leftovers.
