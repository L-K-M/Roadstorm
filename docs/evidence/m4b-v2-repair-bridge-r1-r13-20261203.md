# M4B v2 repair: bridge and transport (R1, R4, R8, R10 parts)

- Date: 2026-12-03 (UTC). Worker key `bridge-transport`, Claude Opus 5.5
  (`claude-opus-5-5`), one of three disjoint repair workers.
- Base: shared `main` checkout at `3e3061f`, consolidated findings in
  [`m4b-v2-recheck-decision-20261203.md`](m4b-v2-recheck-decision-20261203.md).
- Authority: [`m4b-experiment-plan-v2-20261203.md`](m4b-experiment-plan-v2-20261203.md).
  No gate, seed or cap changed.
- Not run: PPO optimization, the 512-decision probe, any validation or
  holdout matrix, and any holdout seed 9907-10869. No Git state was changed.
- Scratch and logs: `work/agents/m4b-repair-r1-r13/bridge-transport/`.

## Owned files and hashes after repair

| File | SHA-256 |
| --- | --- |
| `src/learning/race_training_bridge.gd` | `0e3b3d40bd59badc7064f7560bd9c624e31cb43be916277b51e5fce099383fd2` |
| `tools/learning_pilot/bridge_transport.gd` | `7a8bf0f00d355aa4699732705c3ed7cfd457d4a4d1cc8fa4964a2e2db886cfda` |
| `tools/learning_pilot/bridge_env.py` | `d5126be5812d3f7b1be1ffece81d1296d57fa3505743ce1a538b5d2d926d92e3` |
| `tools/learning_bridge_lab/validate_m4b_v2.gd` | `b960396a15191b51d93b5c0e6d946cd50c399e9ec5a4a17a75d014968968643a` |
| `tools/learning_bridge_lab/README.md` | `e59f56b975d0dbde42e431044e06c40be0c32c0c5a9014c42875bcfc738a1edc` |
| `tools/learning_pilot/test_bridge_contract.py` (new) | `e57e3e1a37e96f2a41bed2219eeaab5188961a8bbcb33115bb73d0d99fa1b5e0` |

## R1: the real reset refused on both styles

Reproduced before any edit, at `3e3061f` with pinned Godot
`4.7.2.stable.official.ed1daf0bf` (`repro-r1-before.log`). The real
`RaceBridgeEnv` on Surge and on Switch, and `CurriculumTrainingEnv` on 1811
and on 1812, each raised
`BridgeError: bridge observation.style_inputs mismatch` at the first reset.
The nested observation had no `style_inputs`, which `pilot.validate_observation`
requires for `ai_shared_v2`, and the step observation lacked it as well.

Repair: `RaceTrainingBridge.observation()` adds `style_inputs` to every v2
observation, copied from feature slots 60/61. Reset and step therefore share
one schema. v1 observations are unchanged.

## R4: no-progress window

The bridge paid the running window total on every stalled decision
(-0.02, -0.04, ... -0.20, -0.20, ...). It also charged `-0.02 * n` on stalls
above 2 m/s. Control 4 asserted that behavior.

Repair (plan section 7): a qualifying decision ends below 2 m/s with under
0.5 m of valid forward progress, outside the 12-tick post-recovery grace. It
pays exactly -0.02 while fewer than ten decisions have been charged in the
current window, then zero, so a window totals at most -0.20. The window closes
only on a decision with at least 0.5 m of valid progress, on reset, or on
termination; the terminating decision is charged under the ordinary rule
first. Grace decisions and stalls above 2 m/s neither charge nor close the
window. The rule uses named constants (`NO_PROGRESS_*`).

Control 4 in `validate_m4b_v2.gd` now asserts every per-decision value and the
summed emitted reward:

- Synthetic `reward_for_v2` decisions: ten charges of exactly -0.02, then zero,
  for a sum of -0.20. A 0.3 m crawl qualifies; a stall at 20 m/s neither
  charges nor closes the window; 0.6 m of progress closes it, and the next
  qualifying decision opens a new window. With three charges active, grace
  at 8 and 11 ticks pays zero and keeps the window; at 12 ticks the charge is
  -0.02, not -0.08. A window that spans grace still caps at -0.20. Progress
  during grace closes the window, and reset clears it.
- Real `bridge.step()` decisions: the ego coasts from rest for 45 decisions,
  through a stuck recovery and a post-recovery crawl at 1.99 m/s. It emits
  ten consecutive -0.02 charges, then only zeros, and no window ever exceeds
  ten. The no-progress sum is -0.20, there is exactly one -5 recovery, and
  every emitted reward equals its component sum. Throttle then closes the
  window and the next stop opens one at -0.02. On a second bridge, grace with
  an active three-charge window pays zero and the next charge is -0.02.
  Termination at a 60-tick cap charges the ending decision and closes the
  window.

Negative control: the new validator run against the old reward logic (old
bridge plus the two new constants only) fails 43 of 150 checks, including
every per-decision, summed, grace and termination assertion
(`dev-v2-oldbridge.log`).

## R8 bridge and transport parts

- **Off-line placement.** For `off_line_recovery`, `bridge_transport.gd` no
  longer overwrites the arranged off-line ego with an in-corridor fraction.
  The ego is placed exactly 0.8 m beyond the legal corridor edge
  (`(width - 1.8)/2 - 0.5`) at the recipe station. The default is the
  positive side, as in the committed lab arrangement; a signed recipe
  `off_corridor_edge_m` of magnitude 0.8 selects the side. Any other
  magnitude is refused as `recipe_off_corridor_edge_invalid`. After placement
  the transport asserts the realized placement for every intent reset. An
  in-corridor ego for this family, an edge distance other than 0.8 m, the
  wrong side, an out-of-corridor ego for the other families, or a fraction
  mismatch all refuse with `realized_placement_mismatch`, and leave no
  steppable episode. `bridge_env.py` checks the same placement again.
- **Scenario seed (interface I5).** `bridge_env.py` requires
  `recipe["scenario_seed"]` in {1101, 1707, 5505} and sends it as the reset
  seed, never the PPO seed. A missing seed, 1811, 1812, the validation seed
  1808 and the holdout seed 9907 are each refused before any request is sent.
  The transport refuses a recipe whose `scenario_seed`, family or difficulty
  disagrees with the request.
- **Unique `episode_id`.** The v2 id is
  `<training_id>:<seed>:<difficulty>:<reset_generation>`. Every reset in one
  bridge lifetime, and therefore in one transport run, is distinct.
  `bridge_env.py` refuses a repeated id within one env, and refuses reward
  details or recovery rows that carry a different episode's id.

## R10 transport part: interface I4

Every v2 reset and step response now carries `reward_details` with the
revision `roadstorm.reward.m4b3_conditioned.v1`, all eleven preregistered
components, `unavailable` and `episode_id`. Reset details are all zero.
`bridge_env.validate_intent_reward` refuses all of the following:

- a revision mismatch at the response root or in the details;
- an unknown, missing, non-numeric or nonfinite component;
- a nonzero unavailable channel or a wrong unavailable list;
- a component sum or reported total more than 1e-6 from the scalar reward;
- a recovery component that is not a nonpositive multiple of -5;
- a missing `episode_id`.

Pinned Godot serializes NaN as `null` and infinity as `1e99999`, so the
nonfinite cases reach Python as `None` and `inf`.

## Real-bridge Python tests (`test_bridge_contract.py`)

All eleven tests drive the production `RaceBridgeEnv` and `BridgeProcess`
against the real transport and bridge in a `PreparedProject` stage:

- reset plus three steps on both one-hots;
- `CurriculumTrainingEnv` resets and steps on run seeds 1811 and 1812, for
  four episodes each (Surge, Surge, Switch, Switch) on training scenario seeds;
- the realized off-line placement on both sides, with feature 4 at the clip;
- refusal of a wrong edge magnitude;
- in-corridor fractions;
- scenario-seed forwarding and refusal;
- episode-id uniqueness and binding.

The I4 refusals use a staged-only overlay. The staged transport is renamed,
and a subclass runs the production handler unchanged before corrupting one
field. The tests cover unexpected, missing, `inf` and NaN components, a sum
mismatch, a wrong revision, a nonzero unavailable channel and a foreign
episode at step. They cover unexpected, missing and `inf` components and a
wrong revision at reset, plus a repeated episode id. A no-fault run through
the same overlay passes.

Negative controls (`neg-head/`, HEAD export plus the current curriculum):

- With HEAD's bridge, transport and env, every test fails, mostly at the R1
  reset.
- With only the R1 observation fix applied to HEAD, all 13 contract refusals
  fail with `BridgeError not raised`. The placement and identity tests error
  on the missing realized fields and episode ids.

## Digest and replay

Episode identity is part of the v2 digest, so a second same-seed episode in
the same run now has a distinct digest. The replay check compares two
identically built fresh bridges and passes. Cross-instance digest consumers
were rerun on HEAD plus these files:

- `validate_m4b_v2_inference.gd` passed 50,169 checks, including the
  real-actor row against a separately built single-decode bridge. It used the
  existing synthetic fixtures in `work/agents/52bc1a36-.../`.
- `validate_matched_window_lab.gd` passed its 26 self-checks. The private
  Classic prefix replay at seed 31337 reported
  `fork_state_digest_equal: true` and equal opportunity and replay digests.

`ppo_pilot.py --check-only` replays only on the legacy raw path, whose v1
digest has no episode id.

## Commands and results

All commands ran from the repository root, using the venv
`work/learning-venv/bin/python` and Godot under the coordinator lock.

1. R1 repro before edits:
   `PYTHONPATH=tools/learning_pilot work/learning-venv/bin/python work/agents/m4b-repair-r1-r13/bridge-transport/scripts/repro_r1.py <dir>`.
   Result: all four paths refused (`repro-r1-before.log`).
2. `tools/learning_bridge_lab/run_validation.sh --project <HEAD export + owned files> --steps 100 --stage-dir .../lab-stage-head --log .../bridge-lab-100-mine-on-head.log`.
   Result: **PASS**. 684 historical checks, 152 v2 checks, 26 protocol checks
   (100 benchmark steps), and the deliberate probe exited 73 as expected.
3. `tools/learning_bridge_lab/run_validation.sh --steps 100 --stage-dir .../lab-stage --log .../bridge-lab-100.log`
   on the live shared checkout. Result: FAIL with one check, described under
   "Open items". 684, 26 and the probe passed; v2 had 151 of 152.
4. `PYTHONPATH=tools/learning_pilot work/learning-venv/bin/python -m unittest test_bridge_contract -v`
   on the live checkout: 11 tests OK (`test_bridge_contract.log`).
5. On the live checkout with the other workers' current files: `test_ppo`
   (6), `test_training_callbacks` and `test_training_orchestration` passed.
   `test_pilot` (8), `test_styles` (7, 1 skipped), `test_style_tactics` (5)
   and `test_intent_decode` (6) passed earlier in the run. A `test_curriculum`
   run timed out after 600 s waiting on the coordinator lock, which another
   worker's suite held. It was not retried.
6. Isolation on HEAD plus only these files: the one committed-test difference
   was two `test_curriculum` fakes refused with
   `step reward details missing`. The I4 contract requires that refusal; the
   fakes must emit full v2 details.
7. `git diff --check` on the owned paths: clean.

## Interfaces other workers depend on

- Reset response (intent mode) adds `episode_id`, `reward` (0.0) and
  `reward_details`.
- `realized_recipe` fields:
  - `seed` and `scenario_seed`: both the simulation reset seed.
  - `family`, `difficulty`, `personality` (int id), `style`, `style_inputs`,
    `gap_m`, `station_m`.
  - `lateral_fraction`: the realized ego lateral over the legal half-width,
    above 1 in magnitude for off-line rows.
  - `placement`: `corridor_fraction` or `off_corridor_edge`.
  - `off_corridor_edge_m`: signed, or `null` for in-corridor rows.
  - `legal_half_width_m` and `ego_lateral_m`.
- Recipe inputs: `scenario_seed` is required in intent mode. An optional
  signed `off_corridor_edge_m` (magnitude 0.8, `off_line_recovery` only)
  selects the side. The curriculum worker's current `curriculum.py` already
  sends `off_corridor_edge_m: 0.8` and checks that field for off-line rows; a
  real reset into the first stage-B off-line episode succeeded
  (`probe-offline-curriculum.log`).
- `info["episode_id"]` on reset and step. Recovery rows, reward details and
  info share one id per episode.
- `bridge_env.validate_intent_reward(response, at_reset=False)` is the single
  I4 validator. `INTENT_REWARD_COMPONENTS` and `TRAINING_SCENARIO_SEEDS` are
  module constants.
- `RaceTrainingBridge.reset_reward_details()` and the `NO_PROGRESS_*` and
  `REWARD_UNAVAILABLE_V2` constants are public.

## Open items

- **Concurrent race-simulation change.** The live checkout contains other
  sessions' uncommitted edits to `src/race/race_simulation.gd` and
  `src/simulation/arcade_motor.gd`. With them, the fixture grid start is at
  station -6.5 m, so a recovery injected at the grid has `route_bin` -1 and
  the unchanged check "recovery row records tick and route position" fails.
  HEAD's own bridge and validator fail the same check on those sources
  (`dev-v2-head-on-current-src.log`). The cause is outside this ownership.
  M4B training and evaluation re-place the ego at 140-800 m, but
  `bridge_env.py` would refuse a negative route bin if such a recovery ever
  reached training.
- The probe, training, matrices and holdout remain unverified here. The
  repairs to the other findings belong to the other two workers.
