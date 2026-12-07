# Review: quarantine-handling fix.diff

Reviewer: qh-review-ds. Read-only; no product files touched. Method: read the
diff, then `git show`/`git log`/`git diff` on the cited commits, the applied
tree at `work/agents/qh-verify/source/`, the worker's bisect and sweep logs,
and `python3 -I` checks. No Godot run, no network.

## Scope

11 files (tools/ and docs/ only: two new files, nine edits), no src/,
content/, fixtures/, scenes/ or motor file. The "no product change" claim
holds at the diff level.

## Item 1 - cited commits and regression sensitivity

- car_content_mapping: `e9729b2` (J25) added exactly the eight friction fields
  to `HandlingDefinition.to_motor_tuning_fields()`
  (src/data/handling_definition.gd:179-186), now 21 keys, and the
  `missing-friction-group` refusal (src/data/handling_recipe_mapper.gd:430-443).
  New checks are strict: the 21-field count and per-field presence, the
  authored/inert friction split, and the half-group negative control. A real
  regression (dropped field, wrong projected value, spurious finite friction on
  a legacy recipe) still fails. Check arithmetic is internally consistent:
  416 + 96 (8 presence x12) + 122 (friction 72+48 +2 negative) = 634.
- wall_impact: `e066ea2` ("Give the motor lateral grip") confirmed;
  `src/simulation/wall_impact_producer.gd` is unchanged from e066ea2 to main
  (empty `git log`). Bisect logs: b48b3a8 1527/0 -> e066ea2 1258/25, and
  fa380d3 (later, after 2b1d73d/fca43ad) still 1258/25, matching the
  "byte-identical" claim.
- calibration_hairpin_sustained: `e9729b2` confirmed; bisect fa380d3 109/0 ->
  e9729b2 110/14.
- handling_comparison: `e9729b2` + `1c6a1b7` confirmed; bisect 557/0 -> 557/88
  -> 557/107. Comet yaw gain 0.12/0.12 and Slidewinder 0.11/0.13
  (content/cars/starter/*.json) confirm the "drift-yaw-below-grip" premise is
  dead by J25 design.

## Item 2 - wall_impact re-baseline (legitimate, not cherry-picking)

- Tolerances unchanged: severity 0.25/0.15/0.08 and inset 5e-4; the 0.04 corner
  band (`LAB_REGION_CORNER_BAND_NORMALIZED`) unchanged.
- Two checks tightened, none loosened: the LEFT/FRONT/LEFT pulse now scans every
  three consecutive witness ticks, and each focus must be a point-rule FRONT/REAR
  witness (work/agents/qh-verify/source/tools/wall_impact_lab/wall_impact_lab_driver.gd:2432-2503).
- Sweep replayed from the worker logs with python: 18,944 scenarios, 102,138
  witnesses, 0 clearly-dominant (axis margin >0.25) sign-compatible normals
  disagreeing with the published region; deepest point-rule disagreement
  0.0370 X / 0.0284 Z, inside 0.04. Re-pinned values (ticks, insets, severities,
  normals) match the sweep output exactly (e.g. v30 h1.1 first-hit normal
  (0.9344,0.3561), severity 28.349). The e066ea2 failure detail (second-contact
  `local_normal_stable` mismatch; 0.367 m inset on the old 35 m/s wall-end row)
  matches the root-cause narrative. Legitimate re-baseline.

## Item 3 - calibration_hairpin_sustained still tests its purpose

- The diff removes only the two slip-plan identity checks (speed setpoint =
  damping x radius; target-slip). Every drive-line/grip-line check is byte-level
  unchanged: handbrake entry, >=30 sustained ticks, >=90% in band, median in
  band, grip restored, final slip realigned, exit speed, grounded, no contacts,
  finish reached (hairpin_sustained_run_probe.gd:717-895).
- Tuning is now the Practice projection (`RaceRecipeTuning.from_handling`,
  src/race/race_recipe_tuning.gd:7-17) and the committed J39 controller
  (style_controller.gd:27 VERSION 1.0.0, :35 TARGET_SLIP_DEG 25, inside 12-40).
  Slip is still measured from real physics (lab.state.slip_deg()), not from the
  controller, so this is a product-faithful repair, not an easier test.
  136/0, median 17.4 deg, 99.0% of 291 ticks, exit 23.3 m/s, all re-confirmed
  from hs-after logs.

## Item 4 - handling_comparison retirement coverage

- Side-by-side table checks out against the named targets: starter_grip
  (partial-friction refused, bake round-trip, legacy-inert),
  tests/handling/pure_motor_entry.gd (blend endpoints, drift lateral retention,
  steer monotonic), grip_drift_full (three starters, loadouts, ten paired runs,
  slip band, surge deltas, Jolt cross-check), drive (surge wiring, retrigger
  cooldown), drive_lab_surge_qualification.gd. The one loss (grip-copied drift
  coefficients) is genuinely partly degenerate at Comet 0.12/0.12 and is
  disclosed, with the coefficient seam carried by pure-motor blend-endpoint
  checks.

## Item 5 - tiers, timeouts, R7

- ci.sh:1594-1596 defines fast=every-push, extended=nightly/on-demand. Moving
  wall_impact quarantine->extended is a promotion (it actually runs again), not
  a hiding; its deterministic checks run, and the runner still fails the lab on
  the warning (ci.sh:1513 reason=jolt-warning). warnings.allow:12-13 explicitly
  refuses to accept the R7 line, so R7 stays visible. Timeouts 120 s are ample
  for the ~1-2 s labs.

## Item 6 - evidence accuracy

- All verified numbers match: 18,944/102,138, 0.0370/0.0284, before/after
  check counts, all bisect counts, drift stats, J39 a=8.25 and 7.882 s hairpin
  median (docs/evidence/grip-drift-comparison-20261206.md:190). No misleading
  evidence found.

## Minor findings

- tools/wall_impact_lab/scenario_sweep.gd supports only two velocity
  conventions (`--velocity=straight|nose`) and a 54-scenario default grid; the
  evidence's "three initial-velocity conventions" and the 18,944-scenario sweep
  come from the scratch probe (A/N/E modes) and cannot be fully reproduced by
  the committed tool's defaults. The re-pinned rows are all "straight" mode and
  are reproducible. Documentation/reproducibility gap only; no correctness
  impact.
- The committed sweep tool is "data, not a check": it is unregistered and
  un-gated, so its own correctness is not CI-covered. Acceptable for a
  measurement tool, but noted.

## Verdict

No important findings. All four labs' root causes trace to the cited deliberate
commits, the new expectations still fail on a real regression, the wall_impact
re-baseline keeps every structural check and unchanged tolerances and is
corroborated by a 102k-witness sweep with zero out-of-band disagreements, the
hairpin probe still measures sustained-drift physics with the product tuning and
controller, and the retired lab's coverage is genuinely replaced. Only the two
minor reproducibility notes above remain.
