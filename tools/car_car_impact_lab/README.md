# M1.8 car-car impact publication laboratories

Pure contract laboratory for `src/simulation/car_car_impact_producer.gd`, the
bounded seam that turns one committed car-car contact witness into the two
complementary `ImpactEvent` records of one physical contact.

## Scope

This proves the producer and its use of the existing `ImpactEvent` builder and
ledger:

- one witness builds exactly two records, (primary A, other B) and
  (primary B, other A), with distinct caller event IDs and one shared
  `contact_id`; the records satisfy `ImpactEvent.is_opposite_perspective()` in
  both directions;
- severity is rebuilt per car as the stable norm of that car's pre/post
  response velocity difference, never a relative speed or a motor delta;
- the published normal is the normalized road-plane projection of the witness
  response direction, negated for the other perspective;
- `contact_point_local_m` follows each primary's own committed frame, while
  `contact_point_world_m` is the shared witness point;
- region is classified from the local point against normalized half hull
  extents, with deterministic FRONT/REAR corner ties;
- explicit zero severity and large finite severity publish; a tilted witness
  normal loses only its vertical component;
- every malformed, nonfinite, ungrounded, self-contact or disagreeing witness
  fails closed with no partial record, no witness mutation and no ledger
  change;
- the real ledger retains both perspectives under different
  `primary_car_id`s, coalesces an identical retry, refuses a new event ID for
  the same (`contact_id`, `primary_car_id`) pair, and refuses a conflicting
  payload under a retained event ID;
- repeated production from the same or a value-equal witness is byte-stable
  and constructs no ledger.

The wall producer's near-corner response-normal refinement is deliberately not
reused: its normalized capture band is calibrated for wall geometry, and no
pinned car-car measurement establishes it for this seam.

## Authority label

Every witness here is synthetic. They prove the publication contract; they are
not proof that a witness came from a real multi-car physics resolver. A real
car-car resolver, its pre/post and imparted-motion witness fields, and
DriveLab/race integration remain later work. This slice makes no full M1.8 or
M1 acceptance claim.

## Files

| Path | Role |
| --- | --- |
| `validate_car_car_impact_lab.gd` | headless `SceneTree` entry point |
| `car_car_impact_lab_driver.gd` | cases, assertions, JSON result lines |
| `car_car_impact_lab_checks.gd` | assertion collectors and synthetic fixtures |
| `failure_probe.gd` | deliberate failing-check proof (exit 3) |
| `run_car_car_impact_lab.sh` | isolated staging, pinned engine, lock, timeouts |

## Running

```sh
tools/car_car_impact_lab/run_car_car_impact_lab.sh --help
tools/car_car_impact_lab/run_car_car_impact_lab.sh
tools/car_car_impact_lab/run_car_car_impact_lab.sh --log /path/to/validator.log
```

## Real-Jolt paired-contact slice

`validate_jolt_paired_contact_lab.gd` runs the separate bounded
`JoltPairedContactLab` in `src/laboratory/two_car_lab.gd`. It builds one Jolt
world with exactly two `CharacterBody3D` box hulls, no adapters and no motors.
Each body advances through real swept `move_and_collide()` calls. B is queried
first, its start pose is restored for A's independent query, and B's captured
Jolt result is then committed. This gives both participants same-tick-start
witnesses without duplicating bodies or worlds.

Scenarios cover rear-end, lateral side-swipe, offset bumper, persistent pressed
contact, and separation/recontact. Persistent ticks coalesce into one contact
identity; a separated recontact receives a new deterministic identity. Every
scenario is repeated in-process and event payloads, samples and ledger digests
must match exactly. Negative controls cover missing witnesses, swapped bodies,
nonfinite transforms, duplicate event IDs and masked/suppressed contacts.
Publication uses a separate ledger and checks that simulation state is unchanged.

```sh
tools/car_car_impact_lab/run_jolt_paired_contact_lab.sh --capture work/paired-contact.json
```

The optional capture contains exact engine/backend, source SHA-256 identities,
recipe SHA-256 and recipes, per-tick poses, contact epochs and event records. It
is capped at 262,144 bytes, six stored cases, 64 samples per case and four events
per case; the validator refuses to write an oversized document. The runner uses
an isolated scratch copy, private engine directories, the shared lock, a pinned
engine check and a per-invocation timeout. It does not mutate Git.

The paired lab proves only this bounded contact seam. It does not implement a
mutual-impulse resolver, cosmetic consumption, whole-race M4.5 telemetry,
cross-platform determinism, gameplay fairness or release readiness.

## Synthetic producer contract lab

Use `--project`, `--godot`, `--lock`, `--stage-dir`, `--timeout` and
`--outer-timeout` to point at a source tree, the engine binary, the shared test
lock and the ignored staging base. Defaults resolve against the live checkout,
`work/tmp` for staging and the coordinator
`work/agents/coordinator/godot-test.lock`. The runner stages a private
plain-source copy under the ignored `work/` tree, gives the engine private
`HOME`/`TMPDIR`/XDG directories, verifies the pinned engine version, runs a
headless import, then runs the validator and the deliberate failure probe.
Every engine call is serialized on the shared lock with `/usr/bin/lockf -k`
and wrapped in `timeout -k 5`. Exit 0 means the validator reported
`"pass":true` with zero failed checks and the failure probe exited nonzero
with `"pass":false`.

## Result surface

One `CAR_CAR_IMPACT_LAB_RESULT <json>` line per case and one
`CAR_CAR_IMPACT_LAB_SUMMARY <json>` line, plus `CHECKS_TOTAL`/`CHECKS_FAILED`.
The summary records `witness_sources: ["synthetic"]`, always sets
`physical_authority_verified: false`, and makes no full M1.8 or M1 acceptance
claim.
