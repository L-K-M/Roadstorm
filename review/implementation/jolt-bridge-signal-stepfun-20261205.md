Reviewer route: StepFun 5 via Pi (`stepfun/step-5`).

## Verdict

**The prior important child-process cleanup defect is resolved for the intended `timeout -> lockf -> Godot` chain. No blocking finding remains in this scoped recheck.**

### What is correct

- `run_validation.sh:43-47` identifies the active timeout process’s PGID and only uses negative-PID group signaling when that PGID equals `active_pid`. This avoids signaling the runner’s own process group.
- TERM is sent to the whole group first, followed by KILL after one second. Waiting for `active_pid` and clearing it at lines 51-52 precedes the EXIT-trap stage cleanup.
- `test_runner_interrupt.sh:12-18` now makes the fake engine ignore TERM and spawn a child that inherits that disposition. This meaningfully exercises KILL escalation.
- The test checks runner status, engine and child termination, absence of continuation/completion markers, and stage removal at lines 52-54.
- Current-test artifacts `jolt-interrupt.SDwlov` and `jolt-interrupt.beACv7` contain no `engine-finished` marker and have empty stage directories. The older `yGR1NM` artifact retains `engine-finished`, demonstrating that the strengthened test detects the previous leak behavior.

### Residual minor races

- `run_validation.sh:39` disables signal traps before the one-second grace period. A second TERM/INT during cleanup can terminate the runner before its wait and EXIT cleanup complete.
- `test_runner_interrupt.sh:53` uses immediate `kill -0` checks after the runner reaps only the timeout process. Killed descendants can briefly remain zombies, causing a flaky test failure despite no live engine. The failure-path raw-PID KILL at line 55 also has the usual tiny PID-reuse hazard.

These are hardening issues, not evidence that the reported orphan-engine defect remains.

I did not execute tests, Godot, network operations, or credential access, and I did not modify files.
