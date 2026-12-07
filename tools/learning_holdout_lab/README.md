# M4B v2 holdout laboratory

This directory implements the fresh 9907-10869 holdout contract from
`docs/evidence/m4b-experiment-plan-v2-20261203.md` sections 10, 12 and 13.
It does not train, export or select an actor. The focused validation never
executes a real holdout race.

## Files

- `m4b_holdout_v2.json` is the committed 27-row contract.
- `load_manifest.gd` validates the canonical digest, exact committed identity,
  row/count/placement rules, finite values, fixture hashes and corpus seed
  disjointness.
- `holdout_lab.gd` places traffic explicitly and runs Classic plus a supplied
  v2 actor's Surge and Switch one-hots. It also contains the real runner CLI.
- `validate_holdout_lab.gd` runs synthetic loader/placement checks and validates
  an 81-row result matrix.
- `failure_probe.gd` corrupts finish, recovery, pass, intervention and cluster
  counters independently and checks the freeze refusal.
- `run_validation.sh` performs pinned-Godot focused checks in an isolated
  scratch source tree.

## Focused validation

```sh
tools/learning_holdout_lab/run_validation.sh
```

The command uses Godot `4.7.2.stable.official.ed1daf0bf`, imports a scratch
copy, runs the focused validator and failure probe, then invokes the real
runner without actor/code hashes. The real runner must exit 73 with
`actor_code_not_frozen` before it opens a scenario or writes results. It then
writes a freeze record from a synthetic receipt through `--write-freeze`
(exit 0), requires exit 75 for an unwritable freeze path, and requires exit 73
with `selection_receipt_missing` and `selection_receipt_hash_mismatch` from the
real runner. The default timeout is 3,600 seconds because the validator runs
the six constant-policy controls at full length.

The focused validator uses synthetic seeds 42000 through 42338. The failure
probe uses synthetic seeds 51000 through 51442. Neither range intersects
9907-10869 or the committed train/validation seeds.

The focused validator's synthetic manifest re-pins the current plan, engine
pin, bridge fixture, course and car recipe files, because its placement and
constant-policy rows run on them. A change to one of those files therefore
fails only `committed_manifest_contract`, and the loader, placement and
validator controls still run. The train and validation corpus hashes are not
re-pinned: the synthetic loader still checks them, so a corpus change still
fails the synthetic cases as well. The failure probe still derives its rows
from the committed manifest and exits 1 while that manifest refuses.

## Loader contract

The canonical digest is SHA-256 over sorted compact JSON with
`manifest_sha256` removed. Godot represents parsed JSON numbers as floats, so
the loader restores the schema's known lexical integer fields before
serialization. The committed digest is:

```text
43eb08dc330c467440e0ac26059aeb1885d878c0551f001a59a883e1ee7bf59e
```

The real loader accepts only that exact committed digest. Focused tests may
call `validate_document(..., false)` for a private synthetic manifest; all
structural, placement, fixture-hash and seed-disjointness checks still apply.

## Placement

For road width `w`, legal usable half-width is:

```text
(w - 1.8) / 2 - 0.5
```

- Ordinary rows use `corridor_fraction * legal_half_width`.
- Recovery rows use `sign(edge) * (legal_half_width + 0.8)`.
- `faster_pursuer` starts its first opponent behind the ego. Other families
  start it ahead.
- Remaining traffic uses `24 m + 6 m` spacing and the committed family speeds.
- The requested personality is set on `RaceSimulation` for every policy and is
  also passed to the external Classic planner.

The runner never calls the evaluation lab's seed-parity arrangement helper.

## Real runner

The real matrix is deferred until a selection receipt, selected actor and
code freeze exist. The receipt (`roadstorm.m4b3.selection_receipt.v1`) comes
from the orchestration selection CLI. The holdout verifies its bytes against
`--selection-receipt-sha256`, its schema and field types, `selected_seed` in
{1811, 1812}, preserved `seeds` records for exactly 1811 and 1812 with `status`
and `stop_reason`, `sha256(actor) == selected_actor_sha256`, the committed
validation manifest digest, and the named final matrix: its bytes must match
`final_matrix_sha256` and it must be a passing final
`roadstorm.learning_intent_matrix.v1` result for the same actor and manifest.
Relative receipt paths resolve beside the receipt file.

Write the freeze record from the verified receipt before opening any scenario:

```sh
godot --headless --fixed-fps 60 --path "$STAGE" \
  --script res://tools/learning_holdout_lab/holdout_lab.gd -- \
  --write-freeze=/path/to/freeze.json --actor=/path/to/selected-actor.json \
  --selection-receipt=/path/to/selection_receipt.json \
  --selection-receipt-sha256=<receipt SHA-256>
```

```json
{
  "schema": "roadstorm.learning_holdout.freeze.v1",
  "manifest_sha256": "43eb08dc330c467440e0ac26059aeb1885d878c0551f001a59a883e1ee7bf59e",
  "actor_sha256": "<selected actor SHA-256>",
  "selection_receipt_sha256": "<receipt SHA-256>",
  "selected_seed": 1811,
  "code_hashes": {
    "path/from/HoldoutLab.CODE_HASH_PATHS": "<SHA-256>"
  },
  "created_utc": "<UTC timestamp>"
}
```

`HoldoutLab.CODE_HASH_PATHS` is the authoritative required path list. It
covers the holdout tools, manifest and plan, bridge/inference/planner code,
simulation/course dependencies, fixture, course/car recipes, actor export,
curriculum, training callbacks, transport, validation manifest and
intent-matrix code. The runner recomputes every hash and refuses before loading
the manifest if the actor or any code hash is absent or changed, or if the
freeze is not bound to the supplied receipt.

After a valid freeze exists:

```sh
godot --headless --fixed-fps 60 --path . \
  --script res://tools/learning_holdout_lab/holdout_lab.gd -- \
  --actor=/path/to/selected-actor.json \
  --freeze-record=/path/to/freeze.json \
  --selection-receipt=/path/to/selection_receipt.json \
  --selection-receipt-sha256=<receipt SHA-256> \
  --summary-out=/path/to/summary.json \
  --matrix-out=/path/to/matrix.json
```

The runner executes 81 result rows: Classic, Surge and Switch over all 27
scenarios. It repeats all 81 episodes in-process and requires identical state
digests. The summary counts all 162 executed rows (`rows_executed`,
`repeat_rows_executed`, `classic_rows_executed` 54, `learned_rows_executed`
108) and `wall_seconds`. Each result file is written, re-hashed and compared
with the intended bytes; any failed write exits 75 even when the matrix
passed. Exit 73 always means no scenario was opened. Each row preserves raw proposed, safety-corrected and final command
telemetry, pass events, recovery event rows and route-bin cluster counts.

## Gates and negative controls

Each style requires:

- 27/27 valid participant finishes.
- Zero safety caps, refusals and environment errors.
- Mean recoveries at most 1.0.
- No episode above three recoveries.
- Consistent pass, intervention, recovery and cluster counters.
- Matching repeated state digests.

The failure probe expects exit 74. It detects independent finish, recovery,
pass, intervention and cluster corruption with distinctive validator codes.

The focused validator runs plan control 13.5 at full length (no decision cap)
on the 27 synthetic rows: zero intent, minimum speed (`full_brake`), maximum
speed (`full_speed`), fixed left, fixed right and alternating. Each policy is
judged by the unchanged per-style holdout gates. The case checks that every
row executed to a real terminal outcome, and it fails unless all 162 rows ran
at full length and the finish or recovery gates reject every policy, naming
the policies that pass. Each policy's actual outcome is still reported in
`constant_policy_controls`, and refusal is never assumed. See
`docs/evidence/m4b-v2-repair-evaluation-r1-r13-20261203.md` and
`docs/evidence/quarantine-learning-20261206.md` for the outcomes.

## Current evidence

See `docs/evidence/m4b-v2-holdout-20261203.md`. The real 81-row matrix, actor
selection, training and holdout acceptance remain deferred and unclaimed.
