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
  counters independently and executes constant-policy fixtures on a synthetic
  seed.
- `run_validation.sh` performs pinned-Godot focused checks in an isolated
  scratch source tree.

## Focused validation

```sh
tools/learning_holdout_lab/run_validation.sh
```

The command uses Godot `4.7.2.stable.official.ed1daf0bf`, imports a scratch
copy, runs the focused validator and failure probe, then invokes the real
runner without actor/code hashes. The real runner must exit 73 with
`actor_code_not_frozen` before it opens a scenario or writes results.

The focused validator uses synthetic seeds 42000 through 42338. The failure
probe uses synthetic seeds 51000 through 51442. Neither range intersects
9907-10869 or the committed train/validation seeds.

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

The real matrix is deferred until a selected actor and code freeze exist. A
freeze record must use this shape:

```json
{
  "schema": "roadstorm.learning_holdout.freeze.v1",
  "manifest_sha256": "43eb08dc330c467440e0ac26059aeb1885d878c0551f001a59a883e1ee7bf59e",
  "actor_sha256": "<selected actor SHA-256>",
  "code_hashes": {
    "path/from/HoldoutLab.CODE_HASH_PATHS": "<SHA-256>"
  }
}
```

`HoldoutLab.CODE_HASH_PATHS` is the authoritative required path list. It
covers the holdout tools, manifest and plan, bridge/inference/planner code,
simulation/course dependencies, fixture, course/car recipes, actor export,
curriculum and evaluation glue. The runner recomputes every hash and refuses
before loading the manifest if the actor or any code hash is absent or
changed.

After a valid freeze exists:

```sh
godot --headless --fixed-fps 60 --path . \
  --script res://tools/learning_holdout_lab/holdout_lab.gd -- \
  --actor=/path/to/selected-actor.json \
  --freeze-record=/path/to/freeze.json \
  --summary-out=/path/to/summary.json \
  --matrix-out=/path/to/matrix.json
```

The runner executes 81 result rows: Classic, Surge and Switch over all 27
scenarios. It repeats all 81 episodes in-process and requires identical state
digests. Each row preserves raw proposed, safety-corrected and final command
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
It also executes zero-intent, minimum-speed, maximum-speed, fixed-left,
fixed-right and alternating policies on one synthetic scenario and reports
their actual outcomes. Those bounded probes are not a substitute for the
deferred 27-row constant-policy negative-control matrix.

## Current evidence

See `docs/evidence/m4b-v2-holdout-20261203.md`. The real 81-row matrix, actor
selection, training and holdout acceptance remain deferred and unclaimed.
