# M4B v2 prerequisite 2: repaired-bridge re-baseline of v1 Surge and Switch

Date: 2026-12-03 UTC. Plan: `docs/evidence/m4b-experiment-plan-v2-20261203.md`,
section 3 prerequisite 2 and the section 14 cap (162 rows, 10 minutes).

This is evaluation only. No training, optimization, actor generation, real
holdout scenario (9907-10869), 512-decision probe or Git mutation was run. It
does not claim M4B acceptance, style quality or gameplay readiness.

## Protocol

- Source: committed `d508477445e5dca888609f1f0116fb7f9c52d987` from
  `git archive` (archive SHA-256
  `83f35eae0193d4a5b6c19a9cfbfa4e9449da1478f4f34872a49a42aab0a9d74a`). Only
  `tools/learning_eval_lab/` is overlaid from the working tree. The bridge,
  simulation and actors are committed bytes, not other workers' uncommitted
  edits: bridge `8810afd0430ff4bad55aaa2101dbf21ecbb09b6480d77cb255e9f4e9d2d33cba`,
  simulation `8153f9e8a46e3a9ec437d0b37c8c1f14a830c728362782f9041f7fa2a18376e2`.
- Engine `4.7.2.stable.official.ed1daf0bf`, headless, `--fixed-fps 60`,
  private HOME/TMPDIR/XDG directories.
- Episodes: the 81 committed held-out evaluation episodes (seeds 2202, 3303,
  6606; held-out file SHA-256
  `9b87baafff6b074be33e87fd890cc452a0fc757c52c547d20a57381612caa4b1`). These are
  the episodes behind the historical Surge 81/81 and Switch 63/81 results in
  `docs/evidence/learning-eval-deadline-fix-20261202.md`. The plan's
  "existing 81 validation episodes" is read as this set because it is the only
  set with those historical results. The M4B v2 validation manifest is not
  used here.
- Path: unchanged `LearningEvalLab.run_episode`, `ai_shared_v1` observations,
  `roadstorm.raw_controls.v1` actions, full length (decision limit 0),
  production deadline disabled (`1000000000.0` s), 600 s safety cap.
  Personality mode `historical_default`, as in the historical protocol.
- Actors, read only:
  - Surge `tools/learning_pilot/artifacts/styles/surge/actor.json`, SHA-256
    `9c0c31af1edd1a4fca51c846f761e6688e402dbfe49ee4ebb5ce6ee134fc8f96`.
  - Switch `tools/learning_pilot/artifacts/styles/switch/actor.json`, SHA-256
    `a33b9b00317c9a918fd0560d48958cc35fe7269af443e738d83e06dbf52f21dc`.

The old artifacts and evidence documents are not modified. Results are written
only under `work/agents/m4b-repair-r1-r13/evaluation-holdout/rebaseline/`.

## Results

162 rows were executed: 81 per style. Evaluation wall time was 275 s against
the 600 s cap: Surge 116.1 s, Switch 155.0 s.

| Style | Finishes | Safety caps | Termination reasons | Recoveries (mean, max) | Rows with recovery | Errors, refusals, truncations | Decisions |
| --- | ---: | ---: | --- | --- | ---: | --- | ---: |
| Surge | 81/81 | 0 | `participant_finished: 81` | 87 (1.074, 2) | 75 | 0, 0, 0 | 12,147 |
| Switch | 78/81 | 3 (Expert 3) | `participant_finished: 78`, `safety_cap: 3` | 441 (5.444, 99) | 81 | 0, 0, 0 | 21,633 |

Finishes by difficulty: Surge Rookie 27, Racer 27, Expert 27. Switch Rookie 27,
Racer 27, Expert 24.

Historical comparison under the same deadline-disabled protocol: Surge was
81/81 with 0 caps. Switch was 63/81 with 18 caps (15 Expert, 3 Racer). On the
repaired bridge, Switch has 3 caps, all Expert, and no Racer caps.

The three Switch caps are `3303/faster_pursuer/expert/{assertive,balanced,cautious}`.
Each one reaches 3,000 decisions with 99 recoveries. The first two recoveries
are at 199 m and 799 m. The rest repeat at 899 m (route bin 8). Excluding these
rows, Switch has 144 recoveries over 78 rows.

### Recovery stations

Every recorded recovery event has a station, route bin, course revision
(`learning_bridge_lab.slice_1000m`), difficulty and tick. Event counts equal
the recovery counters for both styles (`recovery_events_match_counts: true`).

| Style | Recovery station m: events |
| --- | --- |
| Surge | 399: 18, 499: 15, 599: 24, 699: 24, 899: 6 |
| Switch | 199: 87, 299: 9, 399: 9, 499: 3, 599: 9, 699: 12, 799: 12, 899: 300 |

By difficulty, the recovery totals are:

- Surge: Rookie 33, Racer 24 and Expert 30, with a maximum of 2 in each
  difficulty.
- Switch: Rookie 60, Racer 48 and Expert 333, with maximums of 5, 5 and 99.

All 81 Switch rows have at least one recovery. In every Switch row, the first
recovery is at 199 m (route bin 1). Per-row stations and events are in
`rebaseline-summary.json`.

### Parity

The GDScript runner records every actor output with its exact styled 64-feature
input. `pilot.numpy_inference` recomputes the outputs from the same actor bytes.
The runner checks both actor hashes against the evaluated actors.

| Style | Samples | Max abs error | Mean abs error | Tolerance | Result |
| --- | ---: | ---: | ---: | ---: | --- |
| Surge | 12,147 | 2.20e-6 | 6.17e-8 | 1e-4 | pass |
| Switch | 21,633 | 1.76e-6 | 5.60e-8 | 1e-4 | pass |

Each style records one sample per decision, so both sample counts equal the
decision totals.

### Caveat: personality is not applied

`historical_default` reproduces the historical protocol, which never applied
the scenario personality to the simulation. Each set of three personality
variants therefore produces the same race. All 27 triplets have one state
digest per style. The 162 rows contain 27 distinct races per style, each
counted three times, as in the historical 81-row results. The M4B v2 intent
matrix uses `APPLY_SCENARIO` instead. See
`docs/evidence/m4b-v2-repair-evaluation-r1-r13-20261203.md`.

## Command

```sh
ROADSTORM_GODOT_LOCK=work/agents/m4b-repair-r1-r13/evaluation-holdout/godot.lock \
tools/learning_eval_lab/run_rebaseline.sh \
  --output-dir work/agents/m4b-repair-r1-r13/evaluation-holdout/rebaseline \
  --stage-dir work/agents/m4b-repair-r1-r13/evaluation-holdout/stage
```

Outcome: exit 0, `[rebaseline] PASS (162 rows executed, parity within 1e-4)`.

Artifacts in `work/agents/m4b-repair-r1-r13/evaluation-holdout/rebaseline/`:

| File | SHA-256 |
| --- | --- |
| `rebaseline-summary.json` (`roadstorm.learning_rebaseline.v1_styles.v1`) | `cce6f0dc4a6c16e4bf79c1268bac4b0f608b1df48a09c5a8b65bd2257fab9def` |
| `parity.json` (`roadstorm.learning_rebaseline.parity.v1`) | `3da2601d5306f509abae61bfa2b49b74fd47fd7d0e29ff907a5b11503dd9fcd5` |
| `parity-samples.jsonl` | `2fce5f927792b5c4fbf2617fb74fb808ff29ee82d4357671def2975df5534e9a` |

Runner files:

- `tools/learning_eval_lab/run_rebaseline.sh`
- `tools/learning_eval_lab/rebaseline_v1_styles.gd`, SHA-256
  `c880acd01f293ed23deb1200c97ec7f564f11e70c2f76482ea19f4a5461c6e70`
- `tools/learning_eval_lab/rebaseline_parity.py`
- `tools/learning_eval_lab/learning_eval_lab.gd`, SHA-256
  `3fd39388875df57f406344f3d75bf0425d72f15f5d95654233cd1f301b4af34b`

The default path in `learning_eval_lab.gd` is the historical raw-control
behavior. The new intent fields are added to the returned row but do not
change control.

## Limits

- The bridge and simulation are the committed `d508477` bytes. Other workers
  had uncommitted edits in the working tree to `src/race/race_simulation.gd`,
  `src/race/classic_planner.gd` and `src/learning/race_training_bridge.gd`.
  If those edits are committed, this re-baseline describes the earlier
  source and should be rerun on the new commit.
- This is the v1 observation layout. It is not evidence about `ai_shared_v2`
  actors.
