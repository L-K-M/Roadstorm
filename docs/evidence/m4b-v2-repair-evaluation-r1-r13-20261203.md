# M4B v2 repair batch: evaluation and holdout (R3, R6, R7, R9, R11, R13)

Date: 2026-12-03 UTC. Source commit for every staged run:
`d508477445e5dca888609f1f0116fb7f9c52d987` (archive SHA-256
`83f35eae0193d4a5b6c19a9cfbfa4e9449da1478f4f34872a49a42aab0a9d74a`), with each
runner's recorded working-tree overlays.

No PPO optimization or training was run. The 512-decision probe, real holdout
scenarios (9907-10869) and Git mutation were also not run. No gate, seed or
cap in the preregistered plan was changed. Racing used held-out evaluation
seeds 2202/3303/6606, validation midpoint seed 1808 (3 probe rows) and
synthetic seeds 42000-42338. The intent actor is the synthetic actor
`work/agents/m4b-repair-r1-r13/evaluation-holdout/synthetic_intent_actor.json`
(SHA-256 `45270adeef3eb7fe19207e7898d02e1733c19d2261f3874dd0c5527e1f93bd93`).
It is a mechanics fixture, not a trained or selected actor.

## R3: personality is compared as an integer

`RaceSimulation.personality` is the `ClassicPlanner.Personality` integer. Before
this fix, `_matrix_row` compared `str(personality_realized)` with the scenario
name, so every real row failed. It now requires `typeof(...) == TYPE_INT` and
equality with `LearningEvalLab.personality_index(scenario.personality)`.
Strings, floats, names and missing values are refused.

The intent matrix now runs learned and Classic rows with
`PersonalityMode.APPLY_SCENARIO`, which sets the scenario personality on the
simulation. The historical raw-control default is unchanged.

Row style inputs now come from the realized observation features 60 and 61 on
every decision, not from the requested style. `style_inputs_consistent`
records whether those features stayed constant.

Tests:

- The self-test builds synthetic episodes with integer personalities and passes
  them through the real `_matrix_row` and `_row_failures`. Controls cover a
  wrong integer, a name string, a decimal string, a float and an absent value,
  plus a one-hot mismatch and inconsistent style inputs.
- Real validation episodes ran with the synthetic intent actor through
  `LearningEvalLab.run_episode` and `_matrix_row`, one per personality:

| Row | Style | Personality realized | Decisions | Result | Recoveries | Clean passes / opportunities | Material corrections |
| --- | --- | --- | ---: | --- | ---: | --- | --- |
| `1808/slower_lead/rookie/cautious` | surge | 0 (int), valid | 56 | finished | 0 | 4 / 8 (reward 2.0) | 18 / 56 |
| `1808/slower_lead/racer/balanced` | switch | 1 (int), valid | 57 | finished | 0 | 2 / 9 | 17 / 57 |
| `1808/slower_lead/expert/assertive` | surge | 2 (int), valid | 59 | finished | 0 | 2 / 9 | 24 / 59 |

- Negative control: a scratch copy restoring the old string comparison
  failed the self-test with exit 1 and 8 failures. The failures included
  `int_personality_row_valid:*` and `personality_name_string_refused`.

## R9: clean-pass fields and matched-window style gates

### Clean-pass fields (interface I1)

`run_episode` now counts actual clean passes, not the zero-recovery proxy:

- Successes are new keys in the bridge's paid-pass ledger
  (`episode|ego|opponent|lap`). Each key carries +0.5 of the v2
  `clean_pass` reward.
- Opportunities are the distinct opponent/lap pairs observed 0-25 m ahead, in
  union with the paid keys.
- The detector is `roadstorm.reward.m4b3_conditioned.v1:clean_pass`. V1 reward
  rows report `unavailable_without_v2_reward`.

A row is valid only when the detector matches, the key count equals
successes, the reward equals 0.5 x successes and opportunities >= successes.

Each style result now carries these fields:

- `clean_pass_successes` and `clean_pass_opportunities` (integers).
- `clean_pass_rate` (float, 0.0 with no opportunities).
- `clean_pass_success`, equal to the rate, for the existing selector key.

The old proxy is renamed to `zero_recovery_finishes` and
`zero_recovery_finish_rate`.

### Matched-window gates

`MatchedWindowLab.style_gates` now requires all of the following:

- Exactly the three named pairs: classic-surge, classic-switch and
  surge-switch.
- Integer counts, Wilson intervals consistent with those counts and at least
  50 windows per pair.
- Coverage of all three families.
- Surge and Switch summaries with matching identity, valid window counts and
  per-window normalized rates.

Empty input refuses with `pair_set_invalid`, `style_summary_missing:surge`
and `style_summary_missing:switch`. Before this change, the HEAD version
returned `pass: true` for `style_gates([], {}, ...)`, and the repaired version
returns `pass: false`. The self-test grew from 26 to 41 checks. The new
controls cover empty input, 12 pair, summary and count mutations, and 2
normalization cases.

## R7: evaluation and holdout accounting (I1, I2)

### Intent matrix summary

The summary adds these fields:

- `wall_seconds`, `rows_executed`, `classic_rows_executed` and
  `learned_rows_executed`.
- `matrix`, `actor_sha256` and `source_commit`. Real runs must pass a 40-hex
  `--source-commit`.
- `source_archive_sha256`, `source_overlay_dirty`, `source_tree_clean`,
  `engine_version` and `classic_source`.

### Classic reuse (I2)

The midpoint runs no Classic rows. The final run requires exactly one of
these options:

- `--classic-out=FILE`: run Classic once and write schema
  `roadstorm.learning_intent_matrix.classic.v1`.
- `--classic-reference=FILE` with `--classic-reference-sha256=HEX`: reuse an
  earlier Classic run.

A reference must match all of the following:

- The byte hash and schema.
- `matrix: final` and the personality mode.
- The manifest, source and metadata hashes, and the engine version.
- The code identity of 22 Classic-path files.
- The 81 expected IDs in order, with personality applied.

The shell runner forwards these flags to the final run only. The self-test
uses the real writer and loader with mutated copies and an unwritable path.

### Write checks

Every summary or Classic write is checked: mkdir, `store_string`,
`get_error` and a re-hash of the bytes on disk. A write failure exits 2. The
runner's exit codes are 0 (pass), 1 (gate failure), 2 (usage, refusal or
write failure) and 3 (Godot incomplete).

### Holdout accounting

`row_accounting(81, 81, 27)` reports these totals:

- 81 result rows and 81 in-process repeat rows (plan 13.7), for 162 rows
  executed.
- 54 Classic rows and 108 learned rows.
- `wall_seconds`.

## R6: holdout receipt binding (I3) and checked writes

`holdout_lab.gd` requires `--selection-receipt=FILE` and
`--selection-receipt-sha256=HEX` before it opens any scenario. It verifies:

- The receipt bytes hash, the schema `roadstorm.m4b3.selection_receipt.v1`,
  and a selected seed of 1811 or 1812 with both seed summaries present.
- `sha256(actor) == selected_actor_sha256`.
- The validation manifest hash.
- The final matrix: `final_matrix_path` resolves beside the receipt. It must
  match `final_matrix_sha256` and be a passing final intent matrix for the
  same actor and manifest.
- That the freeze record contains the same `selection_receipt_sha256`.

Refusal codes:

- `selection_receipt_missing`
- `selection_receipt_hash_mismatch`
- `selection_receipt_schema`
- `selection_receipt_seed`
- `selection_receipt_actor_mismatch`
- `selection_receipt_manifest`
- `selection_receipt_matrix`
- `selection_receipt_freeze_mismatch`

A refusal exits 73. `--write-freeze=FILE` writes a freeze record bound to a
verified receipt. The freeze hash covers 40 code paths, including the
callbacks, the environments, the transport, the v2 manifest and the
intent-matrix runner. Every result write is checked, and a write failure
exits 75.

## R11: full-length constant-policy controls

Each of the six constant policies ran all 27 synthetic non-holdout rows at
full length (decision limit 0, seeds 42000+13i): 162 rows in 491 s. The
holdout gates are unchanged.

| Policy | Finishes | Safety caps | Refusals | Recoveries (mean, max) | Rejected by holdout gates |
| --- | ---: | ---: | ---: | --- | --- |
| zero_intent | 27/27 | 0 | 0 | 3 (0.111, 1) | no |
| full_brake | 27/27 | 0 | 0 | 4 (0.148, 1) | no |
| full_speed | 27/27 | 0 | 0 | 4 (0.148, 1) | no |
| fixed_left | 25/27 | 2 (42104, 42169; 3,000 decisions, 107 recoveries) | 0 | 356 (13.185, 107) | yes: finish, safety cap, recovery, episode recovery |
| fixed_right | 24/27 | 3 (42039, 42156, 42195) | 0 | 442 (16.370, 107) | yes |
| alternating | 25/27 | 0 | 2 (42052, 42091 after 7 decisions) | 77 (2.852, 5) | yes: finish, refusal, recovery, episode recovery |

`plan_13_5_expectation_met: false`. The zero-intent, full-brake and full-speed
policies finish every row through the intent-v2 safety and follower seam, so
the finish and recovery gates do not reject them.

**Coordinator decision needed.** These gates do not discriminate those three
controls. They are recorded with status
`recorded_for_coordinator_decision_gates_unchanged`.

## R13: re-baseline

See `docs/evidence/m4b-v2-rebaseline-20261203.md`. Surge finished 81/81 with
0 caps. Switch finished 78/81 with 3 Expert caps, against a historical 63/81
with 18 caps. All 162 rows ran in 275 s. Max parity error was 2.2e-6, within
the 1e-4 tolerance.

## Commands and outcomes

`W=work/agents/m4b-repair-r1-r13/evaluation-holdout`. Every Godot run used
`ROADSTORM_GODOT_LOCK=$W/godot.lock`.

| Command | Outcome |
| --- | --- |
| `tools/learning_eval_lab/run_intent_matrix.sh --self-test --stage-dir $W/stage --log $W/intent-self-test.log` | exit 0, PASS, 65 checks, 0 failed |
| Same command on a scratch copy with the old string comparison | exit 1, 8 failures (negative control) |
| `tools/learning_eval_lab/run_intent_matrix.sh --personality-probe --intent-actor $W/synthetic_intent_actor.json --source-commit d508477445e5dca888609f1f0116fb7f9c52d987 --output $W/personality-probe.json` | exit 0, PASS, 15 checks, 5.2 s; output SHA-256 `b9648f3c64bac81ddf9e5165b3eec90de4fea1fe3000ab85aff96541d8d4f568` |
| `HOLDOUT_SUMMARY_COPY=$W/holdout-validation-summary.json tools/learning_holdout_lab/run_validation.sh --stage-dir $W/stage --log $W/holdout-validation.log` | exit 0, PASS: 7/7 cases and 1,279 checks. Failure probe exit 74, runner refusal 73, freeze writer 0, unwritable freeze 75, receipt missing and wrong hash 73 with no output, focused wall 499 s, 0 real holdout races. Summary SHA-256 `f94ce522a22a0189f4a8b7bdfb8b1a18668363bc9e02f5030b84523bcc5f28a1` |
| `$W/mkstage.sh` (HEAD, then the eval lab, matched-window lab, validator, style tactics and working-tree bridge) followed by `validate_matched_window_lab.gd` | exit 0, pass, self-test 41/41, Classic prefix probe ok |
| `matched_window_failure_probe.gd` on the same stage | exit 74 (expected), pass |
| `style_gates([], {}, ...)` on HEAD and on the repaired file | HEAD `pass: true`, repaired `pass: false` |
| `tools/learning_eval_lab/run_validation.sh --regressions-only --seeds 2202,3303,6606 --intent-actor $W/synthetic_intent_actor.json --decode-reference $W/synthetic_decode_reference.json --stage-dir $W/stage --timeout 1800 --log $W/eval-regressions.log` | exit 1: 5,821 checks with 1 failure, failure probe 74. See the limits section |
| Same regressions on HEAD source with only the eval lab overlaid | 5,821 checks, 0 failed; failure probe 74 |
| `tools/learning_eval_lab/run_rebaseline.sh --output-dir $W/rebaseline --stage-dir $W/stage` | exit 0, PASS |

## Limits and open items

- **An unrelated eval regression fails with another worker's edits.**
  `run_validation.sh` overlays the working-tree `src/race/race_simulation.gd`
  (SHA-256 `31c09fb7...`) and `src/race/classic_planner.gd` (`0d339b58...`).
  Those files carry other workers' uncommitted edits. With them,
  `genuine_missed_gate_recovery_commit` fails: "recovery starts at the
  existing 99 m station".
  - The case passes with HEAD's simulation, both with and without the
    working-tree bridge.
  - These files are not in this batch's owned paths. The simulation edit must
    be reconciled before M4B evaluation runs.
- The holdout validation stage also overlays the working-tree simulation and
  planner, as it did before this batch. The R11 numbers come from the version
  present at 15:55 UTC.
- No real 81-row intent matrix ran. That run needs a selected trained actor.
  The synthetic actor exercises mechanics only.
- The intent runner overlays the working-tree bridge, which the bridge worker
  owns, and records it in `source_overlay_dirty`.
