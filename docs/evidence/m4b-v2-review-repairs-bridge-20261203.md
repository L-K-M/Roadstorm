# M4B v2 review repairs: bridge detectors and curriculum

Date: 2026-12-03 UTC

Scope: findings 5-8 of `review/implementation/m4b-v2-stepfun-d1b1cc96.md`.
No training, optimization, actor generation or selection was run. Git was not
mutated. Checks used the shared checkout through isolated plain-source bridge
scratch copies; the Python suite used `work/learning-venv/bin/python`.

## Repairs

1. `Curriculum` now records `stage_episode_index` in every recipe and cycles
   family/difficulty within the stage selected at reset. A boundary crossed
   during an episode does not change its active stage. The following reset
   selects the new stage and starts its cycle at zero. Global episode indices
   still drive the existing personality, placement and style digests.
2. V2 no-progress grace now returns exactly `0.0` for race-tick ages below 12
   regardless of the existing charge count. The count is preserved and charged
   after grace unless valid progress resets it.
3. Switch qualification records ego and opponent lateral positions at the first
   qualifying steer crossing. At least 0.5 m of subsequent lateral movement
   toward the opponent at that crossing is required.
4. The v2 state digest includes `_traffic_history`, `_last_recovery_tick`,
   `_recovery_events` and `_history_recovery_count`. Mutation controls cover all
   newly exposed state.
5. V2 bridge recovery events contain `episode_id`, `participant_id`,
   `recovery_count`, `tick`, `lap_index`, `station_m`, `route_bin`,
   `course_revision` and `difficulty`. The bridge appends one row per newly
   observed recovery, using the logical tick and position captured at recovery,
   clears rows on reset, and returns a deep copy of the cumulative ledger in
   reset and step responses. The v1 ledger remains empty.

## Focused verification

Bridge command:

```sh
ROADSTORM_STAGE_DIR=/tmp ROADSTORM_GODOT_LOCK=/tmp/m4b-review-godot.lock \
  tools/learning_bridge_lab/run_validation.sh --log /tmp/m4b-review-bridge.log
```

- Engine: `4.7.2.stable.official.ed1daf0bf`.
- Existing bridge validator: 12 cases, 684 checks, 0 failures.
- V2 bridge validator: 96 checks, 0 failures. This includes the nonempty-window
  grace regression, pre-crossing-only Switch negative control, digest mutation
  controls, recovery schema/count/reset checks and v1 ledger control.
- Protocol client: 26 checks, 0 failures; 10,000 benchmark decisions, 100 resets,
  100-decision episode cap; replay digest
  `4dff67f2849d660d3669eb79b2b0cd7a94b250ecb4af130bc20a12bb988af37b`.
- Deliberate failure probe: `pass:false` after 12 ticks, as expected.
- Runner result: PASS. Wall-clock benchmark measurements are not platform or
  gameplay evidence.

Python command:

```sh
work/learning-venv/bin/python -m unittest discover \
  -s tools/learning_pilot -p 'test_curriculum.py' -v
```

- 12 tests passed, 0 failures, 0 errors. Boundary fixtures cover both training
  seeds, six 410-decision episodes (2,460 cumulative decisions), global episode
  index 6 at a mid-episode A/B boundary, and the next Stage B reset at cycle
  index zero.
- `git diff --check` on the four modified source/test files produced no output.

## SHA-256

| File | SHA-256 |
| --- | --- |
| `src/learning/race_training_bridge.gd` | `8810afd0430ff4bad55aaa2101dbf21ecbb09b6480d77cb255e9f4e9d2d33cba` |
| `tools/learning_bridge_lab/validate_m4b_v2.gd` | `18843a686f96d2a11a540dda77c9268e2a92256c2705e62cbc5a6c222154d0d2` |
| `tools/learning_pilot/curriculum.py` | `be1798abf8e7f71c4caf5251f837253e5f00662c74132740ec5dd3ea3b9a65dc` |
| `tools/learning_pilot/test_curriculum.py` | `e8a8e60d9e9bb2368826e4b5ff80584cc4cdc4185be788e626202758cfb8ed87` |
| `/tmp/m4b-review-bridge.log` | `09359be55601a9c3553b833d34e6826fd6f8485fb7ddb0ff12ed65c5019e212e` |
| `/tmp/m4b-review-curriculum.log` | `620791ccbda12e07bff5e721446bd01b3325036189e1d18186e060228c619613` |

The focused checks do not establish training readiness, holdout results or
release readiness. Other agents' concurrent edits outside this repair scope
were not included in the hashes above.
