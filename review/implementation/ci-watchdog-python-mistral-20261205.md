# CI watchdog python-mistral review

Reviewer: Mistral Large 4 via `pi-mistral`, 2026-12-05. Frozen earlier candidate. Its claim that a cleared BUSY flag makes _ci_stop_watchdog a no-op is incorrect; the guard returns only when BUSY is nonzero. Base: `7a6f0d0`. Static inspection; no independent execution is implied.

Read-only recheck complete. I reviewed all three files in full (common.sh 1959 lines, ci.sh 2648 lines, watchdog_safe_test.sh), focused on the areas you listed. No edits, no commands run.

## Verdict: no important defects found in scope; the orphan fix is correctly implemented

### 1. The ci_python3 orphan fix — confirmed
- The two real bounded call sites are now direct interpreters: `ci.sh:355` and `ci.sh:383` both use `ci_run_bounded 10 python3 -I -c ...` (not the `ci_python3` wrapper).
- Dispatch in `ci_run_bounded` (common.sh:355-358) is `case "$(command -v "$1")" in */*) exec "$@" ;; *) "$@" ;; esac`. For `python3`, `command -v` returns a slash-containing path, so the writer subshell `exec`s python3 directly. The watchdog's TERM then reaches the real Python PID (the watchdog targets the `$!`-pinned writer, which is now Python itself). The remaining `ci_python3` use at `ci.sh:2498` (pack inventory) is an unbounded command substitution, not a bounded call, so it cannot orphan a watchdog-supervised child.
- The `timeout-python` / `timeout-python-wrapper` test modes cover exactly this distinction, and the harness asserts `writer-term` exists and `writer-survived` does not.

### 2. Cooperative startup timeout — sound
`_ci_wait_watchdog_ready` is bounded (~5 s: 500 x 0.01 s, or 5 x 1 s on POSIX-only sleep). On failure, `_ci_start_watchdog` writes `stop` to the state file *before* TERMing the watchdog (so a just-forked timer is reaped by its direct parent), waits with a signal-seq-guarded loop, removes the state file, and returns 1; `ci_run_bounded`/`ci_run_godot` then propagate `_CI_WATCHDOG_DEFERRED_EXIT` if a trap fired. State allocation (`_ci_prepare_watchdog`) happens before any writer is forked, so an allocation failure never leaves an unsupervised writer.

### 3. Timer reaping — sound
The watchdog child reaps its sleep via `wait "$_cwt_sleep_pid"` inside `_cwt_cleanup`, looping on the monotonic `_cwt_signal_seq` so a trap interrupting `wait` forces another wait for the same child. The owner side (`_ci_stop_watchdog` and the readiness-failure path) does the same seq-guarded wait on the watchdog PID. All waits are on `$!`-pinned direct children; the test's `waits.log` assertions verify reaping by status, not process-table inspection.

### 4. Signal deferral — sound
`_ci_exit_on_signal` increments `_CI_WATCHDOG_SIGNAL_SEQ` and defers only while `_CI_WATCHDOG_BUSY` is set; the outer `_ci_stop_watchdog` performs the deferred exit only after the watchdog is reaped and state removed. ci.sh's EXIT/HUP/INT/TERM traps all call `_ci_stop_watchdog` first, and `ci_run_godot`/`ci_run_bounded` keep the watchdog in the main shell (the `--version` probe at common.sh:683 redirects the function call in-place, not via command substitution). The `reentrant` and `wait-interrupted` test modes exercise the nested-trap and repeated-same-signal paths and assert rc 143 with the watchdog reaped.

### 5. Gate behavior — sound
`ci_log_gate` fails on anchored error lines; `ci_log_warning_gate` is fatal only under strict warnings and always prints lines; the Jolt matcher is message-shape based, not substring. In `ci_run_one_test` the verdict is recorded only after all four signals (exit, log errors, Jolt, strict warnings), matching the documented ordering fix.

### 6. Dispatch — sound
The trailing `case "$CI_COMMAND"` covers every command; unknown commands exit `CI_USAGE`. The executable/function split in `ci_run_bounded` preserves function commands (test asserts rc 37 for a function) and execs real executables.

## Minor observations (not important defects)
- `ci.sh:2498`: the pack-inventory run via `ci_python3` is not watchdog-bounded; a hung checker would hold the export locks indefinitely. Outside the orphan issue, but a hang risk.
- Latent, currently unreachable: in `_ci_start_watchdog`'s tail, `_CI_WATCHDOG_BUSY` is cleared *before* the deferred-exit check, so if `_CI_WATCHDOG_DEFERRED_EXIT` were set there, the `_ci_stop_watchdog` call would no-op on the BUSY guard and the deferred exit would be dropped. No in-repo trap ordering can reach this (all call `_ci_stop_watchdog` first while BUSY=1), so it is defensive dead code rather than a live defect.

Scope-limited verdict: the previously reported orphan-Python defect is fixed at both real call sites, and the watchdog lifecycle (startup handshake, timer reaping, signal deferral, gates, dispatch) shows no important defects in these three files.
