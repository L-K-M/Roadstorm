# Learned style pilot evidence (2026-12-02)

Bounded M4B.5 implementation evidence. Two fixed-style PPO actors were trained
through the committed headless `RaceTrainingBridge` and exported in
`roadstorm.learning_pilot.actor.ppo.v1`. Both were evaluated on all 81 committed
held-out episodes with the committed `tools/learning_eval_lab`, alongside its
Classic and BC controls. This is not M4B acceptance, integrated-runtime proof, or
evidence that either actor implements a desirable racing style.

Frozen source commit: `1f59aa11e861b2083425b1c5f4f5106be6d9b919`.
Engine: `4.7.2.stable.official.ed1daf0bf`. Bridge reward revision:
`roadstorm.reward.m4b2_spike.v1`. Observation layout: `ai_shared_v1`.
The unchanged committed lab passed its all-seed matrix and deliberate failure
probe before the style runs: 8/8 cases, 2,427/2,427 checks, probe rc 74.

## Style definitions

`tools/learning_pilot/styles.json` (SHA-256
`84dbec40eb69d6961a41912a2d6823a6611be53c257b9c06287068c3ac186325`) fixes
observation indices 60 and 61 for every decision in a run. The input names are
`pressure_commitment` and `patience_cutback`.

| Style | Inputs 60,61 | Progress | Clean pass | Proximity contact | Off-road decision | Recovery | Valid finish |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Surge | 1, 0 | 1.0 | 1.0 | 0 | 1.0 | 1.0 | 1.0 |
| Switch | 0, 1 | 0.5 | 0.25 | 0 | 2.0 | 1.0 | 1.0 |

All 64 bridge features have weight 1.0; there is no learned normalization or
feature masking. Surge keeps the committed clean-pass reward and fixes the
pressure input. Switch reduces progress/pass emphasis, strengthens the committed
off-road penalty and fixes the patience input. The unavailable
`proximity_contact` component is explicitly weighted zero rather than inventing
a contact signal. Neither configuration rewards pressure duration, so the style
labels describe intent and conditioning, not a proven tactical outcome.

Training initializes both actors from the committed scaled-corpus BC actor
`131ecf06c37fe5d0c7707188b7b15bec250b5aeda3ec4310711d82f04b826278`, corpus
SHA-256 `2e11d99b17b0d26b05efa67d11f315304ebb5047385293e464bf3fea92381497`
(24,300 transitions). The BC summary SHA-256 is
`55a9ee026895540642212cf6233493b9398502971152f7d8532d8dbba3ba4d68`.
Critic and Adam state start fresh. Training rotates the nine committed train
scenario groups (seeds 1101, 1707 and 5505; all three families), never validation
or evaluation seeds. Each reset reuses the evaluation lab's exact traffic
arrangement. The bridge uses its normal race-level termination and the wrapper's
100-decision time limit. The fixed style is applied before PPO sees each
observation.

## Exact commands

Run from the checkout. The existing isolated CPython 3.11.18 environment and
locked dependencies were reused.

```sh
work/learning-venv/bin/python tools/learning_pilot/test_ppo.py
work/learning-venv/bin/python tools/learning_pilot/test_pilot.py
work/learning-venv/bin/python tools/learning_pilot/ppo_pilot.py \
  --style surge --check-only --work work/style-check
work/learning-venv/bin/python tools/learning_pilot/ppo_pilot.py \
  --style surge --seed 1729 --steps 4096 --wall-cap-seconds 600 \
  --output tools/learning_pilot/artifacts/styles/surge --work work/style-surge
work/learning-venv/bin/python tools/learning_pilot/ppo_pilot.py \
  --style switch --seed 1730 --steps 4096 --wall-cap-seconds 600 \
  --output tools/learning_pilot/artifacts/styles/switch --work work/style-switch
tools/learning_eval_lab/run_validation.sh --timeout 1200 \
  --log tools/learning_pilot/artifacts/style-eval/committed-lab.log
work/learning-venv/bin/python tools/learning_pilot/prepare_style_policy.py \
  --style surge --output work/style-surge-roadstormer_policy.gd
work/learning-venv/bin/python tools/learning_pilot/prepare_style_policy.py \
  --style switch --output work/style-switch-roadstormer_policy.gd
```

For each style, the owned runner overlays that actor/card at the lab's PPO path,
plus the generated evaluation-only policy seam for the same named style. The seam
runs the committed observation validator first, requires the PPO card schema,
matching style, exact finite one-hot inputs and actual staged actor SHA-256,
then replaces only features 60/61 before inference. The generator refuses outputs outside ignored `work/`,
preventing the seam's global class from being committed beside the product
class. Product code and the lab are not modified.

```sh
ROADSTORM_STYLE_NAME=surge \
ROADSTORM_STYLE_ACTOR=$PWD/tools/learning_pilot/artifacts/styles/surge/actor.json \
ROADSTORM_STYLE_CARD=$PWD/tools/learning_pilot/artifacts/styles/surge/model_card.json \
ROADSTORM_STYLE_POLICY=$PWD/work/style-surge-roadstormer_policy.gd \
ROADSTORM_STYLE_RESULTS=$PWD/tools/learning_pilot/artifacts/style-eval \
tools/learning_pilot/run_style_eval.sh --timeout 1200 \
  --log tools/learning_pilot/artifacts/style-eval/surge.log
# Same command with switch actor/card/policy paths and switch.log for Switch.
ROADSTORM_STYLE_NAME=all \
ROADSTORM_STYLE_RESULTS=$PWD/tools/learning_pilot/artifacts/style-eval \
tools/learning_pilot/run_style_tactics.sh --timeout 1200 \
  --log tools/learning_pilot/artifacts/style-eval/tactics.log
work/learning-venv/bin/python tools/learning_pilot/test_styles.py
```

The style-lab runs each passed 8/8 cases and 2,427/2,427 checks, with zero failed
checks and expected probe rc 74. The generated policy SHA-256 is
`9d0b2d96f375fcdccef972e0eb4b55bb3272dd952d9fc99fd0fd8429f9f856cf`;
its unchanged product source SHA-256 is
`6d400e6d5039e70fe376accb5d1af074af9c8a8ba447d4d41ab9030bf4790328`.
That historical hash predates the strict overlay repair below; regenerated
seams have different hashes.

## Training cost and artifacts

Both runs used 128-decision rollouts, batch 64, four epochs, Adam learning rate
0.0003, gamma 0.99, GAE lambda 0.95, clip 0.2, entropy coefficient 0, value
coefficient 0.5, gradient norm 0.5, float32 CPU and one torch thread. All 4,096
decisions were optimized in 32 completed rollouts and 40 completed episodes.
No wall cap was hit.

| Style | Seed | Steps | Cumulative weighted reward | Training wall (s) | Total wall (s) | Export max abs error |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Surge | 1729 | 4,096 | 1744.619365088176 | 92.84140533400932 | 100.86154395801714 | 4.0084123611450195e-06 |
| Switch | 1730 | 4,096 | 2343.5862295464613 | 88.08881150005618 | 98.43744979199255 | 3.0994415283203125e-06 |

These rewards are not comparable style scores: the runs use different seeds and
different reward weights. Full rollout rewards and episode returns are in each
`summary.json`. Export parity covers 10,000 seeded observations per actor, not
GDScript execution parity.

| Artifact | SHA-256 |
| --- | --- |
| Surge `actor.json` | `9c0c31af1edd1a4fca51c846f761e6688e402dbfe49ee4ebb5ce6ee134fc8f96` |
| Surge tensor checksum | `2c259ee343dcc708e57f56b65dc69f31e20787140f407f59f46ed6da71d79894` |
| Surge `model_card.json` | `afb34905a2d4885553933ca62fedca1fd13f8e9ea5afdc6463f51d763fefb734` |
| Surge `summary.json` | `7208f0595932a90a605f63de67810dbbebcd86f40f44a659e82da770ef15eb9b` |
| Switch `actor.json` | `a33b9b00317c9a918fd0560d48958cc35fe7269af443e738d83e06dbf52f21dc` |
| Switch tensor checksum | `8fe9f6089cf129d32e91356ac462544670fff4c2a12e0b3e6a21ae07ca6c24bb` |
| Switch `model_card.json` | `0f7702ae0ade492ce49b381a4beb76b097699fc8945b5c592e951f04f6317578` |
| Switch `summary.json` | `79cd38c4986f3de6e344436a1a443ad98d11a5f50489276689e163f068b3f044` |

## Held-out lab comparison

Held-out corpus SHA-256:
`9b87baafff6b074be33e87fd890cc452a0fc757c52c547d20a57381612caa4b1`.
Every policy finished 81/81 episodes, with zero errors, refusals, truncations and
route-local proximity ticks. Values below are means over all 81 episodes. The
lab's `ppo` row is replaced by the named style actor in each style run.

| Lab policy label | Finished | Mean decisions | Mean consumed seconds | Mean speed (m/s) | Mean top-speed fraction | Route-local proximity ticks |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Classic | 81/81 | 110.852 | 22.170 | 39.6640 | 0.793281 | 0 |
| Surge (`ppo`) | 81/81 | 125.370 | 25.074 | 35.6583 | 0.713166 | 0 |
| Switch (`ppo`) | 81/81 | 228.407 | 45.681 | 23.5159 | 0.470317 | 0 |

Surge was slower than Classic in this run. Switch was substantially slower and
took about twice as many decisions. These measurements do not show useful
pressure or patient-cutback behavior. Zero proximity is the lab's
`route_local_proximity_only_not_jolt_collision_count` result, not proof of zero
physical contact.

## Supplemental tactical instrumentation

The unchanged lab does not emit pass attempts or commitment counters.
`style_tactics.gd` reuses its held-out loader, scenario construction, Classic
planner and episode guard, adding explicitly defined counters. It evaluates all
81 episodes for Classic, Surge and Switch (243 rows, zero failures). Definitions
are stored in `all-summary.json`: a realized pass is an ego-minus-opponent signed
gap crossing from nonpositive to positive; an attempt requires an opponent 0-25 m
ahead, lateral separation at most 2.5 m and at least 0.15 steering toward it; a
commit decision has `|steer| >= 0.35` and `throttle >= 0.7`; a commit run is at
least three consecutive commit decisions; pressure is tick-sampled time with an
opponent 0-25 m ahead; a cutback command is a steering-sign reversal with an
opponent within 25 m.

| Policy | Realized passes/episode | Pass attempts/episode | Commit decisions/episode | Commit runs/episode | Cutback commands/episode | Pressure seconds/episode | Proximity ticks/episode |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Classic | 4.6667 | 0.0000 | 55.5556 | 0.1852 | 0.0000 | 0.0000 | 0.0000 |
| Surge | 4.6667 | 0.0000 | 59.8148 | 0.3704 | 0.0000 | 0.0000 | 0.0000 |
| Switch | 4.6667 | 0.2222 | 142.7407 | 7.2963 | 0.0000 | 0.0000 | 0.0000 |

The readable difference is limited: Surge has more commit runs than Classic,
while Switch has more commit decisions/runs and 18 total pass attempts but no
additional realized passes. This is the opposite of a demonstrated patient
cutback. All three have zero measured pressure duration, cutback commands and
proximity. Realized-pass totals are identical (378 each), so the metric does not
establish a passing advantage. The arranged lead in `slower_lead` is reset by the
committed simulation on its first tick in the inspected seed-2202 case; traffic
often is not ahead long enough to create a pressure interval. No tactical quality
claim is supported.

Supplemental and lab runs are separate Godot processes. Dictionary iteration and
integrated-opponent behavior can change initial opponent reset ordering, so
minor aggregate differences between processes are expected even with the same
seed. The lab's within-process deterministic repeat passed. Cross-process
bitwise equality is not claimed.

### Subsequent diagnosis invalidates the tactical baseline

A separate pinned-engine diagnosis after this pilot found that the zero-pressure
result was caused by corrupted scenario state, not by three policies independently
avoiding interaction. `LearningEvalLab._arrange_traffic()` moved traffic without
advancing its gate cursor. For example, the seed-2202 lead started at 198 m while
still pointing at the 100 m gate, so RaceRules reset it to 99 m on tick one.
Seven apparent passes in each slower-lead/off-line row were those reset teleports.

The supplemental runner also loaded the style actors without applying their
model-card one-hot inputs, so it inferred both with Classic's `[0,0]` style. The
main style lab's generated overlay applied the inputs correctly; the supplemental
tactical comparison did not. Its style-specific rows are therefore invalid as
style evidence, independently of the fixture defect.

The diagnosis also found an independent simulation defect: recovery moved the
runtime car backward without committing recovered participant progress, allowing
a genuine missed gate to reset every tick. Private repaired probes eliminated the
first-tick traffic reset and produced nonzero pressure and proximity. Those
probes are diagnostic, not final evaluation evidence. The tables above are
retained as the failed baseline that motivated the repair; they must not be used
to rank style quality. Corrected fixture, recovery and per-tick pass metrics
require a fresh evaluation before any M4B acceptance claim.

The corrected instrumentation and held-out re-run are recorded in
[`learning-tactics-metrics-20261202.md`](learning-tactics-metrics-20261202.md).
They use per-tick passes, exclude recovery/wrap discontinuities, separate
forward and defensive pressure, and apply the correct style one-hot inputs.
Classic and Surge each finish 81/81 episodes; Switch finishes 63/81. All 18
Switch non-finishes terminate as `standard_deadline`. The evaluator had left
production deadlines enabled despite M4B's deadline-disabled completion gate,
so that run is a misconfigured baseline pending the deadline repair. These
corrected metrics supersede the supplemental tables above but do not establish
desirable style behavior or M4B acceptance.

The deadline-disabled main-lab rerun still leaves Switch at 63/81. The remaining
18 episodes now terminate at the 600-second safety cap, with zero refusals,
zero errors and a mean 25.33 recoveries per episode. Surge finishes 81/81. This
is a genuine bounded-pilot failure for Switch, not a deadline-configuration
artifact. No further training run was launched: the next M4B decision requires
a revised observation/reward/curriculum proposal and review within the pilot
compute cap. The current Switch artifact is retained as failed evidence and is
not an acceptable learned rival.
Final deadline-disabled summaries are retained at
`tools/learning_pilot/artifacts/style-eval/surge-deadline-disabled-summary.json`
and
`tools/learning_pilot/artifacts/style-eval/switch-deadline-disabled-summary.json`.

Supplemental summary SHA-256:
`46f7b142d6478aeea068a73f99090c020743918b5a27aed0952e40f349a5160f`.
Surge lab summary SHA-256:
`77ccf11f0ff00e56d7fc5116261c313ab8dc02a268be5fce127215f852779262`.
Switch lab summary SHA-256:
`cb28d4aeea152ac7395a134ec14dee5f3e2d83bff0b7efb5674805d30dafc39a`.

## Generated-overlay false-PASS repair

The independent checkpoint review reproduced a false PASS by changing the Surge
card to `style:none` and removing its inputs. The generator previously accepted
any dictionary card and silently inferred the original `[0,0]` observation when
the card did not name a style. The repair requires `--style surge|switch` and
embeds that style in the ignored generated policy. On the exact styled PPO path,
the overlay now refuses a non-object/invalid-JSON card, a non-PPO card schema, a
missing or different style, missing/non-array/wrong-length inputs, nonfinite or
non-exact one-hot values, and a malformed or mismatched actor SHA-256 before
calling inference. There is no unconditioned fallback on that path.

`run_style_eval.sh` binds `ROADSTORM_STYLE_NAME=surge|switch` to the generated
marker, rejects the product policy, and checks the staged actor/card schema and
file hash before staging. `ROADSTORM_STYLE_NAME=none` retains the ordinary
product-policy path. Strict card enforcement is scoped to
`res://tools/learning_pilot/artifacts/ppo/actor.json`. The unchanged lab's BC
control at `res://tools/learning_pilot/artifacts/actor.json` is accepted only
with its committed SHA-256
`131ecf06c37fe5d0c7707188b7b15bec250b5aeda3ec4310711d82f04b826278`; it runs
unconditioned and never loads the style card. Any other actor path is refused.

Final focused command, using the pinned engine:

```sh
ROADSTORM_GODOT=/opt/homebrew/bin/godot \
work/learning-venv/bin/python -m unittest discover \
  -s tools/learning_pilot -p 'test_styles.py' -v
```

Result: exit 0, 6/6 tests passed. The isolated GDScript control generated a
Surge overlay and loaded the real actor and a held-out observation. The correct
card reached inference with features 60/61 `[1,0]`. Seven negative controls
(`style:none`, wrong style, wrong one-hot, nonfinite JSON number, missing inputs,
bad schema and actor-hash mismatch) all returned `invalid_style_overlay` with
zero inference features captured. A separate BC positive control succeeded with
a missing style-card path and features `[0,0]`, proving it did not load the card.

One-seed Surge runner command:

```sh
ROADSTORM_STYLE_NAME=surge \
ROADSTORM_STYLE_ACTOR=$PWD/tools/learning_pilot/artifacts/styles/surge/actor.json \
ROADSTORM_STYLE_CARD=$PWD/tools/learning_pilot/artifacts/styles/surge/model_card.json \
ROADSTORM_STYLE_POLICY=$PWD/work/style-surge-roadstormer_policy.gd \
ROADSTORM_STYLE_RESULTS=$PWD/work/style-overlay-repair-results \
tools/learning_pilot/run_style_eval.sh --godot /opt/homebrew/bin/godot \
  --stage-dir work/style-overlay-repair-scratch --timeout 300 --seeds 2202 \
  --log work/style-overlay-positive.log
```

Result: exit 0, runner PASS, 12/12 cases and 8,859/8,859 checks, zero failures,
expected failure-probe rc 74. `evaluate_classic`, `evaluate_ppo`, `evaluate_bc`,
`runtime_ppo_actor` and `runtime_bc_actor` all passed. Repeating with the
reviewer's `style:none` card and no inputs exited 1: 10/12 cases, 8,855 checks,
140 failures, and failure-probe rc 1. Every styled PPO failure was
`invalid_style_overlay: evaluation model card style does not match generated
overlay`; Classic and BC still passed. It printed FAIL, not PASS.

The initial strict-hash attempt also refused the lab's BC control and failed
140 checks. That failed run motivated the exact-path BC scoping above; it is not
counted as a passing result. Job-local logs and extracted summaries are under
`work/agents/2b02c5d4-cd4d-402c-8951-b103db868141/`. No actor was retrained or
changed. The full 81-episode matrices were not rerun after this test-only
overlay repair, and the historical evaluation hashes above still describe the
pre-repair seams. The repair establishes refusal and runner binding, not new
style-quality or M4B evidence.

## Checks and remaining generalization risks

- `test_ppo.py`: 4/4 passed. `test_pilot.py`: 8/8 passed. `test_styles.py`:
  3/3 passed after correcting its expected training-group count from 42 to the
  manifest's nine scenario groups.
- The owned staging runner initially nested `learning_eval_lab` and produced a
  failed style attempt (rc 2); this was fixed by removing the archived directory
  before copying the lab. The final Surge and Switch runs both passed.
- The first tactical instrumentation had a reversed pass-crossing predicate and
  a no-argument filter bug. Both were corrected; the final 243-row run passed.
- Training covers only nine scenario groups at the bridge fixture's default
  traffic configuration, not all 81 difficulty/personality combinations in the
  corpus. One seed per style, 4,096 decisions and no multi-seed variance estimate.
- No Jolt contact/heavy-contact channel, grade, bank, yaw rate or long lane-target
  history. Several observation features remain zero.
- No curriculum randomization, opponent-mix rotation, full-course training,
  integrated two-rival test, fallback/intervention test or runtime GDScript parity.
- The generated evaluation policy overlay is test-only. Product policy code still
  needs an approved style-input seam before runtime use.
- Held-out traffic does not reliably sustain pressure, and the measured policies
  do not demonstrate the requested tactical difference. M4B remains unaccepted.
