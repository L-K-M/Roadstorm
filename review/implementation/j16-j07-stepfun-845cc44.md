# Independent J16/J07 checkpoint review

Reviewer: StepFun 5 Preview (`step-5-preview`), OpenCode route `stepfun-ai-step-plan/step-5-preview`
Date: 2026-12-03 UTC
Candidate: `845cc440b66fded6b469d20a446bd8b2e936321b` (`Profile Riviera for the race backend decision`)
Review type: independent, review only

## Verdict

**PASS to begin J27/J24 implementation.** The proposed Jolt query route is technically justified as the next implementation step. The old throughput failure has a concrete, reproduced laboratory cause: repeated deep copies of the route frame table. Cached real-course Jolt adapter measurements have ample median headroom, and J16 correctly leaves integrated performance, replay/parity, and frame pacing open rather than presenting isolated timings as production acceptance.

**Changes required in the evidence record:** reconcile the candidate's `run_profile.gd` and `run_profile.sh` hashes with the hashes J06 says the canonical run executed. Two timed-runner files differ from the recorded execution set. This is a provenance defect, not proof that the Jolt route is wrong, but it must be resolved before these measurements support J24 performance sign-off.

**No blocking J07 decision or J15 motor implementation defect found.** Provisional values and later J25/J26/J39 deliverables were not treated as missing acceptance evidence.

## Scope and method

I reviewed only a private plain-source archive of the exact candidate at `work/agents/continuation-20261203/backend-review-stepfun/src`. I did not use live edited files, read another candidate review, spawn agents, edit/stage/commit/push repository code, create clones/worktrees, train, or access credentials. No desktop operation was performed.

Primary files reviewed:

- `docs/evidence/race-physics-backend-decision-20261203.md`
- `docs/evidence/jolt-riviera-profile-20261203.md`
- `docs/evidence/m1-handling-model-decision-20261203.md`
- `docs/evidence/wave1-j07-j15-20261203.md`
- `docs/TECHNICAL_DESIGN.md`
- `docs/BENCHMARKS.md`
- `docs/OPPONENT_AI.md`
- `PLAN.md`
- `src/simulation/arcade_motor.gd`
- `src/simulation/motor_body_adapter.gd`
- `src/simulation/ground_support_probe.gd`
- `src/race/race_simulation.gd`
- `src/learning/race_training_bridge.gd`
- `tools/jolt_profile_lab/recipe.json`
- `tools/jolt_profile_lab/run_profile.sh`
- `tools/jolt_profile_lab/run_profile.gd`
- `tools/jolt_profile_lab/jolt_profile_lab.gd`
- `tools/jolt_profile_lab/profiled_adapter.gd`
- `tools/jolt_profile_lab/kinematic_profile.gd`
- `tools/jolt_profile_lab/summarize_profile.py`
- `tools/motor_test_support/run_pure_motor_entry.sh`

## Ranked findings

### 1. Medium, change required: canonical J06 execution hashes do not match the candidate

J06 says “The canonical run executed these files” (`docs/evidence/jolt-riviera-profile-20261203.md:289`), but SHA-256 checks of the exact candidate archive give:

| File | Recorded in J06 | Actual at candidate |
| --- | --- | --- |
| `tools/jolt_profile_lab/run_profile.gd` | `74712f0eda36ee50ccd02c1fc4697c4c6b214326f855363878f56a26f0179e7c` | `efbe0f108f324511567709deeab18ca9c543f3aa76843320fdc8397ad3ad5772` |
| `tools/jolt_profile_lab/run_profile.sh` | `a13ccaa5447f2f68aeb85d448281899ede0efe1c30e665374354d5ad03770b23` | `79b39c2fc8aa44d4fb78f5055a0c69884fb1dd59424b00db24bd4f88955f9a67` |

The recorded locations are `docs/evidence/jolt-riviera-profile-20261203.md:285-286`. The README mismatch is explicitly explained as a later documentation edit (`:289-290`), and its actual candidate hash is `e2814d81...`, but no equivalent explanation exists for the two runner files. The other six listed lab hashes match.

This matters because `run_profile.gd` constructs the matrix, performs digest checks, and captures timing rows (`tools/jolt_profile_lab/run_profile.gd:132-265`); `run_profile.sh` controls frozen staging, overlay, engine invocation, locking, and capture generation (`tools/jolt_profile_lab/run_profile.sh:120-162`). Without the prior versions or their captures, I cannot determine whether the differences affect measurement semantics or only reporting/tooling. The timed GDScript core and mirror hashes do match, so this does not erase the evidence for adapter feasibility.

Required disposition: identify the exact executed hashes for every pass, explain the runner differences, and either demonstrate they are measurement-neutral or rerun/revalidate against the candidate runner. Preserve the final loaded repeat in that record.

### 2. Medium, correctly disclosed open gate: integrated eight-car performance is not measured

The retained numbers support feasibility, not the complete race-tick budget:

- Cached committed-adapter eight-car runs were 0.87–1.03 ms p50 and 1.11–2.20 ms p99 across the first/canonical passes (`docs/evidence/jolt-riviera-profile-20261203.md:52-55,123-140`).
- The final repeat reached **24.59 ms p99** across the six eight-car Riviera cases; both chunk-32 cases exceeded 4 ms at host load 27.82 initially (`:115-122`). The candidate retains this adverse result rather than replacing it with the earlier best passes.
- The kinematic full-race comparison was 2.32–2.38 ms p99 unloaded, but 7.092 ms p99 at host load 25 (`:198-210`).
- The Jolt matrix excludes planner, rules, race state, input, rendering, audio, and scenery triggers; the kinematic comparison excludes collision (`:258-268`). The matrix also holds hulls 0.90 m above the road and measures only three rear-end contact car-ticks per eight-car start run, not pack-wide or wall-scraping load (`:170-173,263-268`).

J16 accurately says these exercise different parts of a tick and explicitly requires J24 to measure support, Classic planning, pair contacts, and post-commit progress together against 4 ms p99 (`docs/evidence/race-physics-backend-decision-20261203.md:20-27,54-56`). The proposed staggering is only an estimate and is correctly conditioned on replay/fairness checks (`:31-33`). Do not add the two p99 values or treat the estimated 3.3 ms replan cost as a measurement.

This is not a reason to reject the route. It is a reason not to claim production performance acceptance yet.

### 3. Medium, correctly disclosed open gate: Jolt scheduling stall remains unclassified

The canonical pass recorded one Jolt job-system exhaustion warning with engine-step stalls of 123.7, 75.2, and 13.8 ms while lab work stayed at or below 0.33 ms (`docs/evidence/jolt-riviera-profile-20261203.md:222-232`). Cause and frequency are unknown. J16 requires reproduction and classification before frame-pacing sign-off (`docs/evidence/race-physics-backend-decision-20261203.md:56-57`). That gating is appropriate. Beginning implementation is reasonable; calling interactive pacing safe is not.

## J16 route and sequencing assessment

The route is justified for implementation because:

1. The root-cause evidence is specific and internally consistent with the code: the frame getter deep-copies 1,802 dictionaries, and the old lab performs five reads per car per tick (`docs/evidence/jolt-riviera-profile-20261203.md:19-31`). This is a route-access problem, not evidence that Jolt queries are inherently too expensive.
2. The cached path uses the real committed `MotorBodyAdapter.step()`, with fresh-world mirror/committed/per-query digest equality reported (`:52-55,214-220`). Per-query timings remain decisively over budget, so the cache requirement is evidence-based rather than optional.
3. Chunk-size changes did not materially alter query cost or trajectories in this matrix (`:40-50`). Choosing authored chunks for geometry/visibility is therefore supported.
4. J16 assigns the difficult ownership boundaries instead of assuming they already exist: J27 support/surfaces, J23 coordinated pair solving, J24 one snapshot/tick and accepted-segment progress, J18/J24 replay and performance, and J38 production training-tick parity (`docs/evidence/race-physics-backend-decision-20261203.md:39-44`).

The proposed ordering is sound: implement and validate ground/support behavior in J27, retain the monolithic adapter as a lab compatibility seam where needed, then let J24 own shared planning, world-constrained proposals, pair resolution, final commits, and progress. J23 must supply the pure coordinated pair contract before J24 integrates it.

### Contract coverage checked

- **Phase order:** J16 requires support/surfaces/drafting, world sweeps, custom pair response, wall impact, and committed progress in order (`docs/evidence/race-physics-backend-decision-20261203.md:42`). This matches the snapshot-first, contacts-before-progress contract in `docs/TECHNICAL_DESIGN.md:65-69`.
- **Ownership:** one coordinator owns velocity/transform writes and one shared snapshot feeds pair resolution (`docs/TECHNICAL_DESIGN.md:49,67-69,89`; J16 `:42,46-50`). The decision explicitly excludes engine racer-to-racer response and requires the same motor/recovery policy for human and AI drivers.
- **Ground/surfaces:** J27 owns five-point probing, support plane, surface state, slopes, banking, crests, air, and landing (`J16:40`). The existing probe is sensing only, not adhesion or recovery (`src/simulation/ground_support_probe.gd:1-8,98-112`), and the existing adapter is explicitly flat-support-only (`src/simulation/motor_body_adapter.gd:98-99,107-108`). Those limitations are compatible with the proposed sequencing, not hidden integration claims.
- **Progress:** world movement must commit before progress consumes accepted segments; corrections/resets earn no gate or lap (`J16:46-50`). This preserves the accepted-sweep versus projection distinction required by `docs/TECHNICAL_DESIGN.md:67,123` and `docs/BENCHMARKS.md:48`.
- **Contacts:** pair response remains custom, mass-weighted, bounded, stable-order, and world-rechecked (`J16:41-42,46-48`; `docs/TECHNICAL_DESIGN.md:89-91`). The profile's three bump contacts do not validate this future resolver, and J16 does not claim they do.

### Real shared learning tick and freeze gating

The current bridge does **not** yet provide the required production physics tick. It advances twelve iterations of the scene-free `RaceSimulation._step_tick()` (`src/learning/race_training_bridge.gd:273-285`), whose implementation advances route station/lateral from pure motor displacement and reports no collision impulses (`src/race/race_simulation.gd:5-10,275-283`). This is exactly why J16 assigns production binding and twelve-tick clock/RNG/support/contact/progress parity to J38 (`docs/evidence/race-physics-backend-decision-20261203.md:44`). It would be incorrect to start accepted training against the current bridge and call it production parity.

The freeze requirements are retained: J16 gates the final M4B pilot on the production backend, frozen starter handling, a real no-optimization dry run, and independent reviews (`:57-59`). This is consistent with `docs/OPPONENT_AI.md:76,94,102` and `PLAN.md:126`. Separate validation and holdout are explicitly assigned to J38. No future J38 deliverable was required to pass this implementation checkpoint.

## J07/J15 assessment

No blocking contract issue was found in the reviewed decisions or motor implementation.

Verified correspondence:

- **Grip/understeer/scrub:** J07 defines the speed-dependent cap, blended cap, and scrub (`docs/evidence/m1-handling-model-decision-20261203.md:139-168`). The motor computes excess from demand versus `A_grip / speed`, blends the cap by drift influence, then adds scrub after grip rebuild (`src/simulation/arcade_motor.gd:677-689,763-779`).
- **Drift modulation and limit:** J07's steer-into-turn, throttle, minimum modulation, blended lateral limit, and `min(Gamma*dt, A/v*dt, |slip|)` correction (`m1-handling-model-decision-20261203.md:170-208`) match `src/simulation/arcade_motor.gd:648-657,710-748,827-835`.
- **Stability:** forward-hemisphere and slip-growing guards, S1 scaling, and S2 nose-only ceiling correction (`m1-handling-model-decision-20261203.md:210-233`) match `src/simulation/arcade_motor.gd:691-704,750-761`.
- **Surge cap:** cap after ordinary forces and before yaw/grip/drag, without reducing already-faster motion (`m1-handling-model-decision-20261203.md:253-268`), matches `src/simulation/arcade_motor.gd:631-646`. Qualification is explicitly deferred to J26, as its provisional status allows.
- **Surfaces:** the pure transform scales both lateral limits and adds rolling drag while preserving other fields (`m1-handling-model-decision-20261203.md:295-328`); `for_surface()` implements this and refuses invalid values (`src/simulation/arcade_motor.gd:380-395`).
- **Inert defaults and zero-steer compatibility:** J07 requires both limits to be infinite or finite and requires bit-identical zero-steer behavior (`m1-handling-model-decision-20261203.md:125-128,330-347`). Validation and guarded arithmetic preserve that design (`src/simulation/arcade_motor.gd:289-321,774-776`), and the candidate's regression suite passes.

Final starter numbers, mapper/schema changes, SurgePolicy, DriveLab wiring, comparison reruns, and human feel remain explicitly provisional/open (`m1-handling-model-decision-20261203.md:367-378`). Their absence is not a blocker for J27/J24 implementation.

## Actual checks performed

1. Confirmed repository HEAD and candidate identity: `845cc440b66fded6b469d20a446bd8b2e936321b`.
2. Created a private `git archive` of exactly that SHA under the assigned review directory and reviewed only that source.
3. Inspected the six required evidence/design documents plus the J15 evidence, plan, production simulation/bridge, motor, adapter, support probe, and profile runner/tooling.
4. Computed SHA-256 for all nine files listed in J06's file table. Six match, README differs with an explicit documentation-only explanation, and the two runner hashes differ without explanation.
5. Ran the exact candidate's pure-motor suite on pinned Godot `4.7.2.stable.official.ed1daf0bf`:

   ```sh
   sh tools/motor_test_support/run_pure_motor_entry.sh \
     --godot /opt/homebrew/bin/godot --project "$PWD" --timeout 300
   ```

   Result: exit 0, `SLICE_SUMMARY {"cases":37,"checks":6047,"failed_cases":0,"pass":true}`.

   An initial attempt with a private HOME stopped during import with `Could not create ObjectDB Snapshots directory`; after a successful direct import, the same suite completed successfully. This was an environment/setup failure, not a test pass or motor failure.
6. Checked that no Godot process associated with this review remained running.

## Limitations and not verified

- I did not rerun the Jolt profile matrix. Host contention is central to its tail results, and the task required bounded review rather than another timing campaign.
- I did not read the ignored raw J06 captures outside the exact source archive. The hash discrepancy therefore cannot be resolved from this review alone.
- I did not rerun DriveLab, handling comparison, body/contact labs, support-lab mutants, CI, export, four-view performance, alternate rendered frame rates, or full-race Jolt replay.
- No integrated eight-car Jolt race tick, custom pair-contact load, support/adhesion/landing behavior, accepted-segment gate handling, fresh-world production replay, interactive/headless parity, or Jolt stall reproduction was verified.
- No training, starter freeze completion, no-optimization dry run, validation/holdout separation result, human handling feel, or M4B final-pilot readiness was verified.
- Cross-platform behavior is not established by this review or by J06's same-host measurements.

## Final disposition

- **J16 route:** pass for beginning J27/J24 implementation.
- **J07/J15:** pass, with no blocking contract or motor defect found.
- **Changes required:** correct/reconcile J06 execution provenance for `run_profile.gd` and `run_profile.sh`, retaining the loaded final repeat.
- **Performance/release claims:** not verified. J24/J18 must close the integrated 4 ms p99, replay/parity, and Jolt-stall gates; J38 must close production training-tick parity and frozen-candidate gates before accepted training.
