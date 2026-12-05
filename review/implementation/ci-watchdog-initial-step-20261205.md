# CI watchdog initial-step review

Reviewer: StepFun Step 5 via `pi-stepfun`, 2026-12-05. Initial proposal; its findings led to subsequent changes. The candidate was still evolving while this review ran. Base: `7a6f0d0`. Static inspection; no independent execution is implied.

Findings are in `work/agents/resume-watchdog-start-race/source/tools/ci/lib/common.sh`.

1. **High: startup failure cleanup is incomplete and can leave the target running or hang.**
   `_ci_start_watchdog` calls `ci_die` on state-file creation/initialization failure at lines 135-137. Both callers have already launched the target at lines 255-256 and 297-300, so the new `if ! _ci_start_watchdog` recovery never runs. The EXIT trap has no watchdog PID and does not terminate the target. A full/unwritable state directory can therefore leave an unsupervised command running, potentially holding an export lock indefinitely.
   The actual return-1 path is also unbounded: lines 258-259 and 302-303 wait forever after TERM if the target ignores it. Startup failure needs comprehensive target cleanup with bounded escalation, and state allocation should happen before launching the target or failures should return to the caller.

2. **Medium: the readiness handshake does not make startup signal-safe.**
   The watchdog PID is published only after the background fork at lines 181-182. A signal trap can run between those commands, causing `_ci_stop_watchdog` to see an empty PID at lines 209-212 and exit without killing or reaping the watchdog. Startup also leaves `_CI_WATCHDOG_BUSY=0`, so traps are not deferred.
   There is a similar child race at lines 161-162: if TERM arrives after `sleep ... &` but before `_cwt_sleep_pid=$!`, `_cwt_cleanup` sees no child PID and can orphan the sleep. The readiness marker only protects normal completion, not signal-driven cleanup. Defer traps during startup and protect both fork/PID-publication and spawn/PID-publication intervals.

3. **Medium: readiness timeout can orphan the watchdog’s sleep.**
   The sleep is launched at line 161, but readiness is published only at line 165. If the watchdog stalls before publishing, the parent failure branch sends KILL at line 189. KILL bypasses `_cwt_cleanup`, so the already-created sleep is neither terminated nor reaped. Use cooperative TERM/wait before escalation, or redesign the handshake so failure cannot kill a watchdog that already owns an untracked child.

4. **Medium security: the readiness sidecar is predictably named and unauthenticated.**
   Line 138 derives `.ready` from the private state pathname, line 165 opens it with ordinary redirection, and line 186 trusts only `-f`. With the `/tmp` fallback, another local user can observe state-file creation and race in a `.ready` symlink. The watchdog’s redirection can then truncate another file writable by this user; a regular fake marker can also falsely complete startup before trap installation. Use the mode-0600 state file for the handshake content, or securely create and authenticate a separate readiness object.

5. **Medium portability: `sleep 0.01` is not POSIX.**
   Line 197 relies on a fractional-second extension. POSIX specifies an integer operand. On a conforming implementation without that extension, every poll fails immediately, the loop exhausts 500 attempts, and otherwise valid watchdog startup fails. Use an integer sleep or another portable bounded-yield mechanism.

Static review only. No files were edited and no commands or tests were run, per instruction. Platform-specific trap and `sleep` behavior was not dynamically verified.
