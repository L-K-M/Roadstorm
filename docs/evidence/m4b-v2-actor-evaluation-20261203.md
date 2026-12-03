# M4B v2 actor export and evaluation glue

Date: 2026-12-03. Scope: T3 of `m4b-experiment-plan-v2-20261203.md`, sections 3, 6 and 12. No training, optimization, holdout opening or Git mutation was performed. Changes remain uncommitted for coordinator integration.

## Contract

`roadstorm.learning_pilot.actor.intent.v2` exports:

- Root `decode_revision: roadstorm.intent_action.v2`, `observation_layout_revision: ai_shared_v2`, and `pace_parameterization: roadstorm.classic_planner.top_speed_envelope.v1`.
- Architecture `[64,32,32,4]`, float32, exactly 3,268 parameters, tanh/tanh/linear hidden layers and deterministic `tanh(linear_output)` mean.
- Action count 4 and order `lateral_target,desired_speed_fraction,commitment,drift_preference`.
- Normalization revision `ai_shared_v2_norm`, finite positive scales, 64 means/scales and the existing clip formula.
- SHA-256 over canonical tensor JSON, checked together with tensor names, shapes, values and parameter count.

`pilot.export_actor(..., model_schema="roadstorm.learning_pilot.actor.intent.v2", output_activation="tanh")` and `ppo_pilot.export_ppo_actor(..., model_schema=pilot.INTENT_MODEL_SCHEMA)` validate and emit this contract. BC exposes explicit `--actor-schema intent-v2`; conditioned PPO modes export v2 and refuse a legacy override. Legacy defaults remain unchanged. V2 model cards carry the decode, observation and pace revisions. V1 actor loading, raw decoding and evaluation remain supported.

GDScript inference accepts the array action order for v2 and retains the historical string/document seam through the policy loader. `predict_action` validates the observation, actor/layout agreement and actor output, then returns four undecoded values. `predict` retains command behavior and refusal codes. V2 observation validation checks the intent revision, style one-hot, normalization revision, legal corridor, and feature 4 against legal-corridor normalization. Python applies the corresponding v2 observation checks while retaining v1 records.

`LearningEvalLab.run_episode` now loads a real actor, calls only `predict_action`, and calls `bridge.step_intent` once. Requested style and layout are configured before bridge reset. Execution and instrumentation reuse the returned command and telemetry. Classic and v1 raw evaluation still use their historical paths. The former fixed `[0,1,0.5,0.5]` fixture and fixture policy class were removed.

## Synthetic fixtures

The actor and references under `work/agents/52bc1a36-2b74-483c-8676-6a1208e55250/` are synthetic acceptance fixtures, not trained policies. Seed 3203 created the weights and 10,000 uniform observations. No optimizer was run.

| Artifact | SHA-256 |
| --- | --- |
| synthetic actor | `45270adeef3eb7fe19207e7898d02e1733c19d2261f3874dd0c5527e1f93bd93` |
| actor reference JSONL | `fca1ddbf3d69500094753e1a20176f891ea029b5221d8ecd28d19ad0475988b2` |
| decode reference | `6abac3c5e2d201b14dc2eceac4c88542b8043821135a9cd54bdf1204feb1ec73` |

## Checks

Engine: `4.7.2.stable.official.ed1daf0bf`. Python: `work/learning-venv/bin/python`.

1. `work/learning-venv/bin/python tools/learning_pilot/test_pilot.py`: 8 tests passed.
2. `work/learning-venv/bin/python tools/learning_pilot/test_ppo.py`: 6 tests passed.
3. Synthetic fixture generation:
   `work/learning-venv/bin/python work/agents/52bc1a36-2b74-483c-8676-6a1208e55250/prepare_v2_reference.py`.
   Produced 10,000 actor cases and 32 Python/GDScript decode cases.
4. `KEEP_SCRATCH=1 ROADSTORM_STAGE_DIR="$PWD/work/agents/52bc1a36-2b74-483c-8676-6a1208e55250/scratch" tools/learning_bridge_lab/run_validation.sh --log "$PWD/work/agents/52bc1a36-2b74-483c-8676-6a1208e55250/bridge-validation.log"`:
   684 historical bridge checks, 81 v2 bridge checks and 26 protocol checks passed. Deliberate failure probe returned its expected 73. Logs: `bridge-validation.log`.
5. Focused validator, run in the frozen bridge source stage with owned files overlaid:
   `godot --headless --fixed-fps 60 --path "$stage" --script res://tools/learning_inference_lab/validate_m4b_v2_inference.gd -- --fixtures="$PWD/work/agents/52bc1a36-2b74-483c-8676-6a1208e55250"`.
   Result: 50,169 checks passed, 10,000 observations, maximum absolute actor-output error `1.52197697667056e-7` (limit `1e-4`). All 32 decode cases agreed numerically and categorically. Outside the declared `1e-3` boundary band, 54/54 categorical values agreed; five boundary cases were excluded. Nine malformed/checksum/shape/finite/normalization/revision controls refused distinctively. A real loaded synthetic actor executed three Switch decisions and matched a separately executed single-decode reference state digest and first-decision proposal/correction/final instrumentation. A historical `predict` override recorded zero calls.
6. Existing evaluation validator in the same stage:
   `godot --headless --fixed-fps 60 --path "$stage" --script res://tools/learning_eval_lab/validate_learning_eval_lab.gd -- --seeds=2202 --intent-actor="$PWD/work/agents/52bc1a36-2b74-483c-8676-6a1208e55250/synthetic_intent_actor.json"`.
   Result: 9,183 checks passed across 13 cases, including Classic, historical PPO and BC episodes and loaded v2 actor instrumentation. Log: `eval-full.log`.
7. Focused regression subset: same validator with `--regressions-only --seeds=2202,3303,6606`: 5,808 checks passed.
8. `godot --headless --fixed-fps 60 --path "$stage" --script res://tools/learning_eval_lab/failure_probe.gd -- --intent-actor=".../synthetic_intent_actor.json" --decode-reference=".../synthetic_decode_reference.json"`: expected exit 74; historical checksum/observation refusals and v2 checksum, normalization and lateral-observation refusals passed. Log: `failure-probe.log`.
9. Direct Python PPO v2 export smoke using an untrained `PilotPolicy`: validated schema, 3,268 parameters, deterministic tanh export and pace revision. Temporary actor was removed.
10. Python v2 observation controls: 32 valid observations accepted; normalization, one-hot, decode revision and lateral-value mutations refused. `git diff --check` passed.

## Validated source hashes

| File | SHA-256 |
| --- | --- |
| `tools/learning_pilot/pilot.py` | `721414b7fd2d0be3e1255943397a7ce357dfc1e5d5f5b4628172e27a75537325` |
| `tools/learning_pilot/ppo_pilot.py` | `0531c8d8a08b13a4a7b1ead8fbb6c7ddc497f10c63f6d7060c4034d5bdc8eff0` |
| `src/learning/roadstormer_inference.gd` | `1c05e50e3b373aa9ed0fd7b2bf631bad33856847972bde258cc7d17a9a73f450` |
| `src/learning/roadstormer_policy.gd` | `9431a37d6c5908d9988bfd1c2e5412ff52154f1d8ea92cd5b55d65ec49f0de5c` |
| `tools/learning_eval_lab/learning_eval_lab.gd` | `3be6af00d29e44b8ab9eb429a6318b72345f481d8d9212690e9668c9df4cf6ea` |
| `tools/learning_eval_lab/validate_learning_eval_lab.gd` | `1460bf5e0d1dcb9b0ca3774f834749ec807dec0d4fb3076a0f43e331c59fd7db` |
| `tools/learning_eval_lab/failure_probe.gd` | `3772230089f92759ae6e6a08a1463e23f24558e2ffb671e148340d122e7f5c20` |
| `tools/learning_inference_lab/validate_m4b_v2_inference.gd` | `0c8e96792c83ef61b8f9e3c0ff71546efab96aa2bf33462bf87a31510d111006` |
| `tools/learning_eval_lab/run_validation.sh` | `6aa2b61867ec933988050a350bf99c7f0c4df72b245331b041613d7806ba7cee` |
| `tools/learning_pilot/prepare_style_policy.py` | `5983d529f19232e747895b4b2ecfa5abfd358bb1a5531e2032ea6515f77989ba` |
| `tools/learning_pilot/run_style_tactics.sh` | `3c31063b76f9a805ac90a1e845c678cac77c200f13eb846db7ee3149cd93046a` |

## Limitations

- The evaluation suite covered the 27 existing validation scenarios for seed 2202, not all 81 validation scenarios and not scenario 9907 or any holdout scenario.
- Actor-output parity uses synthetic weights and observations. It proves numeric/decode/evaluator glue, not policy quality.
- Decode parity compares ordinary numeric fields and commitment/drift labels against the independent Python reference. GDScript remains authoritative for full follower and safety commands.
- The evaluation shell now overlays the current inference source and accepts `--intent-actor` and `--decode-reference`. The coordinator reproduced the canonical shell on seed 2202 with 9,183 passing checks and all four v2 failure-probe controls. The generated style-overlay controls also pass after updating their generator for the `predict_action` refactor.
- The aggregate checks in the existing evaluator used mean-versus-total decision fields incorrectly; these owned validator assertions were corrected to compare total uninstrumented decisions against mean decisions times episode count.
- An independent LongCat review was attempted but its provider returned HTTP 429 before producing a review. No independent review result is claimed.
