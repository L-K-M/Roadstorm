# M4B v2 training transport and curriculum implementation evidence

Date: 2026-12-03 (UTC). Scope: T2 training-side transport/scheduler only.
No training, optimization, actor generation, evaluation, holdout or Git mutation was performed.
This is implementation evidence, not experiment authorization or M4B acceptance.

## Candidate and ownership

The shared checkout moved during implementation from `11efc1d961c72551f28e9505bb8040fad8e0088a`
to `f6747bcf3c3a92ca0d9670490fe216ab935cd250`; other workers' bridge/presentation
changes remained untouched. Final owned-file SHA-256 values:

| Path | SHA-256 |
| --- | --- |
| `tools/learning_pilot/bridge_transport.gd` | `fb90a12bb3be3a92757bfe8af800e7a4e0dcc76e15b9094e40da6c334a532923` |
| `tools/learning_pilot/bridge_env.py` | `c847b4eaa3e75cbcaf4640369435bb7a0867452344fbd9e5626e3dd2026840c7` |
| `tools/learning_pilot/style_env.py` | `b7ae845f0c7427fac2d2e86555f193aaa035028e3392584a807233696ba23d7d` |
| `tools/learning_pilot/curriculum.py` | `1565859a5fdcfdec965c052e32a5aa1987102272fa56bcb7091345278f454898` |
| `tools/learning_pilot/ppo_pilot.py` | `0531c8d8a08b13a4a7b1ead8fbb6c7ddc497f10c63f6d7060c4034d5bdc8eff0` |
| `tools/learning_pilot/test_curriculum.py` | `cabe033be58acce28bea191081dd182f715905929577610856944cc0500b4a62` |

Concurrent dependencies observed for the live isolated source copy:

| Path | SHA-256 |
| --- | --- |
| `src/learning/race_training_bridge.gd` | `c77406159582f109b03d6da0044b227c48e7d4536cadb0c493296c31b9e5caf8` |
| `src/learning/roadstormer_intent.gd` | `7857f1c10404a834a979ea554b958f646ab4a88b54d63d92b714efc019718b17` |
| `tools/learning_eval_lab/learning_eval_lab.gd` | `3d4478973c26a72667f3fff8657d00a8bdfb911e4c56a3f5bba552174e54469f` |

Engine: `4.7.2.stable.official.ed1daf0bf`. Python environment:
`work/learning-venv/bin/python`, Gymnasium `0.29.1`.

## Implemented

- `hello` advertises raw and intent modes plus `roadstorm.intent_action.v2`.
  Reset records mode/style/one-hot. Raw `step` and intent `step_intent` refuse
  mixed-mode use. The intent branch contains one `bridge.step_intent` call and
  no pre-decode, fallback, or second execution.
- `ActionMode` defaults to raw for historical callers. Intent reset requires an
  exact `[1,0]`/`[0,1]` style. Python validates revision, telemetry shape,
  finite/range-correct executed command, final-command agreement, reward and
  tick budget. Proposal/corrected/final data is exposed in `info["intent"]`.
  Terminal refusal occurs before transport, so no simulation request is sent.
- `Curriculum` fixes stage from cumulative decisions at reset, uses the exact
  preregistered A/B/C four-record mixtures and D nine-record cycle, and derives
  gap/lateral/station/personality from the specified SHA-256 strings. Styles
  alternate Surge, Surge, Switch, Switch. Full episodes are required; 300 is
  diagnostic only. Boundary-crossing episodes retain their starting stage.
- Transport reset applies and independently reads back simulation personality,
  ego station/lateral, first-opponent signed gap and remaining traffic spacing.
  Requested/realized mismatch aborts. Reset and every step publish exact realized
  style/scenario/station/personality histograms. Stock/upgrade randomization and
  trainable-slot rotation remain deferred.
- `ppo_pilot.py --mode probe` performs eight deterministic 64-decision episodes
  through intent transport with no optimizer update. It requires seed 1811/1812,
  512 total decisions and a 600-second cap. `--mode curriculum` requires 8,192
  decisions/1,200 seconds and full episodes. Legacy fixed-style/raw mode remains
  the default and is explicitly labelled `legacy`.
- `CheckpointValidationCallback` atomically writes 2,048/4,096/6,144/8,192
  snapshots and exposes optional midpoint/final validation callbacks. The actual
  validation evaluator is intentionally not supplied or invoked here.

## Commands and results

All commands ran from the repository root. Logs are under
`work/agents/b0bae917-97c3-43e9-b61e-71387a0d6b8f/`.

```sh
work/learning-venv/bin/python -m unittest discover -s tools/learning_pilot -p test_curriculum.py
# 9 tests, OK (81.757 s)

work/learning-venv/bin/python -m unittest discover -s tools/learning_pilot -p test_styles.py
# 7 tests, OK, 1 skipped (0.821 s)

work/learning-venv/bin/python -m unittest discover -s tools/learning_pilot -p test_intent_decode.py
# 6 tests, OK (1.841 s)

PYTHONPATH=tools/learning_pilot work/learning-venv/bin/python -m unittest \
  test_ppo.PpoTests.test_short_deliberate_guard_truncates_with_actual_terminal_observation \
  test_ppo.PpoTests.test_default_full_finish_exceeds_old_hundred_decision_horizon \
  test_ppo.PpoTests.test_transfer_preserves_actor_and_fresh_critic_optimizer \
  test_ppo.PpoTests.test_transfer_rejects_shape_and_checksum_corruption \
  test_ppo.PpoTests.test_export_deterministic_mean_matches_numpy
# 5 tests, OK (0.336 s); the deliberate PPO optimization test was not run

git diff --check -- tools/learning_pilot/bridge_transport.gd \
  tools/learning_pilot/bridge_env.py tools/learning_pilot/style_env.py \
  tools/learning_pilot/curriculum.py tools/learning_pilot/ppo_pilot.py \
  tools/learning_pilot/test_curriculum.py
# clean
```

Live checks used an isolated `PreparedProject` source copy (the coordinator
engine lock was occupied by another worker), then directly instantiated
`RaceBridgeEnv` against that copy. The transport source was copied byte-for-byte
from the owned file. Gym checker:

```sh
PYTHONPATH=tools/learning_pilot work/learning-venv/bin/python - <<'PY'
from pathlib import Path
from bridge_env import RaceBridgeEnv
from gymnasium.utils.env_checker import check_env
p = Path('work/agents/b0bae917-97c3-43e9-b61e-71387a0d6b8f/ppo-bridge-project').resolve()
e = RaceBridgeEnv(p, 'godot', seed=1729)
try:
    check_env(e, skip_render_check=True)
    print('GYM_CHECKER_PASS')
finally:
    e.close()
PY
```

Result: `GYM_CHECKER_PASS` on the historical raw path.

A live intent reset/step/reset/step on seed 1101, `slower_lead/rookie`, Surge
returned revision `roadstorm.intent_action.v2`, executed command
`steer=-0.11090855567375, throttle=1.0, brake=0.0, handbrake=0.0`, realized
`gap_m=18.0, lateral_fraction=0.181818181818182, station_m=180.0,
personality=1`, and identical replay state digest
`9e5c202ef85dfeadf284bedd4a1e9866492693637cb9a8bc436b1cbc415bac02`.

Four live curriculum resets on seed 1811, each followed by one intent decision,
realized:

| Episode | Stage | Family/difficulty | Personality ID | Gap m | Lateral | Station m | Style |
| --- | --- | --- | ---: | ---: | ---: | ---: | --- |
| 0 | A | slower_lead/rookie | 0 | 35 | +0.6 | 360 | Surge |
| 1 | A | slower_lead/rookie | 1 | 21 | 0.0 | 580 | Surge |
| 2 | A | faster_pursuer/rookie | 2 | 32 | -0.6 | 800 | Switch |
| 3 | A | slower_lead/racer | 2 | 25 | +0.6 | 800 | Switch |

After each reset the cumulative style histogram was respectively
`{surge:1}`, `{surge:2}`, `{surge:2,switch:1}`, `{surge:2,switch:2}`.
The last decision event recorded episode 3, decision 1, cumulative decisions 4,
not terminated and not truncated.

## Limitations and remaining gates

- The inspected bridge still reported `ai_shared_v1` / `ai_shared_v1_norm` /
  `roadstorm.reward.m4b2_spike.v1`; T1's final v2 schema/reward handoff must be
  rerun against these tests. Python accepts only the historical or preregistered
  v2 reward revision, but no v2 bridge result is claimed here.
- One decode is enforced by the single transport call and fake transport request
  assertion; no independent engine-side decode counter was added. The existing
  intent parity suite must remain the decoder-reference proof.
- Full participant-finish termination, benchmark timeout behavior and a complete
  512-decision live probe were not run. Unit fixtures cover terminal observation
  preservation, terminal atomicity, probe no-optimization and callback behavior.
- The 684-check bridge suite, protocol checks, inference/evaluation regressions,
  real-actor parity, validation matrices and holdout were not run in this slice.
- No review rounds, PR, CI run, optimization, actor generation or launch record
  exist. Shared-main changes remain for the coordinator to integrate/review.

## Coordinator integration corrections

The coordinator found that the first worker draft still constructed the v1
bridge for curriculum episodes. Transport now owns separate raw and v2 bridge
instances, advertises both contracts, selects the v2 instance only for intent
mode, and restores the prior active bridge if reset fails. Python validates the
v2 layout, normalization, reward revision, legal corridor and exact style
one-hot instead of overwriting style features. Swapped one-hots are refused.

Argument validation now completes before `BridgeProcess` starts. A regression
mocks the process constructor and proves invalid mode, style, nonfinite style
input and episode-guard configurations launch no engine. This removed the
root-level request spool and `.learning-home/` debris produced by the earlier
constructor order. Failed curriculum resets also roll back their requested
recipe so unrealized episodes never enter realized histograms.

The corrected live v2 path passed Gymnasium checking and deterministic
reset/step replay with identical state digest
`a0c588304d7ace81ace3c1bb8bce58623705dafce139defcc2093d3377be183b`.
Four curriculum resets all reported `ai_shared_v2` and realized an exact
2 Surge / 2 Switch histogram. A swapped Surge/`[0,1]` reset was refused.
The final no-engine curriculum suite has 10 tests and runs in under one second
after the process-launch fix.
