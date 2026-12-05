Reviewer route: StepFun 5 via Pi (`stepfun/step-5`).

## Important defect

- **Signal cleanup can orphan the active engine process.**
  `work/agents/resume-jolt-bridge-final/source/tools/jolt_bridge_probe/run_validation.sh:37-40` exits the shell on `HUP`/`INT`/`TERM`, but does not terminate or signal the foreground `timeout`/`lockf`/Godot child started at lines 47-52. A PID-only `TERM` can therefore remove the stage through the `EXIT` trap while Godot continues running, potentially holding the lock and using deleted scratch paths until its own timeout.

  `test_runner_interrupt.sh:39-45` does not detect this. It waits only for the runner, checks for no subsequent runner invocation, and checks stage removal. The fake engine sleeps for two seconds, but the test never verifies that the fake engine itself terminated. The retained after-artifact `evidence/interrupt-tests/jolt-interrupt.NjIq4D` is consistent with the runner fix, but does not prove child-process cleanup.

## Scoped checks that look correct

- **Version pin:** `run_validation.sh:46,57` requires the exact `4.7.2.stable.official.ed1daf0bf` string. `test_pin_gate.sh` covers altered punctuation, an extra suffix, and exact acceptance. Retained logs show the expected rejection/acceptance behavior.
- **Defaults after `--project`:** defaults are resolved after argument parsing at `run_validation.sh:27-29`, so scratch and lock follow the selected project’s `work/jolt_bridge_probe/`. Retained `override-project` contains that tree; `override-old` does not.
- **Retained real run:** `evidence/final-run.log` reports the pinned engine, passing positive validator, both intended failing controls, and final `PASS`. `final-validation.log` contains no matched engine/script error lines.
- The two GDScript files are byte-identical between the pin and final snapshots.

## Verdict

**Request changes.** The version-pin and project-default fixes are sound, and the runner no longer continues after signal cleanup, but the important child-process cleanup defect remains and the interrupt regression test does not cover it.

## Not run

I did not execute `test_pin_gate.sh`, `test_runner_interrupt.sh`, `run_validation.sh`, Godot, CI, or any other test. I used no network or credentials and modified no files or state.
