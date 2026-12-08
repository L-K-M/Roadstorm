# StepFun step-5 review rounds, Jolt wall slide (2026-12-08)

## Round 1

- minor: `tools/static_clip_lab/validate_static_clip.gd:74` still records `distance_at_contact` at tick 391, although the updated lab pins first wall contact at 387 (`:106`). The "does not trap" check at `:111` now starts about four ticks into the slide, so its baseline moved and the check is slightly weaker. Record the distance when `first_wall_tick` is set, or explicitly rename and rebaseline the check.
- minor: `docs/evidence/jolt-wall-slide-20261208.md:458` claims no car leaves the course, but `work/agents/jolt-wall/scripts/diag_race.gd:175` only records maximum lateral offset and minimum body height; it never compares lateral offset with the local road half-width plus runoff. Add that per-tick check or soften the claim.
- minor: `docs/evidence/jolt-wall-slide-20261208.md:303` and `:305` say the far-origin refusal occurred at tick 5. The logs show zero-based loop tick 6 on base (`work/agents/jolt-wall/runs/lab/final-wall-slide-base-labs.log:6`) and tick 7 without clearance (`work/agents/jolt-wall/runs/lab/final-wall-slide-v-noclear.log:4`). Correct the tick wording.

No important findings.

The initial slide is planned from the contact endpoint with the into-wall component removed and clearance added; `Session.plan_from` checks the sweep and endpoint, and the final phase replans a static-safe path before commit. I found no introduced order or float nondeterminism. Kinematic behavior is isolated from `RaceMotionTick`, and the moved Jolt digests are explained by the slide and 0.25 mm clearance rather than relaxed assertions.

The new lab fails 10/19 on base and the clearance and velocity variants fail as reported. The 7.4 s stuck recovery is consistent with the unchanged 0.5 m/s for 3 s rule because the car is genuinely creeping; it is not a blocking regression. The residual 18 sustained speed-gap ticks are disclosed and do not reintroduce the zero-translation glue.

VERDICT: PASS
