Coordinator route attribution: Pi OpenRouter invocation: `nvidia/nemotron-3-ultra-550b-a55b:free`.

# Reentrant Watchdog Signal Fix — Independent Correctness Review

## Scope
Review of the reentrant signal fix in `work/agents/resume-ci-watchdog-reentrant/source/tools/ci/{lib/common.sh,ci.sh,tests/watchdog_safe_test.sh}` compared to the baseline in `work/agents/resume-ci-watchdog-safe/source`. Examination focused on:
- Nested signal during active shell builtin `wait`
- Whether `wait` must retry on EINTR
- Pending exit statuses and EXIT trap/lock cleanup ordering
- Test regression injection timing (before vs. during actual `wait`)
- Other correctness regressions
- Exact source hashes

## Executive Summary
The fix correctly addresses the reported reentrant cleanup defect: a signal arriving during `_ci_stop_watchdog` no longer abandons the outer cleanup before state removal. The `_ci_exit_on_signal` / `_CI_WATCHDOG_DEFERRED_EXIT` mechanism defers exit until the busy section completes.

**However, a critical correctness regression exists**: the `wait "$_csw_watch_pid"` call in `_ci_stop_watchdog` does not handle EINTR. If a signal interrupts this `wait` (the exact scenario under test), the `wait` may return early without the watchdog being reaped, yet the code proceeds to remove the state file and clear `_CI_WATCHDOG_BUSY`. This leaves a live watchdog process unsupervised.

The test's injected signal occurs **during** the actual `wait` (correctly), but the production code lacks a retry loop to ensure the watchdog is truly reaped before continuing.

## Source Hashes

| File | Baseline (safe) | Reentrant (reviewed) |
|------|-----------------|----------------------|
| `lib/common.sh` | `5505decbd7d3eb03c571162817c673ea02a3a4436cee5a3fc0017c2beef79b3a` | `cee7da8337920d546ea55c05a9d5414a20ad92f3ef95ec62aed58cf4b2bc820a` |
| `ci.sh` | `34587ed17b2d762dbcd1c82108af599e7076dbfe007ce119a172cb8f8b025e0a` | `f51cfb39c97645cf15d441b135906955efd43d27660f435b150961523453a6f7` |
| `tests/watchdog_safe_test.sh` | `cdde8efc98b4dfd7216f440fdc22d06403c8676bb709bf4b6d389b08713926b3` | `166584419e2b65592765b7ca266309da2ad59b6711613f253280c187c27f5be1` |

---

## Detailed Findings

### 1. Nested Signal During Active Shell Builtin `wait`

**Baseline (safe) behavior:**
```sh
# ci.sh traps
trap '_ci_stop_watchdog; _ci_cleanup_godot_version; exit 129' HUP
trap '_ci_stop_watchdog; _ci_cleanup_godot_version; exit 130' INT
trap '_ci_stop_watchdog; _ci_cleanup_godot_version; exit 143' TERM

# _ci_stop_watchdog (safe)
_ci_stop_watchdog() {
    [ "$_CI_WATCHDOG_BUSY" -eq 0 ] || return 0
    _CI_WATCHDOG_BUSY=1
    ...
    wait "$_csw_watch_pid" 2>/dev/null
    ...
    _CI_WATCHDOG_BUSY=0
    return 0
}
```
When TERM arrives during `wait "$_csw_watch_pid"`:
1. Signal trap runs `_ci_stop_watchdog` → sees `_CI_WATCHDOG_BUSY=1` → returns immediately
2. `_ci_cleanup_godot_version` runs
3. `exit 143` executes → shell exits
4. EXIT trap runs → `_ci_stop_watchdog` sees `_CI_WATCHDOG_BUSY=1` → returns immediately
5. State file **not removed**, watchdog **not reaped** → defect reproduced

**Reentrant fix:**
```sh
# ci.sh traps (reentrant)
trap '_ci_stop_watchdog; _ci_cleanup_godot_version; _ci_exit_on_signal 129' HUP
trap '_ci_stop_watchdog; _ci_cleanup_godot_version; _ci_exit_on_signal 130' INT
trap '_ci_stop_watchdog; _ci_cleanup_godot_version; _ci_exit_on_signal 143' TERM

# lib/common.sh additions
_CI_WATCHDOG_DEFERRED_EXIT=""

_ci_exit_on_signal() {
    if [ "$_CI_WATCHDOG_BUSY" -ne 0 ]; then
        _CI_WATCHDOG_DEFERRED_EXIT="$1"
        return 0
    }
    exit "$1"
}

_ci_stop_watchdog() {
    [ "$_CI_WATCHDOG_BUSY" -eq 0 ] || return 0
    _CI_WATCHDOG_BUSY=1
    ...
    wait "$_csw_watch_pid" 2>/dev/null
    ...
    _CI_WATCHDOG_BUSY=0
    if [ -n "$_CI_WATCHDOG_DEFERRED_EXIT" ]; then
        _csw_deferred_exit="$_CI_WATCHDOG_DEFERRED_EXIT"
        _CI_WATCHDOG_DEFERRED_EXIT=""
        exit "$_csw_deferred_exit"
    fi
    return 0
}
```
When TERM arrives during `wait`:
1. Signal trap runs `_ci_stop_watchdog` → sees busy → returns
2. `_ci_cleanup_godot_version` runs
3. `_ci_exit_on_signal 143` sees busy → sets `_CI_WATCHDOG_DEFERRED_EXIT=143`, returns
4. Control returns to **outer** `_ci_stop_watchdog` (still at the `wait` line)
5. Outer `wait` completes (or returns via EINTR — see Finding 2)
6. Outer cleanup continues: removes state file, clears busy
7. Outer sees deferred exit → `exit 143`
8. EXIT trap runs → `_ci_stop_watchdog` sees `_CI_WATCHDOG_BUSY=0` but `_CI_WATCHDOG_PID=""` and `_CI_WATCHDOG_STOP=""` → no-op
9. `_ci_cleanup_godot_version` runs (idempotent)

**Verdict**: The deferral mechanism is sound and fixes the original defect. The EXIT trap double-invocation is harmless because the outer cleanup clears the watchdog identity variables.

---

### 2. Whether `wait` Must Retry on EINTR — **CRITICAL REGRESSION**

**Production code (`lib/common.sh`, `_ci_stop_watchdog`):**
```sh
_csw_watch_pid="$_CI_WATCHDOG_PID"
_CI_WATCHDOG_PID=""
if [ -n "$_csw_watch_pid" ]; then
    kill -TERM "$_csw_watch_pid" 2>/dev/null
    wait "$_csw_watch_pid" 2>/dev/null   # <-- NO RETRY LOOP
fi
```

**POSIX/shell behavior**: When a signal handler executes during a `wait` builtin, the `wait` may be interrupted and return with a status > 128 (typically 128+signo). The child process (the watchdog) **may still be running**. The shell does not automatically restart the `wait`.

**Scenario**: TERM arrives *during* `wait "$_csw_watch_pid"`:
1. Signal handler runs (sets deferred exit, returns)
2. `wait` builtin is interrupted → returns with status 143 (128+15) or similar
3. Code proceeds: removes state file, clears `_CI_WATCHDOG_BUSY=0`
4. Deferred exit triggers `exit 143`
5. **Watchdog process is still alive** (its TERM handler runs `_cwt_cleanup` which kills its sleep and exits, but this takes non-zero time)
6. Shell exits → kernel sends SIGHUP to process group, but watchdog may have already handled TERM and be in cleanup

**Why this matters**: The watchdog's `_cwt_cleanup` does:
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
If the outer `wait` returns early due to EINTR, the watchdog has received TERM but may not have finished reaping its sleep child. The state file is removed while the watchdog is still in its cleanup. This violates the invariant that the state file exists until the watchdog is fully reaped.

**Test behavior**: The test's `wait` wrapper *does* call `command wait "$@"` after injecting the signal, so it re-waits. But the production code has no such retry.

**Required fix**: A retry loop in `_ci_stop_watchdog`:
```sh
if [ -n "$_csw_watch_pid" ]; then
    kill -TERM "$_csw_watch_pid" 2>/dev/null
    while wait "$_csw_watch_pid" 2>/dev/null; do
        _wstatus=$?
        case $_wstatus in
            12[89]|1[3-9][0-9]) continue ;;  # EINTR range, retry
            *) break ;;
        esac
    done
fi
```
Or more portably, loop until `wait` returns a status ≤ 127 or the specific child is confirmed gone.

**Verdict**: **Unfixed correctness regression**. The fix addresses the exit-ordering defect but introduces a new race where the watchdog may not be fully reaped before state removal.

---

### 3. Pending Exit Statuses and EXIT Trap/Lock Cleanup Ordering

**Deferred exit mechanism**:
- `_CI_WATCHDOG_DEFERRED_EXIT` holds the pending status (129/130/143)
- Only the **most recent** signal's status is preserved (overwrites previous)
- REPORT.md acknowledges: "Repeated signals while cleanup is busy overwrite the pending status with the most recent trap's status"

**Ordering in `_ci_stop_watchdog`**:
1. Set `_CI_WATCHDOG_BUSY=1`
2. Write `stop` to state file
3. Kill + wait watchdog
4. Remove state file
5. Clear `_CI_WATCHDOG_BUSY=0`
6. If deferred exit set → `exit <status>`

**EXIT trap** (`ci.sh`):
```sh
trap '_ci_stop_watchdog; _ci_cleanup_godot_version' EXIT
```

When deferred exit triggers (step 6):
- Shell begins exit → EXIT trap fires
- EXIT trap's `_ci_stop_watchdog` sees `_CI_WATCHDOG_BUSY=0` (cleared at step 5)
- But `_CI_WATCHDOG_PID=""` (cleared at step 3) and `_CI_WATCHDOG_STOP=""` (cleared at step 4)
- So EXIT trap's `_ci_stop_watchdog` does nothing harmful
- `_ci_cleanup_godot_version` runs (idempotent, safe)

**Lock descriptors** (`_CI_LOCK_HELD`):
- Unrelated to watchdog busy flag
- Closed by `_ci_close_lock_fds` in watchdog subshell at start
- Export worker closes them explicitly after export
- No interaction with deferred exit mechanism

**Verdict**: Ordering is correct. The EXIT trap double-invocation is benign because identity variables are cleared. Lock descriptor handling is unaffected.

---

### 4. Test Regression Injection: Before vs. During Actual `wait`

**Test's `wait` wrapper** (`watchdog_safe_test.sh`):
```sh
wait() {
    if [ "$WATCHDOG_TEST_MODE" = reentrant ] &&
        [ "$_CI_WATCHDOG_BUSY" -eq 1 ] && [ "$#" -eq 1 ] &&
        [ "$1" = "${_csw_watch_pid:-}" ] &&
        [ ! -e "$WATCHDOG_TEST_CASE/reentrant-triggered" ]; then
        : >"$WATCHDOG_TEST_CASE/reentrant-triggered"
        printf 'reentrant-trigger busy=1\n' >>"$WATCHDOG_TEST_CASE/events.log"
        kill -TERM "$$"
    fi
    printf 'wait %s\n' "$*" >>"$WATCHDOG_TEST_CASE/waits.log"
    command wait "$@"
    _wtt_wait_rc=$?
    printf 'waited %s %s\n' "$*" "$_wtt_wait_rc" >>"$WATCHDOG_TEST_CASE/waits.log"
    return "$_wtt_wait_rc"
}
```

**Injection condition**:
- `WATCHDOG_TEST_MODE = reentrant`
- `_CI_WATCHDOG_BUSY = 1` (inside busy section)
- Exactly one argument (the PID)
- Argument matches `_csw_watch_pid` (the watchdog PID from outer scope)
- Not yet triggered

**Timing**: The signal is sent **during** the `command wait "$@"` call — i.e., while the shell builtin `wait` is actively blocking on the watchdog PID. This correctly simulates the production scenario where a signal arrives during the `wait` in `_ci_stop_watchdog`.

**Verdict**: Test injection occurs **during actual wait**, not before. This is correct and exercises the exact race condition.

---

### 5. Other Correctness Regressions Identified

#### 5.1 Watchdog's Own `wait` in `_cwt_cleanup` (Pre-existing, Not Introduced by Fix)
```sh
_cwt_cleanup() {
    _cwt_interrupted=1
    if [ -n "$_cwt_sleep_pid" ]; then
        kill -TERM "$_cwt_sleep_pid" 2>/dev/null
        wait "$_cwt_sleep_pid" 2>/dev/null  # No EINTR handling
    fi
    exit 0
}
```
Same EINTR vulnerability. If a signal arrives during this `wait`, the sleep child may not be reaped before watchdog exits. The sleep becomes orphaned (reaped by init). Low severity (bounded 3s sleep in test, 2-3s grace in production).

#### 5.2 `ci_run_bounded` / `ci_run_godot` Main Child `wait` (Pre-existing)
```sh
wait "$_pid" 2>/dev/null
_rc=$?
_ci_stop_watchdog
```
If signal arrives during this `wait`, signal trap runs `_ci_stop_watchdog` (stops watchdog) then exits. Shell exit cleans up main child via kernel. Acceptable.

#### 5.3 Signal Status Overwriting (Documented Behavior)
Multiple signals during busy period: only the last status is deferred. REPORT.md acknowledges this. Not a regression, but a behavioral constraint.

#### 5.4 Test's `wait` Wrapper Assumes Restartable `wait`
The test calls `command wait "$@"` after injecting `kill -TERM "$$"`. In bash/dash, a `wait` interrupted by a signal handler **does not automatically restart** — it returns with EINTR status. The test's wrapper then returns that status. This may not match all shell behaviors but is acceptable for the test's purpose (it verifies the deferred exit path executes).

---

## Evidence Summary

| Aspect | Finding | Severity |
|--------|---------|----------|
| Nested signal during `wait` | Fixed by deferral mechanism | — |
| `wait` EINTR retry in `_ci_stop_watchdog` | **Missing** — watchdog may not be reaped before state removal | **Critical** |
| Deferred exit status handling | Correct (last signal wins) | — |
| EXIT trap double-invocation | Benign (identity vars cleared) | — |
| Lock descriptor cleanup | Unaffected | — |
| Test injection timing | During actual `wait` (correct) | — |
| Watchdog's internal `wait` EINTR | Pre-existing, low severity | Minor |
| Main child `wait` EINTR | Pre-existing, acceptable | — |

---

## Verdict

**The reentrant fix correctly resolves the original exit-ordering defect** (nested signal abandoning outer cleanup before state removal). The `_ci_exit_on_signal` / `_CI_WATCHDOG_DEFERRED_EXIT` mechanism is sound.

**However, a critical correctness regression is introduced**: the `wait "$_csw_watch_pid"` in `_ci_stop_watchdog` lacks EINTR handling. If a signal interrupts this `wait` (the exact scenario the fix targets), the `wait` may return early without the watchdog being fully reaped, yet the code proceeds to remove the state file and clear the busy flag. This leaves a window where the watchdog is still cleaning up its sleep child while the state file is gone.

**Recommendation**: Add a retry loop around `wait "$_csw_watch_pid"` in `_ci_stop_watchdog` to ensure the watchdog is confirmed reaped before state removal and busy-flag clearing. The loop should handle EINTR (status > 128) by re-waiting.

The test correctly injects the signal during the actual `wait` and validates the deferred-exit path, but it does not catch the EINTR gap because its `wait` wrapper re-waits after signal injection.