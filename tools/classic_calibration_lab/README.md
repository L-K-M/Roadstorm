# M4.3 Classic calibration-reference laboratory

Pinned-Godot checks for the pure `src/race/classic_calibration.gd` component.
The component builds the committed reference path, the three difficulty
calibrations and the four Classic personality slots, derives the
CalibrationDriver reference speed profile from the committed balanced-starter
physical limits, and produces five deterministic reference runs per
difficulty/personality cell. It reports the desired speed profile, perception
age, reaction delay, pass window and physical-limit invariants.

It owns no scene, body, clock, RNG, file or network. This lab is not a driving
test, not a seeded race, and does not claim M4.3 acceptance.

## Files

| Path | Role |
| --- | --- |
| `src/race/classic_calibration.gd` | owned component: reference path, difficulty/personality calibrations, reference speed profiles, five-run cells, invariants |
| `tools/classic_calibration_lab/classic_calibration_lab_checks.gd` | 8 lab cases and shared assertions |
| `tools/classic_calibration_lab/validate_classic_calibration_lab.gd` | headless `SceneTree` validation entry point |
| `tools/classic_calibration_lab/failure_probe.gd` | deliberate failing-check control, exit 3 |
| `tools/classic_calibration_lab/run_validation.sh` | frozen-source, private-cache, shared-lock runner |

## Reference path

The committed reference path is the handling-fixture segment composite: the
authored segments of `fixtures/handling/{straight,sweeper,hairpin,esses,gravel}.json`
concatenated in that order on a flat road plane. It is 1,487.3746 m long with
744 arc-length samples at 2 m nominal spacing, four equal-distance sectors and
the authored widths, surfaces, radii, angles and turn directions. The lab
re-reads the fixture JSON and compares every segment, so the path cannot drift
from the committed fixture geometry.

## Difficulty and personality calibrations

The desired speed-profile intervals are the documented GAME_DESIGN values:
Rookie 85-90%, Racer 93-98%, Expert 98-100% of the CalibrationDriver reference
profile. Perception ages are the documented traffic observation ages in ticks
(18/12/7); reaction delays are the planner's committed 5 Hz decision offsets
(2/1/0); pass and defend windows are the planner's provisional tactical values,
recorded as calibration inputs.

| Difficulty | Desired profile fraction | Perception age | Reaction delay | Pass window | Defend window |
| --- | --- | --- | --- | --- | --- |
| Rookie | 0.85-0.90 | 18 ticks | 2 decisions | 20 m | 16 m |
| Racer | 0.93-0.98 | 12 ticks | 1 decision | 28 m | 20 m |
| Expert | 0.98-1.00 | 7 ticks | 0 decisions | 36 m | 24 m |

Personality slots: `cautious` (+1 reaction decision, 0.90 pace scale, 0.85 pass
gap scale), `balanced` (planner baseline), `assertive` (-1 reaction decision,
1.08 pace scale, 1.15 pass gap scale) and a provisional fourth `reserved` slot.
The final four Classic personalities are separate work; nothing here finalizes
them. The three planner presets are checked field-by-field against
`ClassicPlanner.PersonalityProfile.preset`.

## Runs

A run is a deterministic longitudinal pace reference over the reference path.
The committed `CalibrationDriver` recomputes throttle/brake at the documented
5 Hz tactical cadence and holds the command across the 60 Hz motor ticks; the
committed `ArcadeMotor` integrates the balanced-starter physical limits along
the path arc. The target speed profile is the desired-profile interval midpoint
scaled by the personality pace scale and clamped to the top speed. Each cell
records five identical same-host runs, their median/min/max lap time, four
sector splits and the spread. The spread is a determinism measure (zero), not a
sampled race distribution; the seeded race harness owns real variance.

## Cases

| Case | Coverage |
| --- | --- |
| `reference_path_contract` | fixture segment agreement, stations, sectors, curvature, surfaces, arc-length positions |
| `physical_limits_from_recipe` | balanced-starter mapping, motor tuning, copy identity, malformed-recipe refusal |
| `difficulty_profiles` | desired fractions, perception ages, reaction delays, pass windows, planner profile consistency, ordering |
| `personality_profiles` | four slots, planner preset agreement, ordering, no finalized personality |
| `five_run_references` | 12 cells, 60 runs, completion, sector sums, median/min/max, zero spread, whole-report determinism |
| `physical_limits_invariant` | identical limits in every cell, plus eight deliberate mutation probes |
| `desired_profile_perception_and_ordering` | pointwise target ordering, reference profile limits, pace ordering, physical-limit checks |
| `summary_contract` | summary schema, counts, invariant keys, cell/run schemas, JSON round-trip |

## Run

From the repository root, with the pinned Godot 4.7.2 binary on `PATH` (or
`--godot`):

```sh
sh tools/classic_calibration_lab/run_validation.sh \
  --project . \
  --godot godot \
  --lock work/agents/coordinator/godot-test.lock \
  --work-root work/classic_calibration_lab \
  --lock-wait 300 --outer-timeout 120 \
  --log work/classic_calibration_lab/validator.log \
  --summary-out work/classic_calibration_lab/summary.json \
  --evidence-out work/classic_calibration_lab/evidence.txt \
  --keep-scratch
```

The runner exports a plain frozen `git archive` of the checkout's current
committed `HEAD` (or `--source-sha`), overlays only
`src/race/classic_calibration.gd` and `tools/classic_calibration_lab/**`, imports
that private copy with private `HOME`/`TMPDIR`/XDG directories, and runs the
validator and the deliberate failure probe. Every engine call is serialized on
the coordinator lock and bounded by `timeout -k 5` plus the runner's outer
watchdog. It never writes the live checkout's `.godot/` cache.

Exit codes: `0` validator passed and the probe exited its distinctive rc 3;
`1` a validation/output/cleanup gate failed; `2` unsafe input or an
unusable/mismatched engine.

The validator prints one `CLASSIC_CALIBRATION_LAB_CASE {...}` line per case,
then `CLASSIC_CALIBRATION_LAB_SUMMARY {...}` and `CHECKS_TOTAL=n
CHECKS_FAILED=n`. The probe prints `CLASSIC_CALIBRATION_FAILURE_PROBE {...}`
with `"pass":false` and exits 3.

## Missing gates this lab does not close

- **Scene/DriveLab integration:** no scene, body, physics server, contact,
  reset or motor-body adapter is exercised. The run is a longitudinal pace
  model; lateral steering, drift execution and surface response are not
  integrated.
- **Full course route:** the reference path is the handling-fixture composite,
  not Riviera Run or another full course.
- **Seeded race harness:** no grid, race state, contacts, resets, lap
  completion, pacing telemetry or real run variance is exercised.
- **Final personalities:** the fourth slot is provisional and the final four
  Classic personalities are separate work.
- **Planner integration:** the calibrated `DifficultyProfile` is consistent with
  the planner's field names, but the planner still constructs its own
  provisional profiles. Wiring the calibrated values into `ClassicPlanner` is
  an M4.3 integration decision, not done here.
- **M4.3 acceptance:** this lab proves the pure calibration-reference slice
  only. It does not satisfy the milestone's integrated evidence requirements.
