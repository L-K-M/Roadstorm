# M4B prerequisite repair evidence

Date: 2026-12-03
Source SHA: `cf550b5b18d261f0820179495a668621bfce77c2`
Engine: `4.7.2.stable.official.ed1daf0bf`
Status: bounded prerequisite repair only. No training, actor replacement, Git
mutation, agent spawning, schema revision, intent-action v2 experiment or M4B
acceptance claim.

## Verified repairs

- The train corpus contains nine `(seed, family)` pairs at each of Rookie, Racer
  and Expert. The ordered manifest now preserves all 27 `(seed, family,
  difficulty)` records, not the old three seed-keyed dictionary entries. Every
  reset and step asserts the realized record. Train seeds 1101/1707/5505 remain
  disjoint from validation 1808/1909/4404 and evaluation 2202/3303/6606.
- The bridge terminates at participant finish. Its benchmark tick cap truncates.
  PPO defaults to full episodes; `--max-episode-steps N` is an explicit optional
  guard. Actual terminal observations and terminated/truncated flags are retained.
- `ai_shared_v1` still has exactly 64 features and unchanged schema/normalization
  identities. Index 51 now holds the executed normalized steer target from
  exactly `sampled_tick - 12` (0.2 seconds); index 52 uses exactly
  `sampled_tick - 36` (0.6 seconds). Recorded values retain their clipping.
  Neither field reuses the current target or substitutes an older sample when
  the exact sample is absent. Availability is independent for each field:
  `masks.history_valid` is 1 only when both exist, and reset defaults list only
  the unavailable fields. On a fresh episode the first valid pair is at tick 48;
  an explicit tick-zero sample makes the synthetic tick-36 pair valid. Recovery
  clears history once and fresh decisions accumulate without another clear.
  Neighbor gap/lateral/relative features use one delayed ego/opponent snapshot.
  Index 56 scans proximity deltas in the two seconds ending at the delayed
  traffic timestamp. Absent neighbor slots and reset metadata remain intact.
- Evaluation records proposal and corrected/final command stages. Classic exposes
  its available safety categories and correction magnitudes. Learned policies
  emit raw controls with no downstream safety/follower layer; records explicitly
  say `safety_layer_available: false` and count each such decision rather than
  presenting hard-coded zero interventions as evidence.
- Same-seed resets with a new difficulty rebuild the initial scenario. The live
  PPO check-only path passed with Switch inputs and a three-decision guard.

## Commands and results

```sh
# History-schema repair rerun, 2026-12-03:
ROADSTORM_GODOT=$(command -v godot) tools/learning_bridge_lab/run_validation.sh \
  --steps 20 --timeout 240 --log <agent-work>/history-schema-after.log
# 11 cases, 627 semantic checks passed; protocol client 26 checks passed;
# deliberate failure probe refused with rc=73; runner PASS
work/learning-venv/bin/python tools/learning_pilot/test_styles.py
# 7 tests passed, 0 skipped with ROADSTORM_GODOT set
work/learning-venv/bin/python tools/learning_pilot/test_ppo.py
# 6 tests passed

# Earlier prerequisite commands (before this history-schema rerun):
work/learning-venv/bin/python tools/learning_pilot/test_styles.py
# 7 tests passed, 0 skipped with ROADSTORM_GODOT set
work/learning-venv/bin/python tools/learning_pilot/test_ppo.py
# 6 tests passed
work/learning-venv/bin/python tools/learning_pilot/ppo_pilot.py --check-only \
  --style switch --max-episode-steps 3 --work <agent-work>/check-work
# pass=true, manifest_reset=true, one decision, 11.78 s wall
ROADSTORM_GODOT=$(command -v godot) tools/learning_bridge_lab/run_validation.sh \
  --steps 20 --timeout 240 --log <agent-work>/bridge-validation.log
# 11 cases, 613 semantic checks passed at that earlier run; protocol client 26 checks passed;
# deliberate failure probe refused with rc=73
ROADSTORM_GODOT=$(command -v godot) tools/learning_eval_lab/run_validation.sh \
  --regressions-only --timeout 600 --log <agent-work>/eval-validation.log
# 5/5 cases, 5,808 checks passed; actor-corruption failure probe rc=74
git diff --check -- <owned paths>
# passed
```

Earlier full logs are under
`work/agents/bb79873d-72bc-420b-8495-19ed8edfe5e2/`. The history-schema
rerun log is `work/agents/321f4020-9b71-4d85-9477-02fa6e3c13aa/history-schema-after.log`.
The coordinator independently reran the final bridge lab (11 cases, 627 checks,
26 protocol checks, probe rc 73) and evaluation regressions (5/5 cases, 5,808
checks, probe rc 74) after the history-schema correction.
The evaluation runner archived the exact source SHA above and overlaid the
modified bridge and evaluation lab from this working tree. Bridge/evaluation
checks use isolated scratch source copies and the coordinator engine lock.

## Negative and positive controls

- Old dictionary construction retains only three Rookie `slower_lead` records;
  the manifest validator rejects the pair form and the test requires 27 records.
- A 130-decision deterministic fixture finishes beyond the former 100-decision
  horizon; a separate three-decision guard truncates with the actual observation.
- Current-only traffic mutation leaves neighbor features unchanged. Mutating the
  delayed snapshot changes them. Old mixed-snapshot formulas differ from the
  repaired values.
- A contact inside the delayed two-second window sets index 56; a contact 121
  ticks behind the delayed timestamp does not. Proximity deltas, not cumulative
  lifetime counts, drive the feature.
- Explicit history rings verify index 51 uses tick 24 and index 52 uses tick 0
  at sampled tick 36, then tick 36/tick 12 at sampled tick 48. The tick-0 value
  is out of range in the fixture to confirm clipping. The old current-at-51
  formula returns 0.8 at tick 36 and is explicitly rejected against the required
  0.5. At tick 60 the current target is absent from index 51 because tick 48 has
  no sample, proving no current-target reuse or older-sample substitution.
- Fresh real history defaults both fields at reset/tick 12, only 0.6 seconds at
  ticks 24/36, and becomes valid at tick 48. Recovery defaults both fields, then
  only 0.6 seconds at the first two fresh decisions, and becomes valid once the
  third fresh decision provides an exact 0.6-second sample. History is not
  cleared again, and permanent zero erasure remains a rejected negative control.
- Corrupting intervention counters changes aggregate measurements. The learned
  fixture recorded 1,055 proposals and 1,055 uninstrumented safety-absence
  decisions, with no invented corrections.
- Same-seed Racer-to-Expert reset verifies the requested difficulty is realized.

## Artifact integrity and semantics

Current actors remain byte-identical to source SHA:

- Surge SHA-256 `9c0c31af1edd1a4fca51c846f761e6688e402dbfe49ee4ebb5ce6ee134fc8f96`
- Switch SHA-256 `a33b9b00317c9a918fd0560d48958cc35fe7269af443e738d83e06dbf52f21dc`

No style-eval artifacts were overwritten. Old actor parity and historical results
are historical only: the repaired observation semantics require rerunning
inference/evaluation before actor reuse.

Working-tree file hashes at validation:

History-schema rerun hashes:

- `src/learning/race_training_bridge.gd`:
  `d3ef192ee78396730edd7d5fed32042bdae84e36fa59cdade1160d775d4e157b`
- `tools/learning_bridge_lab/validate_learning_bridge_lab.gd`:
  `37465d6afa240f08a4d3dee9acdf5eb29411874c3ac460cf5177473029a7e232`

Earlier working-tree file hashes at validation:

- `src/learning/race_training_bridge.gd`:
  `f0195cbd463a93d91b60d67a207d5980bf299384d84d6c918b6064fd78405b85`
- `tools/learning_pilot/style_env.py`:
  `a32a1a1a306b21c414a8b55a92d377d34b15ba23187f6390b301db4386334171`
- `tools/learning_pilot/bridge_env.py`:
  `36a2a5a2771c8a188705092567054357ad5c58747ed47d0791951d6be22ed353`
- `tools/learning_pilot/ppo_pilot.py`:
  `1cf06cfd555c499b21c4fb44227a47c35be04be7b0d5213895cf2569d2161bb5`

## Remaining M4B blockers

- Intent-action safety architecture is not implemented. Learned raw commands
  still bypass shared safety, commitment and follower behavior; instrumentation
  identifies that absence but cannot repair it.
- Usable-half-width ratification is unresolved. Index 4 retains the existing
  road-width/2 convention; changing it requires the specified schema decision.
- Route-local proximity is not a real Jolt contact impulse or severity signal.
  Contact fairness, bullying resistance and contact acceptance remain unmeasured.
- No retraining, full actor/style evaluation, final holdout, tactical acceptance,
  independent style review or M4B acceptance was performed.
