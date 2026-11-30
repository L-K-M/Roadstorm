# Independent checkpoint review: candidate `6acbec5`

- Reviewer model/provider: StepFun 5 Preview (`step-5-preview`) through the Pi
  `stepfun` provider, reasoning level medium, session
  `01a228e5-5ae3-75bb-85dc-37fd55b9e140`.
- Date: 2026-11-29.
- Candidate: `6acbec5d0d8a77773863c39da093e269421cefaa` (main head).
- Base: `3aa24da` (previous dual-checkpoint candidate).
- Scope reviewed: the 25 commits / 47 files since the base, focused on the four
  nominated areas (drift, closed loop, surge, drafting) plus the wall-contact
  slide policy and the drag reconciliation they build on.
- Verdict: **pass**. Seven findings, all documentation/disclosure or
  design-boundary nits; no implementation defect that changes behavior or
  invalidates a check was found, and every recorded number reproduced exactly.

## Capability limits of this review

Text-only reviewer. Audio, visual and hardware claims are **not verified**; the
laboratories' HUD and audio wiring is structural and numeric only, and nothing
here verifies audible quality, on-screen readability, controller feel, or any
target-platform launch. No gameplay, perceptual or acceptance claim was tested.
All runs are single-host (this Mac, pinned `4.7.2.stable.official.ed1daf0bf`,
Jolt); cross-host and cross-version determinism was not exercised. The full
`tools/ci/ci.sh` chain and the export smoke packages were not run. The handling
comparison was run with `--runs=3` instead of the recorded ten; because the
simulation is deterministic the medians reproduced the recorded ten-run values
exactly (see below), but the ten-run repeat statistics themselves were not
re-measured. I worked from the immutable archive at
`work/agents/ckpt-6acbec5-stepfun-20261129/source` (verified byte-identical to
the `6acbec5` tree by blob hash) and did not mutate Git.

## Files inspected

Source:

- `src/simulation/arcade_motor.gd` (drift blend, surge kernel and helper)
- `src/simulation/motor_body_adapter.gd` (forwarded drift/surge inputs)
- `src/simulation/drafting_model.gd` (full file)
- `src/simulation/drift_phase_model.gd` (pre-existing; consumer contract)
- `src/laboratory/drive_lab.gd` (drift ownership, surge episode, telemetry)
- `src/course/road_transport_frame.gd` (closed frame table, residual-roll
  closure, tolerances)
- `src/course/road_strip_baker.gd` (`bake_closed_strip`, cyclic layout, seam
  slivers)
- `src/simulation/wall_contact_policy.gd` (sustained slide heartbeat)
- `src/data/handling_definition.gd`, `src/data/handling_recipe_mapper.gd`
- `content/cars/starter/{comet,sparrow,slidewinder}.json`
- `schemas/handling_config.schema.json` (pre-existing drift/drafting blocks)

Tools and evidence:

- `tools/handling_comparison/{handling_comparison_lab.gd,drift_schedule.gd,failure_probe.gd,run_validation.sh,README.md}`
- `tools/drive_lab/{drive_lab_driver.gd,drive_lab_checks.gd,README.md}`
- `tools/drafting_lab/{drafting_lab_driver.gd,drafting_measurement.gd,validate_drafting_lab.gd,README.md}`
- `tools/road_frame_lab/{road_frame_checks.gd,README.md,fixtures/road_frame_closed_loop_rounded.json}`
- `tools/road_strip_lab/validate_road_strip_lab.gd`, `tools/road_strip_seam_lab/validate_road_strip_seam_lab.gd` and READMEs
- `tools/wall_contact_policy_lab/*`, `tools/data_lab/*`, `tools/car_draft_lab/*`
- `tests/handling/pure_motor_entry.gd`, `tools/motor_test_support/pure_motor_driver.gd`
- `docs/{STATUS.md,IMPLEMENTATION_LOG.md,GAME_DESIGN.md,BENCHMARKS.md}`,
  `docs/evidence/m17-drag-reconciliation-20261128.md`, `provenance/OPEN_ITEMS.md`

## Commands run and outcomes

All engine calls used the pinned editor `/opt/homebrew/bin/godot`
(`4.7.2.stable.official.ed1daf0bf`), a private plain `git archive 6acbec5` stage
under the ignored `work/agents/ckpt-6acbec5-review-20261129/` tree with private
`HOME`/`TMPDIR`/XDG, `/usr/bin/lockf -k` on
`work/agents/coordinator/godot-test.lock`, and `timeout -k 5`. Logs:
`work/agents/ckpt-6acbec5-review-20261129/logs/`.

1. `sh tools/road_frame_lab/run_validation.sh --godot /opt/homebrew/bin/godot --source-sha 6acbec5 --outer-timeout 360 --log .../frame.log --summary-out .../frame.json`
   -> rc 0. **8 cases / 2191 checks / 0 failed**, deliberate probe rc 3.
   `closed_loop_residual_roll_closure` (418 checks) measured residual roll
   1.19299501847289 deg, seam position error 0.0 m, seam tangent error 0.0 rad.
2. `godot --headless --fixed-fps 60 --path <stage> --script res://tools/road_strip_lab/validate_road_strip_lab.gd`
   -> rc 0. **9 cases / 761 checks / 0 failed**; `failure_probe.gd` rc 3.
3. `... --script res://tools/road_strip_seam_lab/validate_road_strip_seam_lab.gd`
   -> rc 0. **42 cases / 130 checks / 0 failed over 4,318 poses and 21,590
   rays**; `failure_probe.gd` rc 3 (12 checks, 2 deliberate failures).
   `closed_chunk_closure` reported 0 centre misses and 0 ungrounded poses at
   the shared closure row and interior rows at k=1 and k=1024, closure position
   delta 0.0 m, forward dot 1.0; the no-collision control missed all 5
   closure-row poses per k. The rapid-grade world-upright scenario's 15 centre
   misses are expected (near-vertical normal outside the probe's legal envelope)
   and are not gated, as documented.
4. `sh tools/drive_lab/run_validation.sh --project <stage> --godot ... --timeout 600 --log .../drive.log`
   -> rc 0. **19 cases / 10948 checks / 0 failed**, bad-config 99/99, deliberate
   probe rc 3.
5. `sh tools/drafting_lab/run_validation.sh --godot ... --case=all --timeout 600 --private-dir .../draft-stage --log .../draft.log`
   -> rc 0. **10 cases / 299 checks / 0 failed**; the intentional-failure proof
   exited nonzero with `"pass":false`.
6. `sh tools/handling_comparison/run_validation.sh --godot ... --runs=3 --timeout 600 --outer-timeout 900 --log .../cmp.log --summary-out .../cmp.json`
   -> rc 0 in 83 s. **10 cases / 457 checks / 0 failed** (per-case counts
   68/33/20/20/63/63/89/89/9/3, identical to the recorded ten-run evidence),
   deliberate probe rc 3.
7. `godot --headless --path <stage> --script res://tests/handling/pure_motor_entry.gd`
   -> rc 0. **27 cases / 5508 checks / 0 failed**.
8. `tools/wall_contact_policy_lab/validate_wall_contact_policy_lab.gd` -> rc 0.
   **8 cases / 2587 checks / 0 failed**; `failure_probe.gd` rc 3.
9. `sh tools/data_lab/run_validation.sh` -> rc 0, **805 / 0**;
   `sh tools/car_draft_lab/run_validation.sh` -> rc 0, **571 / 0**.
10. Independent settle probe (my own throwaway script in the ignored stage, not
    part of the repository): real `ArcadeMotor.propose` full throttle, grounded,
    18,000 ticks per car through the committed `HandlingRecipeMapper` tuning.
    Settled speeds **61.631481 / 58.864700 / 63.846210 m/s** (221.8733 /
    211.9129 / 229.8464 km/h) for Comet/Sparrow/Slidewinder, identical at
    18,000 / 30,000 / 60,000 ticks (true fixed points). This reproduces the
    drag-reconciliation evidence to every printed digit.

No `SCRIPT ERROR` appeared in any log.

## Verified claims

Drift. `MotorTuning` gains `yaw_gain_drift`/`lateral_damping_drift_per_s` with
`make()` copying grip when omitted; `_blend_coefficient` returns exact endpoints
so blend 0 is the legacy result; `propose` refuses nonfinite or out-of-range
blend/stability. `DriveLab` owns one `DriftPhaseModel.State`, proposes once per
`step_once` before the adapter, forwards blend/stability, commits telemetry
only on a committed tick, and leaves prior state on refusal (the deliberate
local/member naming avoids the shadowing defect the log records). The mapper
carries the authored drift coefficients (`MOTOR_INPUT_PATHS` now requires
`handling.yaw_gain.drift` and `handling.lateral_damping.drift_per_s`, matching
the pre-existing schema and recipes). The scripted drift leg reaches
`DRIFT_ENTRY_HANDBRAKE`, `DRIFT_SUSTAINED`, `STEERING_UNWIND_RECOVERY` and
`GRIP` with zero refusals; the pure-motor probe reproduced the recorded
drift/grip yaw time ratios exactly (Comet 1.7142857, Sparrow 2.1538462,
Slidewinder 1.1176471; recorded 1.71/2.15/1.12) and the yaw-delta ratio matches
the authored gain ratio to 1e-9. The controller-limited caveat is disclosed:
recorded absolute slip stayed below 0.00002 deg because the bang-bang law keeps
the nose on the travel direction, and the follower holds a constant target
speed.

Closed loop. `build_closed_frame_table()` measures and distributes the residual
roll about the seam tangent, linearly by arc length, as a pure roll applied
before authored bank; tolerances are position 0.001 m, tangent 0.001 rad,
post-correction residual roll 0.002 rad, width 0.0001 m, bank 0.0001 deg. The
old sharp-cornered fixture is refused with `closed_tangent_mismatch`, and the
lab independently recomputes the seam tangent error to confirm the refusal.
`bake_closed_strip()` drops the duplicate seam-end row, lays the unique rows out
cyclically with the closure row shared, and applies the collision-sliver policy
at every chunk boundary including the closure; a single-chunk bake gets none.
The seam lab's `closed_chunk_closure` scenario is a true closed-chunk
measurement through the real pipeline with a working no-collision control. The
closure-row support claim holds as recorded.

Surge. The kernel helper is a pure C1 smoothstep grant that returns zero inside
its cooldown gate; `propose` takes a per-tick increment that defaults to a
literal no-op. DriveLab owns one episode, triggers on a clean steering-unwind or
low-speed exit when the retrigger lockout has elapsed, samples the pure curve
with a zero start gate, differences it into per-tick grants, and counts the
cooldown down as a post-trigger lockout. The cooldown interpretation is a
defensible reading of "a 2-second cooldown and no stacking"
(docs/GAME_DESIGN.md:31) and is documented in the motor header, the DriveLab
header, the implementation log and both READMEs. The comparison measured off /
0.5 / 1.0 / 1.5 m/s legs: my `--runs=3` run reproduced every recorded number
exactly, including the sweeper gains 0.014500 / 0.015552 / 0.015137 s, the
hairpin gains 0.047577 / 0.053614 / 0.042236 s, the candidate gains, the
surge-on stock spreads (0.1856% sweeper, 0.2082% hairpin) and the exit speeds at
0.5/1/2 s. Every on/off pair is faster with the surge on and candidate gains
rise monotonically with diminishing returns. The runoff scaffolding, the
re-based straight axis and the follower's brake-above-target suppression are
all disclosed in the README Limits.

Drafting. The pure model matches docs/GAME_DESIGN.md:65-69 and the recipe block:
rear-axis cone, 5-20 m gap, +/-10 deg, 1.5 m lateral, 0.7 s qualification,
0.5 s fade with resume, 2% cap enforced as a refusal rather than a clamp, and
one leader per call with `stackable = true` refused. The two-car measurement
drives two real DriveLab cars and applies the reduction through a reduced-drag
tuning copy so the real motor computes it. My run reproduced the recorded
behavior: gap 10 m on closes 0.52191162109375 m versus off -0.00006103515625 m
(float32 residual about 0.06 mm), gap 20 m on 0.501007080078125 m, gap 5 m on
0.001434326171875 m, and the ineligible controls (4 m, 21 m, outside cone,
outside lateral) show zero active ticks and on/off agreement within 1e-6. No
overtake occurred within the 500 m straight, and the projected catch point is
disclosed as a linear extrapolation.

Wall-contact slide policy. The sub-floor nonzero grind population now publishes
a bounded slide heartbeat at most once per 30 ticks, anchored on the last
published event or the episode start, with exact-zero severity still fully
suppressed. The DriveLab consumes the policy generically through
`decision_name`, so the new `PUBLISH_SLIDE` decision flows to the ledger without
a missed consumer switch.

## Findings (ranked)

1. Minor, disclosure gap (measurement framing). The drift leg's elapsed-time
   comparison is confounded by the laboratory default 1.0 m/s exit surge.
   `DriveLab._advance_surge` (src/laboratory/drive_lab.gd:1966-2005) triggers on
   `STEERING_UNWIND_RECOVERY`, which every drift run records, while the
   comparison's `RunMode.DRIFT` runs never override the delta (only the
   measurement legs do; tools/handling_comparison/handling_comparison_lab.gd:1428
   and 1506). The recorded exits (sweeper tick 506 of 577, hairpin 435 of 495)
   leave 1.0-1.2 s, so the full 0.5 s ramp lands before the finish on both
   fixtures. Grip runs never drift, so they never surge. The reported hairpin
   drift/grip ratio of 0.99596 therefore includes a surge advantage that the
   drift-leg report and the README do not mention. No check is wrong and the
   runs are honest measurements of "drift schedule plus default exit surge
   versus grip", but the README's parity framing reads as drift-versus-grip pace.
   Suggested fix: disclose the confound in the drift section, record the drift
   leg's surge trigger count, or zero the delta for the drift leg.
2. Minor, stale documentation. tools/handling_comparison/README.md:385 still
   says "the measured blend does not change the motor response". That was true
   at the third run before `bdc9f93`; at this candidate the authored drift
   coefficients are mapped into the motor and the blend does change the response
   (verified by the motor probe and the grip-copied control). The Limits bullet
   immediately below states the opposite. Rewrite or drop the sentence.
3. Minor, documentation overstatement. tools/handling_comparison/README.md:58
   says the drift/grip elapsed-time ratio "must differ from 1.0 by more than one
   60 Hz tick of noise for at least one car on each fixture". The drift case
   only checks that the ratio is finite and positive; the beyond-tick-noise
   assertion exists only in the pure motor probe
   (`_case_motor_drift_coefficient_probe`), and the recorded ten-run sweeper
   ratios are exactly 1.000000 for all three cars. Either enforce the check or
   restate it as a recorded measurement.
4. Minor, design boundary. tools/handling_comparison/handling_comparison_lab.gd:1654
   writes the laboratory's private `_straight_axis_m` directly to re-base the
   course axis on the exit tangent (with `start_position_m`). GDScript permits
   it and the README discloses the re-base, but a tool reaching into another
   class's private state is a boundary smell; a small documented rebase entry
   point on DriveLab would be cleaner.
5. Minor, accounting nuance on an error path. `_advance_surge` advances the
   episode and its cumulative bookkeeping before the adapter step. If the
   adapter then refuses the tick, the granted speed was never applied to physics
   but the cumulative curve advanced, so the episode's total applied grant falls
   short of the configured delta by the refused tick's increment. Reachable
   only on a refused tick, which is a failure path that halts the laboratory in
   practice; not documented. Very low impact.
6. Minor, stale status line. docs/STATUS.md:3 still names coordinator lease run
   `1e3d39cf-2fb6-4196-8d18-48755ee9f61f`, while the candidate's own
   docs/IMPLEMENTATION_LOG.md (20:27 UTC entry) records the takeover as run
   `20c321ca-07d1-4ffe-a0f2-0eb4292fa33e` with the previous lock preserved. The
   previous checkpoint's STATUS corrections did not cover this line.
7. Optional, evidence wording. docs/evidence/m17-drag-reconciliation-20261128.md:81
   attributes the 0.04-0.07% settled-speed shortfall to "the six-significant-figure
   rounding of `k` plus the discrete fixed point". My independent probe shows the
   settled speeds are exact fixed points (identical at 18k/30k/60k ticks) and
   that with the rounded coefficients the continuous fixed point is the declared
   top speed, so the shortfall is the motor's discrete/float32 fixed point, not
   the coefficient rounding. The numbers and the conclusion are correct; only
   the causal attribution is imprecise.

No implementation defects, plan mismatches or missing-evidence gaps beyond the
disclosure items above were found. The four areas' disclosed limits (scripted
drift controller lives only in the tool, no real slip angle, controller-limited
times, runoff scaffolding for the 100 m surge measurement, no overtake within
500 m, no perceptual or acceptance claim) match the code and the reproduced
numbers.

## Verdict

**pass.** The candidate's substantive work is honest about its limits, every
reproducible recorded number matched exactly on this host, and the findings are
documentation and boundary nits that do not change behavior or invalidate any
check. Findings 1-3 are worth a follow-up commit to the two READMEs; the rest
are optional.
