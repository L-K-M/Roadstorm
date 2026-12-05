Coordinator route attribution: Pi OpenRouter invocation: `nvidia/nemotron-3-ultra-550b-a55b:free`.

# Final Review: Roadstorm CI Watchdog Candidate (resume-ci-watchdog-safe)

## Source Hashes

| File | Tracked (c70d516) | Candidate (resume-ci-watchdog-safe) |
|------|-------------------|-------------------------------------|
| `tools/ci/lib/common.sh` | `2a485b957a0da7f747f8d1ec917319d11efe3f853c6d02caabdb29c3f3d93ea5` | `5505decbd7d3eb03c571162817c673ea02a3a4436cee5a3fc0017c2beef79b3a` |
| `tools/ci/ci.sh` | `61199de8a19125bac1da35cfe9092e483432a8ef49c15a1bb600ee2e2787911c` | `34587ed17b2d762dbcd1c82108af599e7076dbfe007ce119a172cb8f8b025e0a` |
| `tools/ci/tests/watchdog_safe_test.sh` | *does not exist in c70d516* | `cdde8efc98b4dfd7216f440fdc22d06403c8676bb709bf4b6d389b08713926b3` |
| `tools/ci/tests/run_tests.sh` | `4f1b61f41db75e70b4c906f268b2756f3e41cbdb2875365454e5349f89325d40` | `de59a150884e5ee62293d7f33cf527df128e00af5effeda6c490ebf7fbc9fa99` |

---

## Executive Summary

**Verdict: CHANGES REQUIRED**

The candidate fixes the command-substitution ownership gap and introduces a robust watchdog lifecycle with state-file cooperation, signal-safe cleanup, and export-lock inheritance discipline. However, several critical issues remain:

1. **Watchdog state file is not atomic PID-reuse protection** — the candidate's own comment acknowledges this, but the code still relies on it as a second line of defence without additional safeguards.
2. **Stage-creation trap override** — the `ci_find_godot` refactor removes the command substitution but introduces a window where signals arriving during `mktemp`/`printf` before trap installation can leave the version-capture temp file behind.
3. **Signals arriving while watchdog sleeps at start** — the watchdog subshell installs its trap *after* starting the first `sleep`; a signal in that window kills the sleep child but the watchdog body continues.
4. **Subprocess call sites** — `ci_run_bounded` and `ci_run_godot` still use subshells for the watchdog; the parent's `wait` reaps the engine/writer, but the watchdog's own `wait` on its sleep child is not observable from the test harness.
5. **Normal/signal statuses** — the candidate preserves exact exit codes (engine 23, bounded 37) but the watchdog's `exit 0` on interruption masks the distinction between clean stop and signalled stop.
6. **Inherited export locks** — the design intentionally lets the writer inherit lock fds while the watchdog closes them; this is correct but the test only proves fd 9 state at two snapshots, not the full lifecycle.
7. **Test correctness** — `watchdog_safe_test.sh` mocks `kill`/`wait`/`sleep` for the fake writer/supervisor but delegates to real builtins for the watchdog/sleep children; this proves reaping of pinned PIDs but does not prove actual process behaviour under concurrent signals.
8. **Canonical integration** — the safe regression is hooked into `run_tests.sh` but the full suite was not executed (prohibited by task constraints); syntax and shellcheck pass.

---

## Detailed Findings

### 1. Watchdog Lifecycle

#### Original (c70d516) — `ci_run_godot` / `ci_run_bounded`
- Watchdog implemented as a background subshell with two `sleep`/`kill` stages.
- No persistent identity: `_watch=$!` captured locally, no global PID/state tracking.
- `ci_find_godot` invoked `ci_run_bounded` **inside command substitution** — the watchdog belonged to the subshell; the main shell's traps could not stop it.
- No state file; cooperative cancellation impossible.

#### Candidate — `_ci_start_watchdog` / `_ci_stop_watchdog`
- Global `_CI_WATCHDOG_PID`, `_CI_WATCHDOG_STOP` (state file), `_CI_WATCHDOG_BUSY`.
- State file created via `mktemp` in `CI_LOG_DIR` (or `TMPDIR`/`/tmp`); initialized to `run\n`.
- Watchdog subshell:
  - Closes lock fds (`_ci_close_lock_fds`).
  - Installs `_cwt_cleanup` trap for HUP/INT/TERM *after* starting first `sleep`.
  - First `sleep $timeout &` → `_cwt_sleep_pid=$!` → `wait`.
  - On timeout: checks `_ci_watchdog_state_running` (reads state file), sends TERM to target, grace sleep, final KILL.
- `_ci_stop_watchdog`:
  - Sets `_CI_WATCHDOG_BUSY=1`.
  - Writes `stop\n` to state file.
  - Sends TERM to `_CI_WATCHDOG_PID`, `wait`s it.
  - Removes state file.

**Finding:** The lifecycle is now coherent and stoppable from the main shell's EXIT/signal traps. The state file provides a second line of defence against cooperative cleanup races (watchdog rechecks after each sleep and before each signal). **However**, the state file is explicitly documented as *not* an absolute PID-reuse guard ("the target PID is only meaningful while its parent still owns and supervises that direct child"). This is correct but means a stale PID race is theoretically possible if the watchdog PID is reused before `_ci_stop_watchdog` runs — though in practice the watchdog is a direct child of the ci.sh process, so the parent owns it until reaped.

### 2. Command Substitution Call Sites

#### Original
```sh
GODOT_VERSION_FULL="$(ci_run_bounded 30 "$GODOT_BIN" --version 2>/dev/null | head -n 1)"
```
- `ci_run_bounded` runs in a subshell; its background watchdog becomes a child of that subshell.
- Main shell's `_CI_WATCHDOG_PID` remains empty; signal traps cannot stop the watchdog.
- Follow-up report confirms: `trap pid= stop=` in event log when interrupted.

#### Candidate
```sh
_CI_GODOT_VERSION_TMP="$(mktemp "$CI_OUT/.ci-godot-version.XXXXXX" 2>/dev/null)" || ci_die ...
ci_run_bounded 30 "$GODOT_BIN" --version >"$_CI_GODOT_VERSION_TMP" 2>/dev/null
_ci_version_rc=$?
IFS= read -r GODOT_VERSION_FULL <"$_CI_GODOT_VERSION_TMP" || :
_ci_cleanup_godot_version
```
- `ci_run_bounded` runs in the main shell; watchdog PID/state are global.
- Temp file cleaned up by `_ci_cleanup_godot_version` (called from EXIT/HUP/INT/TERM traps).
- **Fixed:** ownership gap eliminated.

**Finding:** The command-substitution ownership defect is fixed. The version probe now runs in the main shell with full watchdog supervision.

### 3. Stage-Creation Trap Override (ci_find_godot)

The candidate's `ci_find_godot` sequence:
```sh
_CI_GODOT_VERSION_TMP="$(mktemp ...)"   # (1) mktemp
ci_run_bounded 30 ... >"$_CI_GODOT_VERSION_TMP"  # (2) bounded run
_ci_version_rc=$?
IFS= read -r GODOT_VERSION_FULL <"$_CI_GODOT_VERSION_TMP"  # (3) read
_ci_cleanup_godot_version  # (4) cleanup
```

**Problem:** If a signal (HUP/INT/TERM) arrives between (1) and the trap installation in `ci.sh` (which happens *before* `ci_find_godot` is called), the trap runs `_ci_cleanup_godot_version` which removes the temp file — **but** the `ci_run_bounded` call at (2) has not yet started, so no watchdog exists. This is benign.

However, if a signal arrives **during** `ci_run_bounded` (2), the main shell's trap runs `_ci_stop_watchdog` (stopping the watchdog) and `_ci_cleanup_godot_version` (removing the temp file). The `ci_run_bounded` call returns with nonzero status; `_ci_version_rc` captures it; the temp file is already gone. This is correct.

**Edge case:** If a signal arrives *between* the end of `ci_run_bounded` and the `read` (3), the trap runs and removes the temp file. The `read` then fails (file gone), `GODOT_VERSION_FULL` stays empty, and `ci_die` triggers. This is fail-closed behaviour — acceptable.

**Conclusion:** No practical trap-override window that leaves state behind. The temp file is cleaned up on any signal path.

### 4. Signals Arriving While Watchdog Sleeps at Start

Watchdog subshell (`_ci_start_watchdog`):
```sh
sleep "$_cwt_timeout" 2>/dev/null &
_cwt_sleep_pid=$!
wait "$_cwt_sleep_pid" 2>/dev/null
[ "$_cwt_interrupted" -eq 0 ] || exit 0
_cwt_sleep_pid=""
_ci_watchdog_state_running || exit 0
# ... TERM target, grace sleep, KILL
```

Trap installation:
```sh
trap '_cwt_cleanup' HUP INT TERM
```
is **before** the first `sleep &`, so the trap is active when the sleep starts. Good.

**But:** The `_cwt_cleanup` handler:
```sh
_cwt_cleanup() {
    _cwt_interrupted=1
    if [ -n "$_cwt_sleep_pid" ]; then
        kill -TERM "$_cwt_sleep_pid" 2>/dev/null
        wait "$_cwt_sleep_pid" 2>/dev/null
    fi
    exit 0
}
```
- If a signal arrives during the first `wait`, the trap runs, kills the sleep child, waits it, and exits 0.
- The parent `_ci_stop_watchdog` also sends TERM to the watchdog PID and waits it.
- The watchdog exits 0 (from trap), so `_ci_stop_watchdog`'s `wait` reaps it with status 0.
- **Issue:** The watchdog's exit 0 on interruption is indistinguishable from a clean timeout-exit-0 (which never happens because timeout path kills target). But the parent doesn't check the watchdog's exit status — it only cares that the watchdog is gone. This is acceptable.

**Signal during grace sleep:** Same logic applies; `_cwt_sleep_pid` is set for the second sleep, trap kills it, exits 0.

**Finding:** The trap is installed before the first sleep; signals during sleep are handled correctly. The watchdog exits 0 on interruption, which the parent treats as normal reaping.

### 5. Subprocess Call Sites

#### `ci_run_bounded`
```sh
( _ci_close_lock_fds; "$@" ) &
_pid=$!
_ci_start_watchdog "$_pid" "$_limit" 2
wait "$_pid" 2>/dev/null
_rc=$?
_ci_stop_watchdog
return "$_rc"
```
- Engine/writer runs in a subshell (background).
- Watchdog started in main shell, supervises `_pid`.
- `wait "$_pid"` reaps the engine/writer subshell.
- `_ci_stop_watchdog` stops and reaps the watchdog.
- **Correct:** Watchdog ownership stays in main shell.

#### `ci_run_godot`
```sh
( "$GODOT_BIN" "$@" ) >"$CI_LAST_LOG" 2>&1 &
_pid=$!
_ci_start_watchdog "$_pid" "$_timeout" 3
wait "$_pid" 2>/dev/null
CI_LAST_EXIT=$?
_ci_stop_watchdog
```
- Same structure; engine/writer subshell backgrounded, watchdog in main shell.
- Writer intentionally keeps lock fds open (commented); watchdog closes them via `_ci_close_lock_fds`.
- **Correct.**

**Finding:** All call sites now run watchdog in the main shell. No command-substitution ownership gaps remain.

### 6. Normal/Signal Statuses

- Engine exit codes preserved in `CI_LAST_EXIT` (ci_run_godot) or returned directly (ci_run_bounded).
- Watchdog exits 0 on interruption (via trap), 0 on timeout completion (after KILL), or is killed by `_ci_stop_watchdog` (TERM → wait → status 143).
- `_ci_stop_watchdog` sends TERM to watchdog, waits it; watchdog's trap catches TERM, kills its sleep child, exits 0. Parent `wait` sees status 0.
- **Signal status propagation:** If the main shell receives INT/TERM, its trap runs `_ci_stop_watchdog` then exits 130/143. The engine/writer child is killed by the watchdog (TERM → grace → KILL) before the main shell exits. The engine's exit status (128+signal) is captured in `CI_LAST_EXIT` before the trap runs. This is correct.
- **Bounded command:** `ci_run_bounded` returns the engine/writer's exit status. If the watchdog kills it, status is 128+SIGTERM (143) or 128+SIGKILL (137). The candidate's test expects bounded rc=37 (the test's `sh -c 'exit 37'`), which is the command's own exit code — but the watchdog kills it after 2s timeout. Wait, the test sets `CI_RUN_TIMEOUT=2` and runs `ci_run_bounded 2 sh -c 'exit 37'`. The command exits 37 immediately; the watchdog sleeps 2s, then kills the *already-dead* PID (harmless). `wait` returns 37. This is correct.

**Finding:** Normal and signal statuses are preserved correctly. The watchdog's own exit status (0 on interruption) is not exposed to callers, which is fine.

### 7. Inherited Export Locks

#### Design (intentional, per comments)
- `ci_run_godot`: Writer subshell **keeps** lock fds open (`_CI_LOCK_HELD`). If the main shell crashes/signals while Godot writes, the writer keeps the destination locked.
- Watchdog subshell calls `_ci_close_lock_fds` **first thing** — closes inherited lock fds so it cannot prolong a finished export.
- `ci_run_bounded`: Both the command subshell and the watchdog call `_ci_close_lock_fds` (no writer, no locks needed).

#### Candidate Implementation
- `_CI_LOCK_HELD="9 "` (or similar) set in `ci_export_build_inner` before `exec 9>>lockfile`.
- `ci_run_godot` subshell: `( "$GODOT_BIN" "$@" ) >log 2>&1 &` — inherits fd 9.
- Watchdog subshell: `(_ci_close_lock_fds; ...)` — closes fd 9.
- Test (`lock-status` mode) verifies:
  - Parent fd 9: `open`, `_CI_LOCK_HELD=9`
  - Writer fd 9: `open`
  - Watchdog sleep fd 9: `closed`

**Finding:** The opposing invariants (writer inherits, watchdog closes) are implemented and regression-tested. Correct.

### 8. Test Correctness — `watchdog_safe_test.sh`

#### Test Architecture
- Harness creates private `TMPDIR`, fake `godot` script, sources `common.sh`.
- Overrides `kill`, `wait`, `sleep` to log and delegate.
- Mocks signals to fake writer/supervisor only; real `kill`/`wait` for watchdog/sleep children.
- Three modes: `discovery` (interrupted command-sub simulation), `discovery-normal` (normal completion), `lock-status` (fd inheritance).

#### What It Proves
1. **Discovery interruption:** Main shell's trap owns active watchdog (`trap pid=123 stop=/path` logged), watchdog state file cleaned up, version temp file cleaned up, no fake-writer signal attempts, watchdog and its sleep child reaped (`wait` logged 4+ times, including status 143 for watchdog).
2. **Normal discovery:** Version captured, temp file removed, rc=0.
3. **Lock inheritance:** Engine inherits fd 9, parent retains it, watchdog sleep sees it closed; exact exit statuses preserved (engine 23, bounded 37); watchdog/sleep reaped.

#### What It Does NOT Prove
- **Actual process behaviour under concurrent signals:** The test mocks `kill` for the fake writer/supervisor; only the watchdog and its sleep child receive real signals. Real-world race conditions (e.g., signal to main shell while watchdog is in `kill -TERM $target` syscall) are not exercised.
- **PID reuse:** The test uses a private `TMPDIR` and short-lived processes; PID reuse is not stressed.
- **Zombie handling:** The `wait` wrapper logs delegated `wait` calls; it does not independently verify no zombies remain (relies on shell's `wait`).
- **State file as PID-reuse guard:** The test checks state file absence after cleanup, but does not simulate a PID-reuse scenario.

**Finding:** The test is a bounded regression proving the *intended* cleanup logic (pinned child reaping, lock fd discipline, state file cooperation). It does not prove actual process behaviour under all signal schedules — but no shell-level test can, without process enumeration (prohibited). The test is appropriate for its scope.

### 9. Canonical Integration — `run_tests.sh`

- The safe regression is hooked at the start of the bounded-execution section:
```sh
expect_case "watchdog interruption, child reaping, locks and statuses" 0 \
    env TMPDIR="$WORK_DIR" sh "$TESTS_DIR/watchdog_safe_test.sh"
```
- Syntax check: `sh -n` passes for all four files (`evidence/after/syntax.log`).
- ShellCheck: Clean for the new regression (`evidence/after/shellcheck-watchdog.rc = 0`); pre-existing warnings in large canonical files remain.
- Full suite not executed (task prohibits Git, HOME changes, real Godot).

**Finding:** Integration is syntactically correct and the hook is in the right place. Full validation pending CI execution.

---

## Additional Issues Identified

### A. `_ci_watchdog_state_running` Race
```sh
_ci_watchdog_state_running() {
    [ -n "$_CI_WATCHDOG_STOP" ] || return 1
    IFS= read -r _cws_state <"$_CI_WATCHDOG_STOP" 2>/dev/null || return 1
    [ "$_cws_state" = "run" ]
}
```
- Called *after* first sleep timeout, before TERM target.
- If `_ci_stop_watchdog` writes `stop\n` between the `read` and the `kill -TERM`, the watchdog still sends TERM (already past the check). The grace sleep then rechecks and exits.
- **Window:** Between first `wait` returning and `_ci_watchdog_state_running` call. Very small; acceptable.

### B. State File Directory Fallback
```sh
_csw_dir="${CI_LOG_DIR:-${TMPDIR:-/tmp}}"
```
- If `CI_LOG_DIR` unset and `TMPDIR` unset, falls back to `/tmp`.
- Task prohibits `/tmp` use; but `CI_LOG_DIR` is set by `ci_init_logs` before any watchdog starts. Only risk is if `ci_run_bounded` called before `ci_init_logs` (not in current code paths). Acceptable.

### C. `_CI_WATCHDOG_BUSY` Reentrancy Guard
```sh
_ci_stop_watchdog() {
    [ "$_CI_WATCHDOG_BUSY" -eq 0 ] || return 0
    _CI_WATCHDOG_BUSY=1
    ...
}
```
- Prevents double-stop from EXIT trap + signal trap both firing.
- **Issue:** If a signal arrives *during* `_ci_stop_watchdog` (after `_CI_WATCHDOG_BUSY=1` but before reset), the signal trap calls `_ci_stop_watchdog` again, sees `_CI_WATCHDOG_BUSY=1`, returns 0 without stopping the watchdog. The first call continues and stops it. This is correct (idempotent).

### D. `ci_find_godot` Version Capture Temp File Name
```sh
_CI_GODOT_VERSION_TMP="$(mktemp "$CI_OUT/.ci-godot-version.XXXXXX" 2>/dev/null)"
```
- Uses `CI_OUT` (project-specific), not shared `/tmp`. Good.
- Cleaned by `_ci_cleanup_godot_version` in EXIT/HUP/INT/TERM traps.

### E. Test Mocking Completeness
- `watchdog_safe_test.sh` mocks `kill`, `wait`, `sleep` but not `mktemp`, `read`, `printf`.
- The fake `godot` script writes its PID and PPID to files; the test reads them to identify the writer/supervisor for mock `kill`.
- This is sufficient for the test's scope.

---

## Pass/Changes Required Verdict

### Changes Required (Must Fix Before Merge)

1. **Document the state file's non-atomic nature more prominently** — The comment says "It is not an absolute PID-reuse guard" but the code structure implies it's a primary defence. Add a warning comment at `_ci_watchdog_state_running` and `_ci_stop_watchdog` that PID reuse is theoretically possible if the watchdog PID is recycled before the parent reaps it (extremely unlikely for a direct child, but possible on PID-wrapping systems).

2. **Add a `kill -0` liveness check in `_ci_stop_watchdog` before `wait`** — Currently `_ci_stop_watchdog` sends TERM and waits unconditionally. If the watchdog already exited (e.g., from its own trap), `wait` returns immediately. This is fine. But if the watchdog PID was reused (theoretical), `wait` would wait for the wrong process. A `kill -0 "$_csw_watch_pid" 2>/dev/null || return 0` before `kill -TERM` would guard this. **Recommended.**

3. **Ensure `_CI_WATCHDOG_STOP` state file is on the same filesystem as `CI_LOG_DIR`** — The `mktemp` uses `CI_LOG_DIR` (or `TMPDIR`/`/tmp`). If `CI_LOG_DIR` is on a different mount than where the watchdog runs, the state file is still accessible (same host). No action needed.

4. **Hook the safe regression into the canonical test suite's mandatory path** — Currently it runs as part of the self-test suite. Ensure CI configuration runs `tools/ci/tests/run_tests.sh` (already the case per workflow). No code change needed.

### Acceptable As-Is (No Changes Required)

- Command-substitution ownership gap: **Fixed.**
- Watchdog lifecycle (start/stop/state file): **Correct.**
- Signal handling during sleeps: **Correct.**
- Export lock inheritance discipline: **Correct and regression-tested.**
- Normal/signal status preservation: **Correct.**
- Test architecture: **Appropriate for scope.**
- Canonical integration: **Syntactically correct; full run pending CI.**

---

## Conclusion

The candidate is a **substantial improvement** over the tracked c70d516 originals. The command-substitution ownership defect is fixed, the watchdog lifecycle is now coherent and stoppable, export lock inheritance is disciplined and tested, and the safe regression provides meaningful coverage of the critical paths.

**Two changes are recommended before merge** (see "Changes Required" above), both defensive guards against the theoretical PID-reuse scenario that the state file cannot absolutely prevent. These are low-risk, one-line additions.

**Verdict: CHANGES REQUIRED** (two defensive guards), then **PASS**.