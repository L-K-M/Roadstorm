# M1.8 two-car integration laboratory

Headless integration laboratory for `src/laboratory/two_car_lab.gd`, which
instantiates two real `scenes/laboratory/drive_lab.tscn` cars on the committed
handling-lab asphalt straight and drives real car-car contacts through the
committed `MotorBodyAdapter`.

## Scope

This proves the two-car integration and impact-publication seam:

- both cars are stepped exactly once per physics frame by their real
  `DriveLab.step_once()`, so a contact passes through the committed swept
  prediction/commit path rather than a synthetic resolver;
- both cars must report an authoritative same-tick adapter response witness
  (pre/post world velocities around their own contact response, selected
  contact point and normal). The laboratory rebuilds one
  `CarCarImpactProducer.Witness` from those two witnesses;
- the committed producer builds exactly two complementary `ImpactEvent`
  records with distinct event IDs and one shared `contact_id`, and the real
  ledger retains both perspectives;
- head-on, closing front-to-rear and lateral side-to-side rolling-start
  scenarios each publish two records on one committed tick with the expected
  front/rear or right/left region pair, opposite road-plane normals and equal
  genuine per-car severities; a parallel-lane control publishes nothing;
- the published severity and post-contact velocity match the same-tick
  adapter witness, and a repeated run reproduces the same identities, tick,
  witness payload and ledger digest.

Each participant's response is still the existing single-body adapter wall
response: it removes that car's inward normal velocity. There is no
momentum-exchange resolver, so a participant whose velocity is tangential to
the selected normal can publish a small or zero severity. `imparted_motion_m`
is exactly zero because the committed adapter changes velocity after the sweep
and performs no further body movement during the response, matching the
documented wall-producer rule.

## Authority label

Every published contact comes from two real Jolt collision responses on the
pinned engine; no witness is synthetic. That is not proof of a real mutual
multi-car resolver, cosmetic damage, race rules, respawn immunity,
wrong-way warnings or shortcut protection. This slice makes no M1.8 or M1
acceptance claim.

## Files

| Path | Role |
| --- | --- |
| `validate_two_car_lab.gd` | headless `SceneTree` entry point |
| `two_car_lab_driver.gd` | cases, assertions, JSON result lines |
| `two_car_lab_checks.gd` | assertion collectors and authored scenarios |
| `failure_probe.gd` | deliberate failing-check proof (exit 3) |
| `run_two_car_lab.sh` | isolated staging, pinned engine, lock, timeouts |

## Running

```sh
tools/two_car_lab/run_two_car_lab.sh --help
tools/two_car_lab/run_two_car_lab.sh
tools/two_car_lab/run_two_car_lab.sh --log /path/to/validator.log
```

Use `--project`, `--godot`, `--lock`, `--stage-dir`, `--timeout` and
`--outer-timeout` to point at a source tree, the engine binary, the shared
test lock and the ignored staging base. Defaults resolve against the live
checkout, `work/tmp` for staging and the coordinator
`work/agents/coordinator/godot-test.lock`. The runner stages a private
plain-source copy under the ignored `work/` tree, gives the engine private
`HOME`/`TMPDIR`/XDG directories, verifies the pinned engine version, runs a
headless import, then runs the validator and the deliberate failure probe.
Every engine call is serialized on the shared lock with `/usr/bin/lockf -k`
and wrapped in `timeout -k 5`. Exit 0 means the validator reported
`"pass":true` with zero failed checks and the failure probe exited nonzero
with `"pass":false`.

## Result surface

One `TWO_CAR_LAB_RESULT <json>` line per case and one
`TWO_CAR_LAB_SUMMARY <json>` line, plus `CHECKS_TOTAL`/`CHECKS_FAILED`.
Cases are `head_on`, `rear_end`, `side`, `no_contact_control`,
`witness_authority`, `deterministic_replay` and `ledger_retention`. Each
contact measurement records the scenario, contact tick, shared contact ID,
both event IDs, both regions, both severities, both normals, the ledger event
count and content digest, and the witness pre/post samples. The summary sets
`synthetic_witnesses: false`, `same_tick_two_adapter_witnesses: true`,
`multi_car_resolver: false`, and makes no full M1.8 or M1 acceptance claim.
