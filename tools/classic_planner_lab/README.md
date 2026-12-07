# M4.2 Classic tactical planner laboratory

Pinned-Godot checks for the pure `src/race/classic_planner.gd` DECISION/CONTROL
component. The planner consumes a `ClassicObservation` (the documented
physical-unit equivalent of the committed shared observation record, decodable
from the 64-feature vector by `ClassicObservation.from_record`), plus explicit
difficulty and personality inputs, and produces:

1. a `TacticalIntent` record dictionary in the committed
   `schemas/intent/tactical_intent.schema.json` shape;
2. a safety-layer result that clamps or refuses that intent;
3. one normalized `DriverCommand` through the fixed `CalibrationDriver`
   follower seam.

It owns no scene, body, clock, RNG, file or network. The same observation
sequence and planner state always produce the same intent and command. This lab
is not a driving test and does not claim M4.2 acceptance.

## Files

| Path | Role |
| --- | --- |
| `src/race/classic_planner.gd` | owned component: observation decoding, tactical decisions, safety layer, follower seam, demonstration telemetry |
| `tools/classic_planner_lab/classic_planner_lab_checks.gd` | 22 lab cases and shared assertions |
| `tools/classic_planner_lab/validate_classic_planner_lab.gd` | headless `SceneTree` validation entry point |
| `tools/classic_planner_lab/failure_probe.gd` | deliberate failing-check control, exit 3 |
| `tools/classic_planner_lab/run_validation.sh` | frozen-source, private-cache, shared-lock runner |

## Component behaviour

`ClassicPlanner.plan(observation, personality)` validates the observation,
decodes difficulty and personality profiles, and runs the decision pipeline:

- **Follow the racing line.** A clear road targets the authored path centre
  (`lateral_target_norm` 0) with `follow` commitment and a free pace scaled by
  upcoming curvature and surface grip. `road_curvature_50m` is in 1/m;
  `ClassicObservation.from_record` decodes observation feature 17 (signed
  curvature x 100 m) by dividing by 100. The `curvature_units_feature_path`
  case pins that a 100 m radius decodes to 0.01 and reaches
  `CORNER_PACE_MIN`, while a 1 km sweeper decodes to 0.001 and does not.
- **Overtake left/right.** A slower leader inside the difficulty's pass window
  with a lateral side room and a legal separation produces an
  `overtake_left`/`overtake_right` decision, a `commit_pass` proposal and a
  lateral target on the open side.
- **Follow a slower leader.** A slower leader with no room, or too close and
  closing to pass safely, is followed at a reduced target speed.
- **Defend.** A faster pursuer closes behind within the difficulty's defend
  window; the planner holds the inside of the upcoming corner and does not
  brake-check.
- **Recover.** An off-line car, an airborne car or an invalid progress
  direction enters recovery; invalid progress is refused by the safety layer.
- **Drift.** Tight, fast, high-grip corners request drift; a mild corner
  retains the prior preference; a straight requests grip. Drift is a preference
  only; legal entry remains the motor's concern and the follower seam leaves
  `handbrake` at zero.

The intent record carries the proposed values, the ordinary difficulty decode,
the executed commitment/drift state and the safety telemetry separately, as
`schemas/intent/tactical_intent.schema.json` requires. The 0.4 s (24-tick)
minimum commitment is held even when the proposal moves back into the wait
band; only a hazard interruption ends it early.

The safety layer constrains the intent to the road corridor
(`lateral.decoded_offset_m`), closing-speed and contact rules
(`contact_rule`), passing room and physical capability
(`pace.target_speed_m_s`). A close, fast-closing car dead ahead with the intent
pointed at it is an emergency stop rather than a softening. Every correction
records proposed/applied values and the BENCHMARKS materiality flag; a refusal
records `safety.emergency` with a kind, reason and tick.

The follower seam authors a short straight road-plane line at the intent's
decoded lateral offset and target speed, then calls the fixed
`CalibrationDriver.decide`. The real path follower consumes the same two intent
fields; this seam proves the command conversion and the "no hidden speed
changes" chain: command throttle/brake derive only from the corrected target
speed through the follower's fixed law.

### Difficulty and personality inputs

Difficulty and personality construction reads `ClassicCalibration` as its
single source of truth. The lab compares both public difficulty constructors
and all three personality presets field-by-field against those references.

| Difficulty | Perception age | Reaction delay | Pass / defend gap | Desired reference-profile interval | Planner pace envelope (fraction of top speed) |
| --- | --- | --- | --- | --- | --- |
| Rookie | 18 ticks | 2 decisions | 20 / 16 m | 0.85-0.90 | 0.70-0.82 |
| Racer | 12 ticks | 1 decision | 28 / 20 m | 0.93-0.98 | 0.80-0.90 |
| Expert | 7 ticks | 0 decisions | 36 / 24 m | 0.98-1.00 | 0.88-0.98 |

Personality changes reaction and pace within the same physical limits:
`cautious` (+1 reaction decision, 0.90 pace scale, 0.85 pass-gap scale),
`balanced` (baseline), `assertive` (-1 reaction decision, 1.08 pace scale,
1.15 pass-gap scale). The calibration's fourth `reserved` slot remains
provisional and outside the planner enum.

The desired interval is a fraction of the CalibrationDriver reference profile.
The planner's 5 Hz pace envelope is a distinct, provisional fraction of top
speed. The pure planner observes neither the reference path/profile nor a
station, so applying the desired interval would require guessing an invalid
conversion. It is therefore carried and reported only; its effect on the 5 Hz
pace target is zero. `pace_envelope_fraction` and
`desired_interval_application` make that separation explicit in telemetry.
The physical-limit case confirms the committed starter limits are identical
across difficulties and the planner clamps to the same top speed.

### Demonstration telemetry

`PlanResult.telemetry` records the decision and reason, difficulty and
personality, traffic age and reaction delay, corridor half-width, the proposed
decode, the safety outcome (refusal, emergency, corrections, intervention
ticks), the executed commitment/drift state, the follower telemetry and the
final command. It also reports the desired reference-profile interval, the
separate planner pace envelope and the `reported_only` application status. The proposed intent, ordinary decode, safety changes and final
command are therefore visible separately.

## Run

From the repository root, with the pinned Godot 4.7.2 binary on `PATH` (or
`--godot`):

```sh
sh tools/classic_planner_lab/run_validation.sh \
  --project . \
  --godot godot \
  --lock work/agents/coordinator/godot-test.lock \
  --work-root work/classic_planner_lab \
  --lock-wait 300 --outer-timeout 120 \
  --log work/classic_planner_lab/validator.log \
  --summary-out work/classic_planner_lab/summary.json \
  --evidence-out work/classic_planner_lab/evidence.txt \
  --keep-scratch
```

The runner exports a plain frozen `git archive` of the checkout's current
committed `HEAD` (or `--source-sha`), overlays only
`src/race/classic_planner.gd` and `tools/classic_planner_lab/**`, imports that
private copy with private `HOME`/`TMPDIR`/XDG directories, and runs the
validator and the deliberate failure probe. Every engine call is serialized on
the coordinator lock and bounded by `timeout -k 5` plus the runner's outer
watchdog. It never writes the live checkout's `.godot/` cache.

Exit codes: `0` validator passed and the probe exited its distinctive rc 3;
`1` a validation/output/cleanup gate failed; `2` unsafe input or an
unusable/mismatched engine.

The validator prints one `CLASSIC_PLANNER_LAB_CASE {...}` line per case, then
`CLASSIC_PLANNER_LAB_SUMMARY {...}` and `CHECKS_TOTAL=n CHECKS_FAILED=n`. The
probe prints `CLASSIC_PLANNER_FAILURE_PROBE {...}` with `"pass":false` and
exits 3.

## Cases

| Case | Coverage |
| --- | --- |
| `observation_decoding_from_record` | 64-feature vector decode into physical units, raw-input lane-offset override, nonfinite refusal |
| `follow_racing_line_decision` | clear-road decision, decode, command contract, no corrections |
| `overtake_left_right_and_reaction` | left/right pass selection, commit execution, rookie/racer/expert reaction ordering |
| `slower_leader_follow_reaction` | blocked close leader follows at reduced pace; distant leader is not an emergency |
| `defend_position` | faster pursuer triggers defend without a contact correction or brake-check |
| `recover_off_line_and_invalid_progress` | off-line recovery steering back; invalid progress is an emergency stop |
| `safety_wall_and_capability_corrections` | road clamp and overspeed clamp with materiality flags |
| `safety_contact_softening_and_ram_refusal` | alongside contact softened away; deliberate ram shape refused |
| `safety_contact_backward_leader_speed_floor` | a leader rolling backward inside the follow gap bounds the pace at a stop, never a negative target the follower would refuse |
| `safety_invalid_progress_and_zero_width` | invalid progress, zero usable width and nonfinite observation refusals |
| `difficulty_ordering` | traffic age, reaction delay and target-speed ordering across rookie/racer/expert |
| `personality_ordering` | reaction and pace ordering across cautious/balanced/assertive within physical limits |
| `determinism_and_nonmutation` | bit-identical repeated intents/commands; observation and returned-command nonmutation |
| `commitment_hold_and_interruption` | 0.4 s minimum hold, release at 24 ticks, hazard interruption with reason |
| `drift_decode_and_retain` | drift/grip thresholds, retain resolution and post-reset `none` |
| `intent_record_contract_shape` | schema-shaped intent invariants: decode, pace, labels, materiality, emergency coherence |
| `no_ram_negative_control` | close blocked leader is refused, braked and never steered into |
| `follower_seam_matches_intent` | steer/throttle laws, target speed and lookahead match the corrected intent |
| `source_observation_record_roundtrip` | observation record to intent source/participant/difficulty/style/tick agreement |
| `calibration_reference_agreement` | every decoded difficulty/personality profile field equals `ClassicCalibration`; desired intervals increase with difficulty; fourth slot stays provisional |
| `physical_limits_identical_across_difficulties` | committed starter limits and fingerprints match across difficulties; planner top-speed clamps match |

## Missing gates this lab does not close

- **Scene/DriveLab integration:** no scene, body, physics, motor, gearbox or
  input routing is exercised. The follower seam is a pure `CalibrationDriver`
  call, not the integrated path follower.
- **60 Hz per-tick safety:** safety runs at the 5 Hz decision cadence here;
  `safety.interventions.ticks` records the decision tick that applied a
  correction. The per-tick override loop is not integrated.
- **M4.3 calibration:** profile wiring is checked, but the planner pace
  envelope remains provisional and the desired reference-profile interval is
  reported only. The calibration reference runs in the physical-limit case are
  longitudinal laboratory measurements, not integrated gameplay or M4.3
  difficulty tuning.
- **Seeded race harness:** no race state, grid, contacts, resets, lap
  completion or pacing telemetry is exercised.
- **Learned styles:** Surge/Switch style inputs are recorded but Classic rules
  do not use them; cloning-only and PPO producers are out of scope.
- **Drift execution:** drift is a preference; the motor's legal drift entry
  conditions and handbrake response are not exercised.
- **M4.2 acceptance:** this lab proves the pure planner slice only. It does
  not satisfy the milestone's integrated evidence requirements.

## Limits

- Pure in-memory DECISION/CONTROL math only: no scene, body, physics query,
  clock, rendering, audio, input routing, traffic simulation, networking or
  race rules.
- One pinned local engine; no cross-version, exported-template, platform,
  controller, visual or release claim.
- Determinism here means identical inputs give bit-identical outputs in this
  lab. It is not a cross-host physics parity claim.
