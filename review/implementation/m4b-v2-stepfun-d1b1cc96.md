# M4B v2 implementation review

- Reviewer route: StepFun 5 Preview via Pi, session `d1b1cc96-642d-4121-bfc4-46cf3adb212c`
- Date: 2026-12-03 UTC
- Candidate: `b61ed634ba50d6dd62f3a93d430234c2a2058a71`
- Diff reviewed: `b0aa78e..b61ed63`
- Governing plan: `docs/evidence/m4b-experiment-plan-v2-20261203.md`
- Verdict: **CHANGES REQUIRED**

## Scope and method

I reviewed the exact committed tree through `git show`, `git diff`, and isolated
`git archive b61ed63` snapshots. I did not train, optimize, generate or select
an actor, open a 9907-10869 holdout scenario, edit source, or mutate Git. The
only repository write is this report.

The review covered the v2 observation/reward bridge, raw/intent transport,
curriculum, actor export/inference/evaluation, callbacks and selection, holdout
loader/runner/validator, matched-window instrumentation, historical v1 paths,
and the false-PASS controls.

## Findings

### 1. Blocker: the initialization probe is an unconditional PASS and is not bound to the preregistered warm start

`tools/learning_pilot/ppo_pilot.py:143-173` collects probe metrics but never
applies the section 3.5 gates. `tools/learning_pilot/ppo_pilot.py:254-266` then
prints `"pass": true` and returns 0 for every completed probe. There is no check
for mean recoveries <=2.0, maximum recoveries <=5, a three-event route-bin
cluster, or at least 6/8 episodes reaching 64 decisions.

Verified with a fake no-optimization environment that terminated immediately
and reported 20 recovery events per episode. `run_initialization_probe` returned
`decisions=8`, `mean_recoveries=20.0`, `max_recoveries=20`, and
`episodes_reaching_64=0`; the CLI path still hardcodes PASS.

The transferred actor is also not pinned. `transfer_bc_actor` at
`tools/learning_pilot/ppo_pilot.py:47-79` accepts any document with the v1 schema,
valid tensor shapes, and a valid checksum. It does not enforce the required
actor SHA-256 `131ecf06c37fe5d0c7707188b7b15bec250b5aeda3ec4310711d82f04b826278`.
A different v1 actor can therefore be used while the launch record claims the
preregistered hypothesis.

This invalidates launch prerequisite 5 and can authorize training after a failed
probe.

### 2. Blocker: curriculum training does not run required validation or online stop rules

Production curriculum mode constructs
`CheckpointValidationCallback(args.output)` without a validation supplier at
`tools/learning_pilot/ppo_pilot.py:305-315`. The callback consequently records
checkpoints but no midpoint or final validation. After `learn`, the code exports
`actor.json` and returns success at `tools/learning_pilot/ppo_pilot.py:319-325`
without requiring validation results.

The pure stop-rule functions in `tools/learning_pilot/training_callbacks.py` are
not called by the training path. A repository search finds their only callers in
tests. Early/late 300-decision rules, late finish rate, recovery limits, and
immediate abort categories therefore do not stop a real curriculum run.

No code reads `tools/learning_pilot/m4b_validation_v2.json` or asserts its
27-row selection rule. The required 27-row midpoint and 81-row final matrices
cannot be produced by this implementation. The holdout freeze record also has
no field proving that its actor came from `select_checkpoint`, so any valid v2
actor can be frozen and evaluated.

Static reproduction: run curriculum mode with the production callback. It can
reach 8,192 decisions, write four checkpoints, export an actor, and finish with
`validation_callbacks: []`. This is not a valid section 9 training pass.

### 3. Blocker: the holdout validator accepts contradictory finish, personality, and counter evidence

`tools/learning_holdout_lab/validate_holdout_lab.gd:329-341` gates on the bare
`participant_finished` boolean and summed refusal/error counters.
`tools/learning_holdout_lab/validate_holdout_lab.gd:349-389` does not validate
finish reason, truncation, realized personality, initial placement, actor
revision, or nonnegative per-row refusal/error counts.

I executed the validator on its synthetic 81-row control and observed:

- A row with `participant_finished=true`, `termination_reason="tick_limit"`, and
  `bridge_truncated=true` still passed with no failures.
- A row with `personality_realized=0` different from the requested personality
  still passed with no failures.
- Setting one Surge row to `refusals=-1` and the next to `refusals=1` still
  passed because the invalid values cancel in the style total.

These are false-PASS paths for the fresh holdout gate and for the required
corruption controls.

### 4. High: validation-only selection is not bound to the fixed matrix and ranks the wrong clean-pass metric

`tools/learning_pilot/training_callbacks.py:161-212` checks row count and coarse
family/difficulty finish counts, but never checks scenario IDs, seeds,
personalities, or the exact `m4b_validation_v2.json` selection rule. I supplied
81 final rows per style with every `scenario_id` set to `"duplicate"` and
`validation_hard_gates` returned `[]`.

`tools/learning_pilot/training_callbacks.py:222-235` defines the second ranking
key as the fraction of finished rows with zero recoveries. The plan requires
higher clean-pass success. In a verified fixture with equal mean recoveries,
seed 1811 had `clean_pass_success=0.95` and seed 1812 had
`clean_pass_success=0.10`; selection chose 1812 because it had more
zero-recovery rows. The supplied pass-success values were ignored.

This can accept a fabricated validation matrix and select the wrong seed for
holdout.

### 5. High: curriculum cycles are offset by the global episode index instead of restarting at each stage

`tools/learning_pilot/curriculum.py:85-90` selects
`cycle_index = episode_index % len(cycle)`. The episode index is global across
all stages, while the plan preregisters a stage recipe and a Stage D cycle that
begin at that stage.

Verified reproduction: after six 410-decision episodes, cumulative decisions are
2,460 and the next stage is B. The next recipe is `faster_pursuer/racer`, cycle
index 2, rather than the first Stage B entry `slower_lead/racer`. Other episode
counts start Stage B at `off_line_recovery/racer` or another offset. The realized
histogram can exactly match the corrupted request, so `assert_realized` does not
detect the plan mismatch.

Full-episode lengths make this offset data-dependent and non-reproducible across
minor timing or policy changes.

### 6. High: post-recovery no-progress grace still charges an existing no-progress window

`src/learning/race_training_bridge.gd:551-558` exempts a decision only when the
window count is zero. If a window already has charges, the `else` branch emits
`-0.02 * _no_progress_decisions` during the first 12 post-recovery ticks.

Verified reproduction on the exact candidate with `_no_progress_decisions=1`,
`_last_recovery_tick=180`, race tick 191, zero speed, and no valid progress:
`no_progress=-0.02`. The preregistered grace requires `0.0`. At a capped window
this repeatedly charges `-0.20` during grace.

The existing test covers grace only with an empty window, so it misses this
case.

### 7. High: Switch bonus lateral movement is not required to occur after the steer crossing

`src/learning/race_training_bridge.gd:908-942` records whether any steer crossing
occurred, then measures lateral movement from the first to last tick of the
whole three-second window. It does not tie the 0.5 m movement to the crossing.

Verified reproduction: ego moves 0.8 m toward the opponent before the steer
crossing, crosses steering direction at ticks 150/160, and has 0.0 m movement
after the crossing. `_switch_window_qualifies(200, "comet.1")` returns `true`.
The plan requires the pass to follow the crossing with the qualifying lateral
movement. This pays `switch_bonus` for a non-qualifying sequence.

### 8. High: matched-window reconstruction neither digests all bridge state nor supports real learned actors

`src/learning/race_training_bridge.gd:596-603` omits `_traffic_history` and
`_last_recovery_tick` from the v2 state digest. Traffic history drives indices
54/55 and both style windows; `_last_recovery_tick` drives no-progress grace.
Verified reproduction: clearing `_traffic_history` and changing
`_last_recovery_tick` left `state_digest()` byte-for-byte unchanged. A prefix
replay can therefore report a matching "full state" digest while relevant
bridge-owned state differs.

In addition, `tools/learning_pilot/matched_window_lab.gd:490-548` only runs
`SyntheticBridge`, and `tools/learning_pilot/matched_window_lab.gd:590-685` only
runs one Classic probe. There is no actor argument or real Surge/Switch replay
path. The required 50 learned matched windows per pair cannot be produced by
this tool.

### 9. Medium: recovery clustering sums ordinal recovery numbers instead of counting event rows

`tools/learning_pilot/training_callbacks.py:114-122` adds
`event["recovery_count"]` for every event. Recovery event rows use that field as
the one-based recovery index, not as an increment.

Verified reproduction: two event rows in one bin with `recovery_count` values 1
and 2 produce a cluster count of 3. The plan requires three recovery events.
This can falsely abort a valid seed and makes cluster results incompatible with
`RecoveryEventLedger`, which emits one row per event.

### 10. Medium: style gates compare Surge safety to Classic and accept only one pace ratio

`tools/learning_pilot/matched_window_lab.gd:431-432` rejects Surge only when its
recovery/off-road totals exceed Classic. The plan requires Surge's pressure and
clean-pass advantages without higher recovery or off-road rates than Switch.
Surge can therefore be worse than Switch but better than Classic and pass.

`tools/learning_pilot/matched_window_lab.gd:408-445` accepts one
`p_pace_ratio`; it cannot enforce the required 0.90-1.10 band separately for
both learned styles.

### 11. Medium: the required constant-policy negative control is not implemented as a 27-row gate

`tools/learning_holdout_lab/validate_holdout_lab.gd:262-290` and
`tools/learning_holdout_lab/failure_probe.gd:84-113` run the six constant policies
on one synthetic scenario with a 90/120-decision probe limit. They record actual
outcomes but do not run the required 27-row matrix or assert that each policy
fails the finish/recovery gates. Several controls finish the single synthetic
scenario, as the evidence document acknowledges.

Section 13 control 5 therefore remains absent and cannot be counted as a
false-PASS control.

## Checks that passed

The following focused checks passed on isolated archives of `b61ed63` unless
noted. These passes do not negate the findings above.

- Existing bridge validator: 12 cases, 684 checks, 0 failures.
- V2 bridge validator: 81 checks, 0 failures.
- Protocol client: 26 checks, 0 failures.
- Synthetic v2 inference/parity validator: 50,169 checks, 10,000 observations,
  maximum absolute error `1.52197697667056e-7`, 32/32 decode cases, 54/54
  out-of-boundary categorical values, real-actor single-decode state digest and
  instrumentation match.
- Existing evaluation regressions with the synthetic intent actor: 6 cases,
  5,821 checks, 0 failures.
- Focused holdout validator: 7 cases, 607 checks, 0 failures, zero real holdout
  races.
- Matched-window validator: 19/19 self-checks and the private Classic prefix
  replay passed.
- Python callback/curriculum suites: 24 tests passed.
- Python pilot, PPO, and styles suites in an archive snapshot: 21 tests passed.
- Python intent-decode suite in the exact clean checkout: 6 tests passed.
- Expected failure probes: bridge exit 73 with `pass:false`; evaluation,
  holdout, and matched-window probes exit 74 with `pass:true`.
- `git diff --check b0aa78e..b61ed63` produced no output.

No correctness defect was found in the focused actor export/inference parity,
real-actor single-decode evaluation seam, checkpoint atomic replacement, raw/v1
preservation checks, holdout manifest hash/seed-disjointness checks, or explicit
holdout placement construction.

## Limits

- No training, optimization, actor generation, actor selection, or real
  initialization probe was run.
- No 9907-10869 scenario was opened. Holdout executable checks used synthetic
  seeds only.
- The inference parity run used the existing synthetic fixture under
  `work/agents/52bc1a36-2b74-483c-8676-6a1208e55250/`; it is not learned-policy
  evidence.
- The full 10,000-decision bridge benchmark, real 27/81-row validation matrices,
  real learned matched-window matrix, real 81-row holdout matrix, CI, exports,
  and platform launches were not run.
- Findings 2, 8, 10, and 11 include static path analysis where executing the
  missing production workflow would require training or holdout access.
