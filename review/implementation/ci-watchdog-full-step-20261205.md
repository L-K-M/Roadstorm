# CI watchdog full-step review

Reviewer: StepFun Step 5 via `pi-stepfun`, 2026-12-05. Frozen earlier candidate; readiness cleanup and deferred status findings were addressed. Base: `7a6f0d0`. Static inspection; no independent execution is implied.

## Verdict: scoped pass with remaining defects

Reviewed the on-disk snapshot at `work/agents/resume-watchdog-integration/source/tools/ci/lib/common.sh`, its associated watchdog tests, trap call sites, and available evidence. No commands or tests were run.

The readiness handshake, deferred signal exit, interrupted-`wait` retry, and direct-timer signal handling substantially address the earlier startup and reentrancy findings. I found no new lock-ownership or export-sidecar validation defect in the reviewed paths. I would not give an unconditional final approval because startup-failure cleanup and test evidence remain incomplete.

## Findings

### 1. Startup failure can orphan the watchdog’s timer
**Severity: medium**

`tools/ci/lib/common.sh:249-257`

If readiness fails or times out, the parent sends `SIGKILL` directly to the watchdog and waits only for that watchdog. By this point the watchdog may already have forked its timeout child at `common.sh:212-220`. Killing the supervisor with `SIGKILL` prevents its cleanup trap from terminating and reaping that timer.

Consequences:

- The timer can survive for the full configured timeout, including the default 300 seconds.
- This contradicts the lifecycle comment at `common.sh:91-93` promising to stop the watchdog “including its current sleep.”
- The orphan cannot signal the writer because only the watchdog performs target signals, and it closes inherited lock descriptors. Thus this is a bounded process-cleanup defect, not an observed wrong-target kill or lock-retention defect.

The readiness deadline bounds startup failure, but it does not bound or clean up the already-forked timer.

### 2. Startup failure discards a deferred signal exit
**Severity: low**

`tools/ci/lib/common.sh:249-257`, `common.sh:259-263`

A signal received during readiness sets `_CI_WATCHDOG_DEFERRED_EXIT`. If readiness subsequently fails, the failure branch clears the watchdog state and returns 1 without honoring that deferred status. The caller then kills the writer and invokes `ci_die`, producing exit 2 rather than the conventional 129/130/143.

The normal successful-readiness path does honor the deferred exit. Only the startup-failure combination loses it.

### 3. Startup-failure and timeout behavior lack regression coverage
**Severity: evidence gap**

`tools/ci/tests/watchdog_safe_test.sh`

The tests cover delayed successful startup and interruption during startup, but not:

- Readiness timeout or child initialization failure.
- Whether a timer forked before readiness failure is terminated.
- Preservation of a deferred signal status when startup fails.
- The actual timeout sequence of target TERM, grace timer, state recheck, and target KILL.
- Direct signals to the timer child around fork/PID assignment.

Additionally, the `start-interrupted` assertion at approximately `watchdog_safe_test.sh:326-335` checks initialization and state-file cleanup, but not the worker’s expected exit status 143. It would therefore not detect finding 2.

The existing `wait-interrupted` case is a useful focused control for the parent’s retry loop. It does not validate the production watchdog’s startup-failure or timeout paths.

### 4. Supplied strict-build evidence is incomplete
**Severity: evidence gap**

`work/agents/resume-watchdog-integration/strict-build.log:636-649`

The log reaches:

```text
==> validate: tooling self-test
```

and ends there. It contains no self-test result, watchdog regression result, final strict-build status, or exit code. It therefore does not establish that the associated tests passed on this candidate. Earlier engine import/validation successes in the log do not substitute for the missing watchdog and self-test results.

## Assessment of the earlier concerns

- **Early startup races:** The busy flag is set before production writer creation, and the parent now waits for a readiness marker published after trap installation and timer-PID assignment. This closes the previously identified immediate-stop race for normal startup.
- **Signal deferral:** Nested traps now record an exit instead of abandoning `_ci_stop_watchdog`. The signal-sequence retry correctly distinguishes an interrupted `wait` from a genuine child status without looping on ordinary nonzero exits.
- **Direct timer signal disposition:** Timer subshells reset inherited traps and check the watchdog’s interruption flag. The parent’s deferred trap plus recorded timer PID addresses the fork-to-assignment window during normal operation. Startup-failure `SIGKILL` remains the exception described above.
- **Readiness state:** The private `mktemp` file, separate `run`/`ready` lines, fail-closed state reads, and bounded polling are reasonable. I found no new sidecar-confusion issue.
- **PID reuse:** The check-to-kill race remains, but it is explicitly documented. The direct-child ownership model makes watchdog-PID reuse unlikely while the parent retains the child; target-PID reuse after writer reaping is still not mathematically prevented. I would treat this as a disclosed limitation, not a newly introduced blocker.
- **Lock ownership:** The engine writer intentionally inherits export locks, the watchdog closes them, and the parent retains them until export cleanup. The reviewed code and lock-status test agree with the corrected earlier interpretation.
- **Portability:** The reviewed lifecycle uses POSIX shell constructs. Fractional startup sleep has a one-second fallback. Actual Bash 3.2, Dash, ash, and Git Bash behavior was not independently verified here.

## Limitations

I did not execute tests, send signals, inspect processes, or verify the supplied candidate SHA or its exact diff from base `7a6f0d0`. Conclusions apply to the on-disk snapshot identified in the request. The available strict-build log is incomplete and is not candidate-bound proof of a passing suite.
