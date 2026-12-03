# Reward rules lab (M6.2, J21)

This lab checks `src/progression/reward_rules.gd`, the pure race-credit rules
from `docs/GAME_DESIGN.md`. Nothing in that script reads or writes a profile.
Exactly-once application of a payout belongs to the progression service
(J45), not to this calculator.

```sh
python3 tools/reward_rules_lab/run_validation.py \
  [--timeout 120] [--stage-root DIR] [--lock FILE] [--summary-out FILE] [--keep-scratch]
```

## What the runner does

The runner builds a disposable private Godot stage. It holds:

- `lab_project.godot`, copied in as `project.godot`;
- `reward_rules.gd`;
- the lab scripts.

The engine runs with a private HOME, TMPDIR and XDG directories. Every
default-enabled GDScript warning is raised to an error in that stage, so the
rules must parse warning-free.

The runner then works through these steps:

1. It runs the Python oracle self-check (`reward_oracle.py`). The oracle is an
   independent `Fraction`-based statement of the rules.
2. It reads `PRICE_BY_LEVEL` from `src/data/upgrade_definition.gd` and
   requires a full upgrade to cost 7200.
3. It checks that the engine matches `tools/toolchain/pin/engine.txt`, then
   runs an import.
4. It runs `validate_reward_rules.gd`. That script covers the hard-coded
   design examples, the zero-pay rules, refusals, the style conversion,
   half-up rounding and the economy reference. It also replays all 45,360
   cases of the oracle's grid over mode, outcome, place, laps and style.
5. It runs `failure_probe.gd`, which must exit 3 with `CHECKS_FAILED=1`.
6. It runs five source mutants:
   - flooring instead of half-up rounding;
   - a style cap of 200;
   - DNF paying credits;
   - Local Cup paying credits;
   - laps being ignored.

   For each mutant the validator must exit 1 because a check failed. A parse
   error does not count as caught.

Exit codes: 0 means pass, 1 means a check failed, 2 means a setup or usage
error. A missing source is a setup error. A parse or runtime error leaves the
SceneTree running, so the engine stage hits `--timeout`. The runner reports
that as a failure, never as a pass.

## Rules covered

- A paid result is `round_half_up((800 + bonus + style) * laps / 3)`. The
  place bonus is 400/300/200/100 for 1st to 4th. Style credits are
  `min(100, floor(style_points / 10))`. The total is rounded once.
- Worked examples: 8th place with 50 style pays 850, 283 and 1417 for 3, 1 and
  5 laps. 1st place with 100 style pays 1300. The uniform mean over places 1
  to 8 at 50 style is 975.
- Economy: 7200 / 975 is about 7.38. Base-only (800) needs 9 finishes and the
  maximum (1300) needs 6. The lowest three-lap finish buys a level-1 upgrade.
- Only `QUICK_RACE_SOLO` and `CAREER_SOLO` pay. Quick Race accepts 1, 3 or 5
  laps and Career accepts 3. DNF, abandon and withdrawal pay 0 with code
  `not-finished`. Multiplayer exhibition, Local Cup, Practice, Time Attack
  and Arcade Rush pay 0 with code `non-reward-mode`.
- Malformed input is refused with `ok == false` and a code: `invalid-mode`,
  `invalid-outcome`, `invalid-laps`, `invalid-place` or
  `invalid-style-points`. A refusal is never a zero payout.

## Limits

These are rule-level checks only. They do not cover profile persistence,
transactions, the UI or measured credits per minute (M6.6/M8.1). Style points
are converted with float division. A caller accruing points in fractional
ticks should keep exact units, so that a value just below a multiple of 10
does not floor one credit lower. The lab is not wired into `tools/ci/ci.sh`
test discovery.
