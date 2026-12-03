# M4B next-experiment delta plan v2

- Date: 2026-12-03 (UTC).
- Base: current `main` at `5ac9b1e6177b5eac763948b8965eace76bd6e96d`. Learning
  paths are unchanged from the reviewed `6708060`; later commits add only
  course/Jolt labs and status evidence.
- Supersedes the experiment design in `work/agents/49f514af-afc3-49c2-a449-d8484bb468dc/report.md` for implementation planning.
- Review addressed: `review/implementation/m4b-experiment-plan-glm53-884e7297.md`.
- Revision review addressed: `review/implementation/m4b-experiment-plan-v2-glm53-1b57de8d.md`.
- Second revision review addressed: `review/implementation/m4b-experiment-plan-v2-stepfun-15235d5e.md`.
- Status: **approved by independent GLM 5.3 and StepFun 5 Preview rechecks;
  separate implementation/probe/training authorization required**. This
  document does not authorize training, actor generation, source changes, Git
  changes, or M4B acceptance.

## 1. Decision and scope

Run one final, bounded M4B pilot iteration only after every prerequisite in this plan passes: a single style-conditioned 64-32-32-4 actor, trained through the already implemented `roadstorm.intent_action.v2` safety/follower seam, with two 8,192-decision training seeds. The two seeds contain **16,384 optimized training decisions total**, not 32,768. A separate 512-decision, no-optimization initialization probe is charged to cumulative consumption.

The experiment asks whether repaired temporal observations, a teleport-safe reward, and a mixed-difficulty recovery curriculum can produce reliable Surge and Switch policies in the route-local laboratory. It does not ask whether more identical PPO steps help the old raw-control actors.

No work already delivered by `dde90a0` or `e15763a` is reimplemented:

- Keep the ordered 27-record training manifest and realized reset/step assertions in `style_env.py` and `bridge_env.py`.
- Keep participant-finish termination, benchmark timeout truncation, and actual terminal observations. Do not restore the 100-decision wrapper.
- Keep exact 0.2/0.6 s executed-steer history, one-time recovery clearing, delayed ego/opponent snapshots, and delayed two-second contact history.
- Keep `RoadstormerIntent`, `ClassicPlanner.plan_proposed`, and single-decode `RaceTrainingBridge.step_intent`.
- Keep historical v1 raw-control evaluation. V1 actors are refused by `step_intent`, not deleted or silently converted.

Remaining work is limited to training-side intent transport, v2 actor export/evaluation glue, the observation corrections in section 4, reward revision and detectors, curriculum scheduling, checkpoint/validation callbacks, fresh holdout tooling, matched-window/reset-cluster instrumentation, and their tests.

## 2. Preregistered pilot ledger and iteration classification

### 2.1 Classification

A **pilot iteration** is one coherent, preregistered learning hypothesis and its train/evaluate/stop decision. Deterministic repeats, check-only processes, and repairs inside the same hypothesis are consumption within that iteration, not new iterations.

| Iteration | Hypothesis and records | Optimized decisions | Classification |
| --- | --- | ---: | --- |
| 1 | Bridge/BC/PPO integration feasibility: initial `a940b23` 512-step run, corrected `96fe491` 512-step run, and its 512-step deterministic repeat | 1,536 | One iteration; the latter two reproduce the corrected integration hypothesis |
| 2 | Fixed-style Surge/Switch PPO at `1f59aa1`, 4,096 decisions per style | 8,192 | One iteration |
| 3 | This conditioned, recovery-first v2 experiment | 16,384 optimized plus 512 probe decisions | Third and final pilot iteration |

This is deliberately conservative about the deterministic repeat: it counts all three completed 512-step PPO processes. Known cumulative optimized consumption before this plan is therefore **9,728 decisions**, not 8,192. Historical check-only decisions are additional consumption and must be copied from their logs into the launch record; they are not optimized samples and are not silently treated as zero.

The coordinator must record this classification in the launch record before any process starts. If the coordinator instead defines an iteration as every training process, this plan is not launchable because it would be a fourth iteration. Under the classification above, exhaustion of iteration 3 ends the pilot; it does not authorize iteration 4.

### 2.2 Consumption caps

- Iteration 3 cap: 500,000 decisions and eight local-machine hours, whichever comes first.
- Planned iteration 3 consumption: 16,896 decisions including the probe.
- Planned cumulative optimized-plus-probe consumption after iteration 3: **26,624 decisions**, plus logged historical check-only decisions.
- One worker, one torch thread, CPU, float32, pinned existing environment. No paid compute.
- Per training seed: 8,192 decisions or 20 minutes, whichever comes first.
- All evaluation: 30 minutes wall cap. An incomplete matrix is incomplete evidence, not a pass.

## 3. Launch prerequisites, in order

1. **Freeze the implementation candidate.** Record the exact source SHA and hashes for every owned path in section 12. If learning, race, handling, course, or fixture code changes after review, rerun the affected checks and obtain plan re-review before training.
2. **Evaluation-only re-baseline of existing actors.** On current repaired `ai_shared_v1` semantics, before the v2 observation correction, run the existing Surge and Switch actors over the existing 81 validation episodes. Preserve the old artifacts. Record finishes, safety caps, recoveries, per-recovery stations, termination reasons, and parity under the repaired bridge. This is 162 evaluation rows and no optimization. The old Switch result is 63/81 with 18 safety caps; the 18 caps are 15 Expert and 3 Racer, not all Expert.
3. **Ratify `ai_shared_v2`.** Section 4 is the complete layout delta. Update the schema/model-card contract before generating any v2 actor. V1 actors remain evaluable only in explicit raw-control mode on the pre-v2 re-baseline.
4. **Implement and validate the delta.** Complete sections 5-11 and the acceptance checks in section 12. No training process may start while a required check is red or absent.
5. **Run the 512-decision initialization probe.** Use the transferred v1 BC actor `131ecf06c37fe5d0c7707188b7b15bec250b5aeda3ec4310711d82f04b826278` as a hypothesis only. The committed corpus contains v1 raw-control actions and old v1 feature values; it is incompatible with v2 action semantics and is not a v2 BC corpus. Run eight diagnostic episodes of 64 decisions, four Surge and four Switch, through `step_intent`, with no optimizer update.
   - Probe passes only with zero nonfinite/schema/decode refusals, exact one-hot style inputs, mean recoveries <=2.0, no episode above five recoveries, no route-bin cluster of three, and at least 6/8 episodes reaching 64 decisions. The 600-second safety cap cannot trigger in a 12.8-second probe and is not used as a probe criterion.
   - If it passes, copy only actor tensors into PPO; critic and Adam remain fresh. Record the probe hashes and metrics in the model card.
   - If it fails, **stop before training**. Regenerating a v2 BC corpus is separate reviewed work, not an unbudgeted fallback in this iteration.
6. **Freeze validation and holdout manifests.** Hash the manifests, actor export code, reward revision, curriculum, and evaluation code before opening holdout scenario 9907.
7. **Record the measured launch estimate.** The 512-decision probe measures short-run v2 decision throughput and observed episode progress/termination behavior. It is not a full-episode timing sample and cannot measure the full episode-length distribution or terminal cleanup. Project each 8,192-decision seed from the measured v2 decisions/s, and project the 756 evaluation rows by applying the measured v2 rate to the historical full-episode row/decision counts. Record the residual full-episode timing uncertainty. Abort if either training projection exceeds 20 minutes or total evaluation projection exceeds 30 minutes.

## 4. Observation contract: narrow `ai_shared_v2` ratification

Keep exactly 64 float32 features in the existing order. `ai_shared_v2` differs from `ai_shared_v1` only at index 4 and in the implementation corrections at 54/55. All `dde90a0` semantics remain intact.

| Index | Preregistered v2 meaning | Rationale |
| --- | --- | --- |
| 4 | Ego lateral offset divided by legal usable half-width `(road_width - 1.8)/2 - 0.5`, clipped to [-1,1]. Nonpositive width refuses safely. | Ratifies the documented car-width/legal-corridor convention and matches v2 lateral decode. This is a real schema revision, not an unrecorded patch. |
| 54 | Seconds since the last **realized executed pass attempt**, divided by 3 and clipped. Use 1.0 before the first attempt. Clear the attempt timestamp once on recovery. | Removes the planner-state substitute. The committed corpus is near-constant 0.067 (4,951 of 5,002 sampled records) because the simulation planner replans every 12 ticks in both raw and intent modes; 1.0 is reachable only transiently after recovery. The replacement measures realized attempts instead. |
| 55 | Valid forward ego distance over the preceding 180 ticks (3 s), divided by 195 and clipped. Sum only finite per-tick forward deltas in [0,25] m; exclude recovery ticks and wrap/teleport deltas. | Removes the current 0.12-0.3 s delayed-snapshot window, which used a 195 m normalization and was roughly 15 times too short. |

A realized attempt at index 54 is a decision with the nearest opponent 0-25 m ahead, absolute lateral separation <=2.5 m, and executed steering toward that opponent of at least 0.15. Record its tick in bridge-owned state, not `ClassicPlanner.last_decision_tick`.

Do not replace grade/bank fields with history/recovery/reversal fields in this pilot. Do not add a yaw-rate sensor. The failed actor's permanent history erasure is already repaired, and the current evidence does not isolate grade, bank, or yaw as the recovery-loop cause. Those fields remain explicitly reported as zero/unavailable where applicable. This keeps the experiment bounded and avoids a second untrained schema change.

Update `pilot.validate_observation`, `RoadstormerPolicy.validate_observation`, bridge constants, actor normalization revision (`ai_shared_v2_norm`), inference validation, model cards, and parity fixtures together. Unknown layouts must refuse. Reset/recovery tests must prove that index 54 clears once and index 55 accumulates only fresh valid distance.

## 5. Training-side `step_intent` transport

Owned changes:

- `tools/learning_pilot/bridge_transport.gd`: add a `step_intent` request that validates `action_decode_revision == roadstorm.intent_action.v2`, calls `RaceTrainingBridge.step_intent` exactly once, and returns its `executed_command` and `intent_telemetry`. Keep raw `step` for historical controls. `hello` advertises both supported modes; reset records the selected mode and refuses mixed-mode episodes.
- `tools/learning_pilot/bridge_env.py`: add an explicit action-mode enum, send intent actions only through `step_intent`, validate the returned revision/telemetry/command, and expose proposal/corrected/final data in `info`. The Gym action/observation spaces remain `(4,)` and `(64,)`.
- `tools/learning_pilot/style_env.py`: replace fixed-style construction with per-episode style selection. Each episode uses exactly `[1,0]` or `[0,1]`, held through reset and every step; `[0,0]` is refused on the v2 path.
- `tools/learning_pilot/ppo_pilot.py`: add conditioned-curriculum and initialization-probe modes. Do not allow the old fixed `--style surge|switch` path to be mistaken for the new experiment.

Required checks: Gymnasium checker, deterministic reset/step replay, actual terminal observations, one decode per decision, terminal-refusal atomicity, v1 refusal at `step_intent`, raw v1 evaluation preservation, and malformed/nonfinite action refusal. Rerun the existing 684-check bridge suite, 26 protocol checks, and intent parity suite rather than rebuilding their controls.

## 6. V2 actor export and real-actor evaluation glue

- Export schema: `roadstorm.learning_pilot.actor.intent.v2`.
- Root fields: `decode_revision: roadstorm.intent_action.v2`, `observation_layout_revision: ai_shared_v2`, normalization revision `ai_shared_v2_norm`, architecture `[64,32,32,4]`, 3,268 float32 parameters, deterministic tanh-squashed mean.
- Action object: count 4 and order `lateral_target,desired_speed_fraction,commitment,drift_preference`.
- `pilot.export_actor` and `ppo_pilot.export_ppo_actor` validate and emit that contract. Existing v1 schemas remain readable for historical evidence.
- `RoadstormerInference` accepts the new schema/action order while retaining strict tensor, checksum, shape, finite-value, and normalization checks.
- `RoadstormerPolicy.predict_action` returns the validated four-value actor action without decoding. `predict` retains its existing historical behavior. The v2 evaluator calls `predict_action`, then `bridge.step_intent`; it must not call `predict` first.
- `LearningEvalLab.run_episode` uses a real loaded actor instead of the fixed fixture `[0,1,0.5,0.5]`. It sets bridge style from the requested one-hot and reuses the single returned decode for execution and instrumentation.

Parity acceptance: <=1e-4 maximum absolute actor-output error over at least 10,000 observations, plus decoded categorical agreement outside the declared 1e-3 boundary band. Also compare Python/GDScript decode and a real-actor evaluation row against the single-decode reference.

### Pace parameterization

Pin action 1 to the existing planner **provisional top-speed-fraction envelope**, not the CalibrationDriver desired speed-profile interval:

| Difficulty | Fraction of actor top speed |
| --- | --- |
| Rookie | 0.70-0.82 |
| Racer | 0.80-0.90 |
| Expert | 0.88-0.98 |

Formula: `target_speed = top_speed * (low + ((a1 + 1)/2) * (high-low))`, before safety. Record `pace_parameterization: roadstorm.classic_planner.top_speed_envelope.v1` in every v2 model card. The two documented parameterizations remain unreconciled; this pilot does not claim to implement the CalibrationDriver profile interval.

## 7. Reward revision and exact detectors

New revision: `roadstorm.reward.m4b3_conditioned.v1`. Never overwrite the old revision. Both styles share one base reward; log every component separately and never compare cumulative weighted reward across styles.

| Component | Exact rule |
| --- | --- |
| `progress` | Sum valid signed per-tick ego distance deltas within the decision, multiply by 0.1, clip to [-1,1.5]. A tick is invalid if ego recovery count changes, either distance is nonfinite, or the delta is outside [-25,25] m. Invalid ticks contribute zero. |
| `clean_pass` | +0.5 for a continuous per-tick ego-minus-opponent gap crossing from <=0 to >0. Both participants must have finite distances/speeds/recovery counts, unchanged recovery counts, and distance deltas in [0,25] m on both sides of the crossing. This excludes **ego and opponent** recovery teleports, backward wraps, and nonfinite/discontinuous steps. |
| `recovery` | -5.0 per new ego recovery event. |
| `off_road_decision` | -0.2 once per decision if any ego tick is off corridor. |
| `no_progress` | -0.02 on a decision whose final speed is <2 m/s and valid forward progress is <0.5 m, except during the first 12 ticks after a recovery. Accumulate within a contiguous no-progress window and cap the window component at **-0.20 total**. The window starts at the first qualifying decision and resets only on a decision with >=0.5 m valid forward progress, an episode reset, or termination. Thus at most ten decisions are charged in one window; there is no per-decision -0.2 cap. |
| `valid_finish` | +2.0 only for the trainable participant's valid finish. |
| `contact`, `heavy_contact` | Explicitly unavailable and zero. Proximity is diagnostic, not a collision. |
| `lane_reversal` | Explicitly unavailable and zero in this bounded pilot. |
| `surge_bonus` | At most +0.5 per opponent per ego lap for a qualifying clean pass. The preceding 3 s must contain at least 36 continuous legal pressure ticks: opponent 0-25 m ahead, both cars continuous/on corridor, ego at least 0.5 m/s faster, and no recovery or wrap in the window. |
| `switch_bonus` | At most +0.5 per opponent per ego lap for a qualifying clean cutback pass. The preceding 3 s must contain at least 36 defended-entry wait ticks with an opponent 0-25 m ahead and lateral separation <=2.5 m, executed label wait/follow, and no commit; the pass must follow an executed steer crossing from <=-0.15 to >=+0.15 or the reverse, with at least 0.5 m lateral movement toward that opponent and no recovery/off-road/wrap in the window. |

`clean_pass` means continuity-clean under the route-local signals. It does not mean Jolt-contact-free. The unavailable contact channel remains a stated limitation.

The -5.0 recovery coefficient deliberately differs from the documented initial
-3.0 reset recipe and the committed `m4b2` reward. This is a new, preregistered
revision intended to make recovery loops costly; it is not an accidental
contract drift.

Pass and bonus keys are `(episode_id, ego_id, opponent_id, ego_lap_index)` in separate paid dictionaries. The ego lap index is read at the crossing tick. Clear both dictionaries on reset. A second crossing of the same opponent in the same ego lap pays neither component again. Style bonuses require a realized qualifying pass; waiting or emitting a label alone pays zero.

Detector tests must cover: genuine pass; ego recovery; opponent recovery; either-car wrap; nonfinite either car; either-car distance discontinuity; same-pair second crossing in one lap; a new lap; no-progress ten-decision cap and reset; post-recovery grace; Surge pressure threshold; Switch wait/cutback threshold; waiting without a pass; and unknown reward-component refusal.

## 8. Curriculum scheduler and episode semantics

Use full episodes. The 300-decision value is a **diagnostic threshold**, not a truncation: episodes continue to participant finish or the existing benchmark timeout. This avoids teaching the policy that a long recovery episode simply disappears at 60 seconds.

The scheduler has four 2,048-decision stages per seed. Stage is selected from cumulative decisions at episode reset; an episode that crosses a boundary finishes in its starting stage. The realized stage, scenario record, style, and randomized recipe are logged.

| Stage | Decision offsets | Episode recipe |
| --- | --- | --- |
| A: safe follow and first pass | 0-2,047 | 50% `slower_lead` Rookie, 25% `faster_pursuer` Rookie, 25% `slower_lead` Racer |
| B: pass and recovery | 2,048-4,095 | 50% `slower_lead` Racer, 25% `faster_pursuer` Racer, 25% `off_line_recovery` Racer |
| C: patience and mixed traffic | 4,096-6,143 | 50% `off_line_recovery` Racer, 25% `slower_lead` Expert, 25% `faster_pursuer` Racer |
| D: complete mixed races | 6,144-8,191 | Repeat the nine-record cycle below: five Expert, three Racer, one Rookie; every family appears three times |

Stage D cycle: `slower_lead/Expert`, `faster_pursuer/Expert`, `off_line_recovery/Expert`, `slower_lead/Racer`, `faster_pursuer/Racer`, `off_line_recovery/Expert`, `slower_lead/Rookie`, `faster_pursuer/Expert`, `off_line_recovery/Racer`.

Only existing train seeds 1101/1707/5505 and the three committed families are used. For each episode, derive deterministic values from SHA-256 of `m4b-curriculum-v1|training_seed|episode_index|field`:

- Initial gap: `12 + digest % 29` meters, range 12-40 m.
- Ego lateral: legal-corridor fraction -0.6, 0.0, or +0.6.
- Ego station: one of 140, 180, 360, 580 or 800 m, selected by
  `digest % 5`. This avoids the current seed-parity placement that fixes every
  training episode at 180 m.
- Opponent personality: cautious, balanced, or assertive.
- Style: episodes 0/1 modulo 4 are Surge, episodes 2/3 modulo 4 are Switch, giving exact 50/50 sampling over each four-episode block.

Stock-car/upgrade-band randomization and trainable-slot rotation are deferred: the current fixture exposes fixed stock recipes and one training ID, and adding an upgrade/loadout API would broaden this pilot. Log this limitation. Frozen opponents remain single-agent training.

The scheduler publishes a realized histogram after every reset. Any mismatch between requested and realized `(seed, family, difficulty, personality, style, recipe)` aborts the run.

Opponent personality is simulation-level state in the current bridge. T2 owns
the reset/transport plumbing that applies the requested personality before
each episode and verifies the realized value; it is not left as an unowned
curriculum field.

## 9. Reachable reliability and stop rules

### 9.1 Online training rules

- Immediate abort: seed leakage, manifest mismatch, schema/reward revision mismatch, unknown reward component, nonfinite observation/reward, worker failure, or export parity >1e-4.
- Early stage A/B: after at least 20 completed episodes, abort if more than 50% exceeded 300 decisions. Before 20 episodes, record but do not abort on that fraction alone.
- Late stages C/D: after at least 10 completed late episodes, abort if more than 10% exceeded 300 decisions **or** fewer than 90% reached a valid participant finish. Until 10 episodes, continue to the checkpoint unless another immediate rule fires.
- Abort if late-episode mean recoveries exceed 3.0 after at least 10 late episodes, or any single episode exceeds 10 recoveries.
- Stop each seed at 8,192 decisions or 20 minutes. A wall-capped partial rollout is recorded as unoptimized; it is not a completed learning sample.

These rules replace the contradictory “any 300-decision hit aborts” rule. A 90% finish gate is now reachable.

### 9.2 Midpoint and final validation gates

At 4,096 decisions, checkpoint and evaluate both style one-hots on the fixed 27-row validation subset defined in section 11. Stop that seed if either style has mean recoveries >1.0, any episode >3 recoveries, a reset cluster of three in one route bin, a safety-cap termination, or repeated recovery at the same gate. Do not automatically start seed 1812 on the same confirmed defect. The two preregistered training seeds are **1811 and 1812**, in that order.

At 8,192 decisions, for **each seed and each style**, require on the 81-row validation matrix:

- 81/81 valid participant finishes, including 27/27 per family and 27/27 per difficulty.
- Zero safety caps, refusals, environment errors, or 300-decision threshold excesses.
- Mean recoveries <=1.0; no episode above 3.
- No `(course_revision, difficulty, 100 m route bin)` cluster containing >=3 recovery events across that style/seed/course-difficulty batch. This is a hard seed-selection failure, not a diagnostic-only flag; Classic's cluster count is reported for context but does not waive it.
- Zero learned-path emergency replacements; material road/collision corrections <5% of proposals. Report categories, magnitudes, and proposal denominators.
- Matched Classic finish-time ratio in 0.90-1.10 per family and aggregate. The 1,000 m one-lap fixture makes finish time and clean-lap time the same measurement; do not generalize that equality to whole courses.

Select one seed for holdout without opening holdout: hard gates first, then lower mean recoveries, higher clean-pass success, lower material-correction rate, and finally lower training seed. Preserve both seeds' results even when one wins.

## 10. Fresh 9907 holdout

Create `tools/learning_holdout_lab/` with a manifest loader, runner, validator, and failure probe. It reuses bridge construction but **not** `LearningEvalLab._arrange_traffic` seed-parity placement. For `slower_lead` and `faster_pursuer`, ego lateral is the listed fraction of the legal corridor at the listed station. For `off_line_recovery`, ego lateral is exactly 0.8 m beyond the legal corridor edge on the listed side, matching the family's defining training/validation condition. For `faster_pursuer`, the gap is behind the ego; for the other families it is ahead. Remaining traffic keeps the existing 24 m + 6 m spacing and family speeds. The requested personality is applied to simulation opponents for Classic and both learned styles, not only to the Classic baseline.

The exact 27 scenarios are:

| Seed | Family | Difficulty | Personality | Station m | Ego lateral placement | First opponent gap m |
| ---: | --- | --- | --- | ---: | ---: | ---: |
| 9907 | slower_lead | rookie | cautious | 800 | +0.0 | 24 |
| 9944 | slower_lead | rookie | balanced | 360 | -0.6 | 37 |
| 9981 | slower_lead | rookie | assertive | 360 | +0.6 | 25 |
| 10018 | slower_lead | racer | cautious | 800 | +0.6 | 35 |
| 10055 | slower_lead | racer | balanced | 140 | +0.0 | 20 |
| 10092 | slower_lead | racer | assertive | 800 | +0.0 | 22 |
| 10129 | slower_lead | expert | cautious | 800 | +0.6 | 34 |
| 10166 | slower_lead | expert | balanced | 360 | +0.0 | 39 |
| 10203 | slower_lead | expert | assertive | 800 | -0.6 | 35 |
| 10240 | faster_pursuer | rookie | cautious | 360 | -0.6 | 34 |
| 10277 | faster_pursuer | rookie | balanced | 360 | +0.6 | 24 |
| 10314 | faster_pursuer | rookie | assertive | 360 | +0.0 | 34 |
| 10351 | faster_pursuer | racer | cautious | 580 | +0.6 | 19 |
| 10388 | faster_pursuer | racer | balanced | 800 | -0.6 | 28 |
| 10425 | faster_pursuer | racer | assertive | 580 | +0.6 | 16 |
| 10462 | faster_pursuer | expert | cautious | 800 | +0.6 | 15 |
| 10499 | faster_pursuer | expert | balanced | 140 | +0.0 | 17 |
| 10536 | faster_pursuer | expert | assertive | 360 | +0.0 | 29 |
| 10573 | off_line_recovery | rookie | cautious | 140 | edge +0.8 m | 25 |
| 10610 | off_line_recovery | rookie | balanced | 580 | edge +0.8 m | 32 |
| 10647 | off_line_recovery | rookie | assertive | 800 | edge -0.8 m | 21 |
| 10684 | off_line_recovery | racer | cautious | 140 | edge -0.8 m | 40 |
| 10721 | off_line_recovery | racer | balanced | 360 | edge -0.8 m | 34 |
| 10758 | off_line_recovery | racer | assertive | 140 | edge +0.8 m | 28 |
| 10795 | off_line_recovery | expert | cautious | 360 | edge +0.8 m | 36 |
| 10832 | off_line_recovery | expert | balanced | 360 | edge +0.8 m | 32 |
| 10869 | off_line_recovery | expert | assertive | 580 | edge +0.8 m | 28 |

Manifest schema: `roadstorm.learning_holdout.m4b3.v1`. Store the table, course/fixture hashes, engine version, reward/observation/action revisions, and a manifest SHA-256. Encode lateral placement as either `corridor_fraction` in [-1,1] or `off_corridor_edge_m` with a nonzero signed magnitude; `off_line_recovery` rows must use the latter with magnitude 0.8. The loader refuses duplicate IDs/seeds, missing rows, nonfinite/illegal placement, an on-corridor `off_line_recovery` row, and any seed present in train or validation. Freeze the selected actor and code hashes before reading scenario results.

Evaluate Classic and the selected actor's two style one-hots on all 27 rows: 81 rows. BC is not a v2 control because its corpus/action semantics are incompatible; do not relabel a raw v1 BC run as a v2 result. Require 27/27 finishes per style, zero safety caps, mean recoveries <=1.0, and no episode above 3. This holdout detects gross overfit/leakage only; it is not final acceptance.

The production prerequisite for at least 20,000 legal v2 demonstration
transitions remains deferred and is not satisfied by this pilot. The committed
24,300-record corpus has only 8,100 training-split rows and uses incompatible
v1 features/actions; the tensor transfer in section 3.5 is an experimental warm
start, not v2 behavioral cloning.

## 11. Validation subset and instrumentation

### Fixed 27-row validation subset

From the committed 81-row validation matrix, take every `(seed, family, difficulty)` group and select personality index `(family_index + difficulty_index) mod 3`, with family order `slower_lead, faster_pursuer, off_line_recovery`, difficulty order `rookie, racer, expert`, and personality order `cautious, balanced, assertive`. This yields 27 rows, nine per family, nine per difficulty, and nine per personality. Store the expanded IDs in `m4b_validation_v2.json`; the tool must assert the selection rule and exact count.

### Matched-window metrics

Instrument the existing episode telemetry. An opportunity starts after a fixed 2 s warm-up when an opponent is 0-25 m ahead, and lasts up to 3 s or until the encounter ends. T5 owns a deterministic prefix-replay fork: store the episode's initial state and executed action prefix at each opportunity, restore the initial state in a fresh bridge, replay the prefix, require the opportunity-tick state digest to match, then continue each policy from that reconstructed full state. This reconstructs traffic/executed history, intent planner state and paid dictionaries without adding a mid-race `RaceSimulation` restore API. Do not launch a second simulation merely to count windows, and do not treat a bare initial-state restore without prefix replay as sufficient. Exclude invalid windows before counting and report exclusions.

For each pair Classic-Surge, Classic-Switch, and Surge-Switch, collect at least 50 valid matched windows across the three available pilot families. Label follow/attempt, left/right pass, commit within 0.6 s/wait, and drift-entry category using the BENCHMARKS definitions. Raw numeric differences, idle delay, jitter, and guard-repaired unsafe proposals do not count.

The BENCHMARKS cloning-only pair is omitted because the committed v1 BC corpus
and action semantics are incompatible with `ai_shared_v2`; it must not be
relabeled as a v2 control.

Pilot style gates:

- At least 25% meaningful semantic differences per pair, with numerator/denominator and Wilson 95% intervals.
- Surge's realized pressure-to-pass rate and clean-pass success exceed Switch's, without higher recovery or off-road rates.
- Switch's defended-entry wait duration and safe cutback-pass rate exceed Surge's, without more total commits, lane reversals, or recoveries.
- Both styles remain inside the 0.90-1.10 matched Classic pace band.
- Two independent blinded reviewers inspect full selected-seed Surge and Switch races and label pressure versus patient cutback using a preregistered checklist. If review is unavailable, style remains unverified even if numeric gates pass.

The six-family, >=200-window final gate remains open; this pilot has only three laboratory families.

### Reset-cluster instrumentation

Every recovery emits `(episode_id, participant_id, recovery_count, tick, lap_index, station_m, route_bin)` with `route_bin = floor(station_m / 100)`. Aggregate by `(course_revision, difficulty, route_bin)` for each style/seed batch. Three or more events in one bin is a hard seed-selection failure under section 9; Classic's count is diagnostic context only. Preserve event rows so the aggregate can be recomputed.

## 12. Bounded implementation tasks and acceptance checks

| Task | Owned paths | Acceptance check |
| --- | --- | --- |
| T0: preregistration and manifests | This document; new `tools/learning_pilot/m4b_experiment_v2.json`, `m4b_validation_v2.json`; new `tools/learning_holdout_lab/m4b_holdout_v2.json` | JSON contracts validate; 27 holdout rows exactly match section 10; seed disjointness; ledger and iteration classification recorded |
| T1: observation/reward bridge | `src/learning/race_training_bridge.gd`; bridge lab validator/tests | `ai_shared_v2` refusal/parity; indices 4/54/55 exact; all section 7 detector tests; existing bridge/history/reset controls remain green |
| T2: transport and scheduler | `tools/learning_pilot/bridge_transport.gd`, `bridge_env.py`, `style_env.py`, new `curriculum.py`, `ppo_pilot.py`; bridge reset plumbing | Gym checker; reset/step replay; one `step_intent` decode; exact style, scenario, station and opponent-personality histograms; full episodes with 300-decision diagnostic only |
| T3: export and evaluation glue | `tools/learning_pilot/pilot.py`, `ppo_pilot.py`; `src/learning/roadstormer_inference.gd`, `roadstormer_policy.gd`; `tools/learning_eval_lab/learning_eval_lab.gd` | New actor schema loads; v1 historical mode remains; 10,000-observation parity <=1e-4; real v2 actor executes through one decode; no fixture action remains |
| T4: callbacks and selection | New `tools/learning_pilot/training_callbacks.py`; `ppo_pilot.py` | Atomic checkpoints at 2,048/4,096/6,144/8,192; midpoint 27-row validation; stop rules fire on fraction fixtures; selected checkpoint reproducible from validation only |
| T5: metrics and holdout | `tools/learning_pilot/style_tactics.gd`; new `tools/learning_holdout_lab/` runner/validator/probe; evaluation output schema; bridge action-prefix capture/replay helper | 50 matched windows per pair from identical prefix-reconstructed full states; recovery event rows and hard cluster refusal; exact 81-row holdout matrix with off-corridor recovery rows and opponent personality applied to every policy; corruption probe returns distinctive nonzero |
| T6: evidence and review | New evidence record and model-card templates under `docs/evidence/` and `tools/learning_pilot/` | All checks on final candidate; two independent plan/code reviews; no training record exists until separately authorized |

Required existing checks after the final edit: `test_pilot.py`, `test_intent_decode.py`, `test_styles.py`, `test_ppo.py`, `test_style_tactics.py`, bridge lab, inference lab, evaluation regressions, and `git diff --check` on owned paths. New tests must fail against the old 54/55 formulas, any-guard abort, raw training transport, fixed evaluation action, on-corridor off-line holdout rows, unapplied opponent personality, initial-state-only matched-window restore, and parity-based holdout placement.

## 13. Negative controls

1. **Already implemented, rerun:** scenario-collapse manifest control, stale/current traffic separation, exact history/reset behavior, safety-seam single decode, and v1 raw-control preservation.
2. **Reward teleport controls:** mutate ego recovery, opponent recovery, ego wrap, opponent wrap, and either-car nonfinite state one at a time. Pass payment must remain zero; the old any-gap-crossing implementation must fail.
3. **Payment-key controls:** cross the same opponent twice in one lap and pay once; cross in a new lap and pay again; reset and repay. Apply the same checks independently to Surge and Switch bonuses.
4. **No-progress controls:** ten charged decisions reach -0.20 and an eleventh adds zero; >=0.5 m progress resets; the first 12 post-recovery ticks are exempt.
5. **Constant/unsafe policies:** zero intent, full brake, full speed, fixed left, fixed right, and alternating left/right must not pass finish/recovery gates on the 27-row holdout. Report their actual outcomes rather than assuming refusal.
6. **Style conditioning:** identical observations with `[1,0]`, `[0,1]`, and `[0,0]`; the first two reach inference, `[0,0]` refuses on v2. Swapped style cards/one-hots refuse and cannot be reported under the named style.
7. **Evaluation leakage:** assert train/validation/holdout seed disjointness, freeze actor/code before holdout, repeat the frozen evaluation twice in-process, and require identical state digests.
8. **False-PASS controls:** corrupt finish, recovery, pass, intervention, window, and cluster counters one at a time; each must cause a distinctive refusal/nonzero exit.

## 14. Compute and wall estimate

Measured prior style throughput was 44.12-46.50 decisions/s. Therefore 16,384 optimized decisions estimate to **352-372 seconds (5.9-6.2 minutes)** of training, not 12.2 minutes. Reserve 25% for full episodes, intent telemetry, and curriculum variation: **440-464 seconds (7.3-7.7 minutes)** expected. The authoritative cap remains 20 minutes per seed, 40 minutes total.

| Activity | Rows/decisions | Expected wall | Hard cap |
| --- | ---: | ---: | ---: |
| Existing Surge/Switch repaired-bridge re-baseline | 162 evaluation rows | 5.7 min | 10 min |
| Initialization/throughput probe | 512 decisions | 1.0 min including startup | 2 min |
| Two training seeds | 16,384 decisions | 7.3-7.7 min | 40 min |
| Midpoint validation | 108 rows | 3.8 min | shared evaluation cap |
| Final validation, both seeds plus one Classic matrix | 405 rows | 14.3 min | shared evaluation cap |
| Selected-seed fresh holdout, Classic plus two styles | 81 rows | 2.9 min | shared evaluation cap |
| All evaluation combined | 756 rows | **26.7 min** at the measured 515 s / 243 rows | **30 min** |

The 515 s/243-row rate was measured on the v1 raw path before the repaired
bridge and carries no reserve for v2 intent decoding. The 26.7-minute projection
uses 89% of the 30-minute cap. The 512-decision probe measures short-run v2
decisions/s, not full-episode timing. Before training, apply that measured rate
to the historical full-episode row/decision counts and re-project all 756 rows;
record the residual episode-length/terminal-cleanup uncertainty and abort if
the projection exceeds 30 minutes. An incomplete matrix remains incomplete
evidence and is never reported as a pass.

Expected end-to-end machine time is about **40.7-41.1 minutes** (5.7 + 1.0 + 7.3-7.7 + 26.7), excluding implementation and independent review. Hard training-plus-probe-plus-evaluation ceiling is 72 minutes, about **1.2 machine-hours** and no more than 1.2 core-hours with one worker/thread. This is far below the remaining pilot ceiling but is not permission to exceed the preregistered caps.

## 15. What remains unproven without Jolt whole-race contacts

- Route-local proximity is not a collision impulse, heavy-contact severity, blame, bullying resistance, or contact fairness. The M4B contact gate remains open.
- The 1,000 m kinematic fixture cannot establish whole-course pace, mixed-surface/crest/bank behavior, integrated eight-car Jolt handling, or launch-course completion.
- Safety corrections can mask weak proposals. Raw, corrected, and final stages must all be reported; correction-dominated driving is not learned competence.
- Two seeds support a bounded pilot decision, not final three-seed variance or release reproducibility.
- The 27-row holdout and three-family pilot cannot replace every launch course/difficulty, six challenge families, >=200 matched windows per pair, or full-race independent review.
- The v1 BC transfer, if the probe passes, is an experimental warm start, not valid v2 behavioral cloning.
- Index 4 is ratified here, but grade/bank/yaw sensors, stock/loadout randomization, trainable-slot rotation, and the CalibrationDriver pace-profile reconciliation remain deferred.
- Actor-output parity is not gameplay parity; the real v2 evaluation seam and final shipped checkpoint still require compatibility checks after any later simulator/handling change.

## 16. Final stopping decision

If both seeds fail the same recovery gate, stop the pilot and report the observation/safety hypothesis as unsupported for this configuration. Do not increase PPO steps, relax the finish criterion, remove Switch, or silently substitute Classic. If one seed passes validation but holdout fails, preserve the failure and end the pilot under the iteration-3 classification. This plan is not M4B acceptance.
