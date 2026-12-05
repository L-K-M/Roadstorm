Reviewer route: StepFun 5 via Pi (`stepfun/step-5`).

> Coordinator follow-up: the final combined runner subsequently passed. The reviewed test does request `expert` and compares the unchanged options; the post-decision and detach-transition cases remain untested.

## Verdict: **Pass for the reset guard; final runner evidence incomplete**

Reviewed current `main` at `e0cc484c514b8bb39a2bb9a0b2f1305376ddb9bc` against candidate snapshot `work/agents/resume-jolt-reset-guard-combined/source`. The production change is correct and narrowly scoped. I found no code defect requiring changes, but the supplied evidence does not demonstrate a complete passing run of the final integrated runner.

### Findings

1. **Major, evidence gap: no complete final `run_validation.sh` pass**
   - Candidate `tools/jolt_bridge_probe/run_validation.sh:95-102,103-125` correctly invokes the attached-reset check and both negative controls.
   - However, `evidence/run.log` contains only the engine version and the positive `JOLT_BRIDGE_SUMMARY`. It contains no `ATTACHED_RESET_SUMMARY`, no negative-control summaries, and no final `[jolt-bridge-probe] PASS`.
   - The separate coordinator `after-final.log:3` proves the real-Jolt attached-reset script passed, but does not prove the final runner executes all stages successfully.
   - Required before claiming end-to-end runner validation: one log from the final candidate showing the positive validator, attached-reset pass, both expected negative-control failures, and final PASS.

2. **Minor, coverage gap: only initial-state refusal is exercised**
   - `reset_attached_check.gd:16-25` checks refusal immediately after setup, at the initial state.
   - Atomicity is structurally strong because `race_training_bridge.gd:150-151` returns before difficulty mutation, simulation replacement, counter changes, history clearing, or observation generation. Nevertheless, no test refuses reset after a decision, with queued telemetry/history, or with a changed difficulty request.
   - Recommended additional cases: post-decision refusal with the same preservation assertions, and refusal with an invalid difficulty to document error precedence.

3. **Minor, missing edge: reset after detach is not tested**
   - The guard permits reset once `simulation.jolt_backend == null`, but the attached-reset test only proves refusal and shutdown.
   - Existing null-backend reset compatibility is supported by the v1/v2 lab logs. The detach-then-reset transition itself remains unverified.
   - Add a check that calls the established host teardown sequence, then performs a normal reset successfully.

### What is correct

- **Atomicity:** `src/learning/race_training_bridge.gd:148-151` refuses before any mutation. The test compares simulation identity, backend identity, logical state digest, body transforms, and `base_options` (`reset_attached_check.gd:17-25`).
- **Explicit refusal code:** returns `ok:false`, `error:"jolt_backend_attached"`, and an actionable detail string.
- **Existing reset compatibility:** the guard is inactive for the normal null-backend path. The v1 lab reports 684 passing checks, including reset restoration/determinism; the v2 lab reports 152 passing checks, including reset and replay behavior.
- **Before/after evidence:** `before-final.log:3` shows the old behavior replaced the simulation and returned success; `after-final.log:3` shows `jolt_backend_attached`, preserved state, and unchanged state.
- **Actual real Jolt:** the test uses the production `RaceTrainingBridge`, production `RaceJoltBackend`, private live `World3D`, baked Riviera collision, and eight production hulls. Backend setup itself refuses non-Jolt physics.
- **Cleanup:** `reset_attached_check.gd:28-31` handles the regression path where reset replaced the simulation, then delegates normal backend/host teardown to `Probe.shutdown()`. The runner also has staged-directory and signal cleanup.
- **Runner integration:** the final candidate runner includes exit-status checks, runtime-error gates, attached-reset summary validation, negative controls, diagnostics, and log aggregation. It is documented as opt-in, not wired into canonical CI; that matches the README rather than constituting an undisclosed CI claim.
- **Documentation:** candidate `README.md:18-24` accurately describes the added runner stage and its limits.

### Not run

Per instruction, I ran **no tests, Godot, scripts, network operations, or credential checks**, and made **no edits**. Verification was limited to source inspection, diffs, hashes, and supplied logs. The complete final runner, detach-then-reset path, and post-decision refusal cases remain unrun.
