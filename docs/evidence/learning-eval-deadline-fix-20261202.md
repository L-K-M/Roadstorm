# Learning evaluation deadline fix

Date: 2026-12-02. Scope: `tools/learning_eval_lab/**` only. This evidence does
not claim M4B acceptance, style quality, gameplay readiness or production
finish-deadline DNF rates.

## Defect and required protocol

`LearningEvalLab.make_scenario_bridge()` passed difficulty, the 36,000-tick
episode cap, zero countdown and the 600-second safety cap, but omitted
`standard_deadline_seconds`. `RaceSimulation.build()` therefore applied its
production default of 120 seconds.

The assignment records the prior post-repair Switch result as 63/81 finishes,
zero bridge truncations, zero errors and zero refusals, with all 18 non-finishes
terminating as `standard_deadline`. That result is preserved here as the
misconfigured baseline, not as final policy acceptance. The raw baseline log was
not present in this job directory, so its per-episode rows are not independently
rehashed here.

`PLAN.md` M4.1 requires mechanical evaluation with finish deadlines disabled and
separate measurement of legitimate deadline DNFs. `docs/OPPONENT_AI.md` M4B also
explicitly disables production finish deadlines for completion acceptance. The
seeded mechanical lab uses `standard_deadline_seconds: 1000000000.0`.

## Change

- Added `STANDARD_DEADLINE_SECONDS := 1000000000.0` and
  `SAFETY_CAP_SECONDS := 600.0` to the evaluation lab.
- Passed the disabled standard deadline explicitly when building every
  evaluation bridge. The 36,000-tick cap, 600-second safety cap and 3,001-decision
  invariant guard are unchanged.
- Recorded the configured standard deadline and safety cap in held-out, episode
  and aggregate summaries.
- Added `mechanical_completion_disables_production_deadline`. It verifies the
  actual bridge options and runs a normalized Classic-guided policy governed
  near 3 m/s. The policy emits valid commands without refusals and finishes
  after 210.66666666666666 simulated seconds (1,054 decisions).
- Documented that safety-cap termination is not a bridge truncation or a finish.
  Production deadline DNF measurement remains a separate protocol.

## Regression result

Pinned Godot: `4.7.2.stable.official.ed1daf0bf`. The standard shared lock was
used for every engine invocation.

Positive run:

```sh
tools/learning_eval_lab/run_validation.sh --timeout 300 --regressions-only \
  --log work/agents/1eee33a9-7324-4769-97fe-746e33d0cc62/regression.log
```

Result: 5/5 cases, 5,801/5,801 checks. The deadline case passed 13/13 checks.
The slow policy terminated as `participant_finished` at 210.67 seconds with the
configured deadline at `1000000000.0` and safety cap at `600.0`.

Mutation check: the deadline option was temporarily omitted, the same command
was run, and the fix was restored. Result: exit 1, with the deadline case failing
4/13 checks. The bridge reported `120.0`; the slow policy DNFed as
`standard_deadline` after 139.883333333333 seconds (700 decisions). This proves
the regression observes the production-deadline failure rather than only
checking a constant.

Artifact SHA-256:

| Artifact | SHA-256 |
| --- | --- |
| Positive regression log | `d271f7d89dd3ac69417cd8d8b33f8aa21ee27d9a0a19bb50f4eb8f5226894910` |
| Deadline-option mutant log | `2e76ff33ff3413e6745f8129cf38f69b4079ad4eb50399c67cd5698b60fee141` |

## Full evaluation runs

All accepted runs printed frozen source
`a4edff7d75d3e22a0dd0c6fed4f7a2932837a9d5` and source archive SHA-256
`ee4b4a7d3e9eaf353c25ee03c44be48c9185ca9ce1bafd00e31239ecaf472a15`.
The held-out corpus SHA-256 was
`9b87baafff6b074be33e87fd890cc452a0fc757c52c547d20a57381612caa4b1`.
Each run evaluated all 81 held-out episodes for Classic, PPO and BC, plus one
deterministic repeat per policy.

| Run | Policy | Finished | Bridge truncations | Errors | Refusals | Termination reasons | Runner result |
| --- | --- | ---: | ---: | ---: | ---: | --- | --- |
| Committed | Classic | 81/81 | 0 | 0 | 0 | `participant_finished: 81` | PASS, 12/12 cases, 10,641 checks |
| Committed | PPO | 81/81 | 0 | 0 | 0 | `participant_finished: 81` | PASS, 12/12 cases, 10,641 checks |
| Committed | BC | 81/81 | 0 | 0 | 0 | `participant_finished: 81` | PASS, 12/12 cases, 10,641 checks |
| Surge | Classic | 81/81 | 0 | 0 | 0 | `participant_finished: 81` | PASS, 12/12 cases, 10,641 checks |
| Surge | Surge PPO | 81/81 | 0 | 0 | 0 | `participant_finished: 81` | PASS, 12/12 cases, 10,641 checks |
| Surge | BC | 81/81 | 0 | 0 | 0 | `participant_finished: 81` | PASS, 12/12 cases, 10,641 checks |
| Switch | Classic | 81/81 | 0 | 0 | 0 | `participant_finished: 81` | FAIL, 11/12 cases, 19 checks failed |
| Switch | Switch PPO | 63/81 | 0 | 0 | 0 | `participant_finished: 63`, `safety_cap: 18` | FAIL, 11/12 cases, 19 checks failed |
| Switch | BC | 81/81 | 0 | 0 | 0 | `participant_finished: 81` | FAIL, 11/12 cases, 19 checks failed |

Every summary reports `standard_deadline_seconds: 1000000000.0` and
`safety_cap_seconds: 600.0`. Switch has zero `standard_deadline` terminations.
Its 18 safety-cap terminations are unfinished episodes, not bridge truncations.
The 19 failed checks are the 18 per-episode finish/truncate requirements and the
aggregate finish/truncate accounting requirement. No policy or style artifact
was tuned.

Wall times were 324 seconds for the committed run, 312 seconds for Surge and 554
seconds for Switch. Every run passed the deliberate failure probe with expected
exit code 74.

Commands:

```sh
ROADSTORM_STAGE_DIR="$PWD/work/agents/1eee33a9-7324-4769-97fe-746e33d0cc62/scratch" \
KEEP_SCRATCH=1 tools/learning_eval_lab/run_validation.sh --timeout 1200 \
  --log work/agents/1eee33a9-7324-4769-97fe-746e33d0cc62/committed-lab-final.log
```

Before each style run:

```sh
work/learning-venv/bin/python tools/learning_pilot/prepare_style_policy.py \
  --output work/style-eval-roadstormer_policy.gd
```

Style runs used the main evaluation validator through the style packaging
runner, with the generated ignored overlay and no product edits:

```sh
ROADSTORM_STAGE_DIR="$PWD/work/agents/1eee33a9-7324-4769-97fe-746e33d0cc62/scratch" \
ROADSTORM_STYLE_ACTOR="$PWD/tools/learning_pilot/artifacts/styles/surge/actor.json" \
ROADSTORM_STYLE_CARD="$PWD/tools/learning_pilot/artifacts/styles/surge/model_card.json" \
ROADSTORM_STYLE_POLICY="$PWD/work/style-eval-roadstormer_policy.gd" \
ROADSTORM_STYLE_RESULTS="$PWD/work/agents/1eee33a9-7324-4769-97fe-746e33d0cc62/style-results" \
ROADSTORM_STYLE_NAME=surge tools/learning_pilot/run_style_eval.sh --timeout 1200 \
  --log work/agents/1eee33a9-7324-4769-97fe-746e33d0cc62/surge-lab.log
```

The Switch command was identical with `switch` substituted for `surge` in the
actor, card, result name and log paths.

## Actor and source hashes

| Artifact | SHA-256 |
| --- | --- |
| Committed PPO actor | `17cad2f948fb8ca80e3daa3354cad629b99a37aa1c2a120063ce7379c8bd2199` |
| Committed PPO model card | `e780b206e029ca2a2ff0ef30b9fb759e44239c8288cee8d86cccc21f82073617` |
| Committed PPO tensor checksum | `72327fca0d1d1a067b981b8a06d6a268bb696fa89850877a50d26462da8633be` |
| BC actor | `131ecf06c37fe5d0c7707188b7b15bec250b5aeda3ec4310711d82f04b826278` |
| BC model card | `eb468ba594aade0cfe3682add8c6725f1880115d8091eb00dda1de91c2e0bae2` |
| BC tensor checksum | `67fffd850ec567856b28da470e39b727d8126cd4f53ea955d4ddc351d85b1abe` |
| Surge actor | `9c0c31af1edd1a4fca51c846f761e6688e402dbfe49ee4ebb5ce6ee134fc8f96` |
| Surge model card | `afb34905a2d4885553933ca62fedca1fd13f8e9ea5afdc6463f51d763fefb734` |
| Surge tensor checksum | `2c259ee343dcc708e57f56b65dc69f31e20787140f407f59f46ed6da71d79894` |
| Switch actor | `a33b9b00317c9a918fd0560d48958cc35fe7269af443e738d83e06dbf52f21dc` |
| Switch model card | `0f7702ae0ade492ce49b381a4beb76b097699fc8945b5c592e951f04f6317578` |
| Switch tensor checksum | `8fe9f6089cf129d32e91356ac462544670fff4c2a12e0b3e6a21ae07ca6c24bb` |
| Generated style policy overlay | `9d0b2d96f375fcdccef972e0eb4b55bb3272dd952d9fc99fd0fd8429f9f856cf` |
| Product policy source | `6d400e6d5039e70fe376accb5d1af074af9c8a8ba447d4d41ab9030bf4790328` |
| Overlaid race simulation source | `8153f9e8a46e3a9ec437d0b37c8c1f14a830c728362782f9041f7fa2a18376e2` |

## Result artifacts

All paths below are under
`work/agents/1eee33a9-7324-4769-97fe-746e33d0cc62/`.

| Artifact | SHA-256 |
| --- | --- |
| `committed-summary-final.json` | `0f45c0a8dd9ee13400ac93600dc8c808a3876af8a19f5f3263bb558da617700b` |
| `committed-lab-final.log` | `4e38ae94dd59bad6e4935af6a7a1fa9573a21b7dbc3c2c652d573c870ec7b20f` |
| `style-results/surge-summary.json` | `379a0e35b638a9bf4ef5fcd253cfe751a1ca6b965831e1e590f8fc8d75467f21` |
| `surge-lab.log` | `5ff36280de4b63bf8e677bbb5c4b323103b7946b04dfd17159cc2d7b71db265d` |
| `style-results/switch-summary.json` | `3a9a60a4d204a331b9141a83d0ff7fab11ded2ac84d0f8e61b1f087f5f4c0d54` |
| `switch-lab.log` | `1ce2203ef24fc06f754c3eb87c936df24e671f49e19d26b66e0b14ffcfae19d8` |

The two style summaries are also retained in the repository at
`tools/learning_pilot/artifacts/style-eval/surge-deadline-disabled-summary.json`
and
`tools/learning_pilot/artifacts/style-eval/switch-deadline-disabled-summary.json`
with the same hashes.

## Packaging failure retained separately

An earlier style attempt archived stale source `e810030` and failed before
policy evaluation because a generated overlay also declared
`class_name RoadstormerPolicy`, duplicating the product global class. The
coordinator removed that generated file from source control at `a4edff7`. The
accepted runs above all printed `a4edff7` and had no parse errors.

The preserved failure log is
`packaging-duplicate-class-failure.log`, SHA-256
`febffe50fe13c58333a54219d8903ac97e9fc7ff2e5f94b2ed6eec65e39ad4cb`.
It is packaging-defect evidence only, not a policy result.

## Limitations

- Switch remains incomplete under the retained 600-second safety cap. This
  measurement does not satisfy M4B's 99% completion gate.
- The lab does not measure production finish-deadline DNF rates. A separate
  production-deadline protocol is required for that question.
- No style-quality review, integrated gameplay check or M4B acceptance is
  claimed.
- No Git operation was performed by this worker. Logs and scratch remain in the
  ignored job directory.
