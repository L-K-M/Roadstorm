# Bounded real-Jolt paired-contact evidence

Date: 2026-12-03

## Scope

This is a focused M1.8/M4.5 paired-contact laboratory slice, not whole-race
integration. It validates real Jolt collision witnesses and impact publication
for two car hulls. It does not establish full M1.8 or M4.5 acceptance,
cross-platform physics determinism, gameplay fairness, or release readiness.

Engine: Godot `4.7.2.stable.official.ed1daf0bf`.
Backend: `Jolt Physics` (asserted at runtime).
Physics rate: 60 Hz. Fixed timestep: `1/60` second.
Host: the current macOS arm64 laboratory environment.

## Implementation

`JoltPairedContactLab`, appended to `src/laboratory/two_car_lab.gd`, builds one
`Node3D` physics world, one static ground box, and exactly two
`CharacterBody3D` cars with `1.8 x 1.0 x 3.8 m` box hulls. It creates no motor
and no `MotorBodyAdapter`. Each car has one body in one world.

Both bodies receive bounded road-plane velocities. Each tick queries B first
with a real swept `move_and_collide()`, restores B's tick-start pose, queries A
against that same logical start pose, then commits B's captured Jolt result.
Swept segments are capped at 0.25 m and 24 substeps. The selected car-car
collision supplies the normal, point, collision-time frame and pre-response
velocity. The response removes only the inward road-plane normal component.
This is an independent wall-style response per participant, not a mutual
impulse solver.

The laboratory publishes only contact onset per contact epoch. Four consecutive
missing-witness ticks end an epoch. Persistent contact therefore coalesces to
one shared contact ID and two perspective records; a later separated contact
receives a new deterministic ID. Imparted motion is explicitly zero because
the velocity response performs no additional displacement after the sweep.

## Scenarios and results

| Scenario | Ticks | Paired witness ticks | Contact epochs | Published records | Regions A/B |
| --- | ---: | ---: | ---: | ---: | --- |
| rear_end | 24 | 21 | 1 | 2 | front / rear |
| side_swipe | 24 | 21 | 1 | 2 | right / left |
| offset | 12 | 8 | 1 | 2 | front / rear |
| persistent | 36 | 33 | 1 | 2 | front / rear |
| repeated | 40 | 17 | 2 | 4 | front / rear |
| suppressed control | 8 | 0 | 0 | 0 | none |

All five positive scenarios were run twice in the same process. Repeated runs
matched event payloads, per-tick samples and ledger content digests exactly.
The repeated scenario separates after tick 14, recontacts at tick 35, and uses
`jolt_paired.repeated.contact.1` then `jolt_paired.repeated.contact.2`.

The validator checks that both bodies advance from their authored origins,
poses remain finite and grounded within the laboratory envelope, contact does
not cross the authored no-tunneling distance bound, selected points fit both
hulls, regions match the authored geometry, and normals, severity and post
velocities are finite. The intentional repeated-scenario release is excluded
from the contact distance bound during ticks 15 through 25.

## Negative and purity controls

Five negative controls passed:

1. Missing witness is rejected by the independent witness-control seam.
2. Swapped offset-car frames are detected by the authored A-front/B-rear signs.
3. A nonfinite transform is rejected before inverse-transform use.
4. Duplicate event IDs are refused by `CarCarImpactProducer` with no events.
5. Masking car-car collisions yields zero witnesses and zero events.

Cosmetic publication uses a separate ledger. Publishing both produced records
leaves body transforms, car positions and velocities unchanged. Mutating a
consumer copy also leaves simulation state unchanged.

## Commands and counts

```sh
tools/car_car_impact_lab/run_jolt_paired_contact_lab.sh \
  --capture work/agents/6a80d8b9-e2ee-4589-bbc9-fdec76aa4dde/paired-contact-capture.json
```

Result: exit 0, `pass:true`, 11 cases, 552 checks, 0 failed checks, 5 negative
controls. Cases comprise six first runs, the suppressed control, and five exact
replay comparisons.

The existing synthetic producer suite was also run unchanged:

```sh
tools/car_car_impact_lab/run_car_car_impact_lab.sh
```

Result: exit 0, 7 cases, 312 checks, 0 failed checks. Its deliberate failure
probe exited 3 with `pass:false` as required.

Both runners stage isolated source copies under ignored `work/tmp`, use private
engine HOME/TMPDIR/XDG directories, verify the engine pin, serialize on the
coordinator Godot lock and apply per-invocation timeouts. No Git mutation was
performed.

## Artifacts and identities

- `work/agents/6a80d8b9-e2ee-4589-bbc9-fdec76aa4dde/jolt-paired-validation.log`
- `work/agents/6a80d8b9-e2ee-4589-bbc9-fdec76aa4dde/paired-contact-capture.json`
- Capture size: 74,529 bytes, below the 262,144-byte cap.
- Capture SHA-256: `6d31f9850575cf34811d93a3ac392fa198c6958a2af5af62b73e5136b38420d0`.
- Recipe SHA-256: `8a4a708327e65c07a728cfbedf5a7a80b01791c0ca8d37802cba088c11e9fa7a`.

The JSON capture records engine/backend, exact recipes including release
phases, source SHA-256 values, per-tick poses/velocities/contact epochs, event
records and ledger digests. Source identities in the capture are:

| Source | SHA-256 |
| --- | --- |
| `src/laboratory/two_car_lab.gd` | `280ed6211b9be8da0232f99b9b216bd6906175052996a5c6c106c3dd3fb2f43e` |
| `src/simulation/car_car_impact_producer.gd` | `c6cabe2fb0f997b2dd05b836989f8c13f9a2151a2b098e4521f3593da9b3e2f6` |
| `src/simulation/impact_event.gd` | `c5b3de433423213dc1365c47d0bc00ffdde9d15dbf9ab81f5acc4507d06eb154` |
| `tools/car_car_impact_lab/validate_jolt_paired_contact_lab.gd` | `e60a900744eb33e50ff862388360ff515541e9960eadb8de1dc517912cc38fb1` |

Capture bounds are six stored cases, 64 samples per case and four events per
case. Oversized documents are refused rather than truncated.

## Limitations

- The two sweeps are ordered and use independent normal-component responses.
  They are not a simultaneous mutual-impulse resolver and do not prove racing
  fairness or momentum-conserving contact behavior.
- Results are deterministic only for repeated identical in-process runs on
  this pinned engine/backend. No cross-platform claim is made.
- Cosmetic publication is validated by state nonmutation and copy isolation;
  cosmetic damage/consumption is not implemented.
- Kinematic `RaceSimulation` and `RaceWorld` are untouched. This evidence does
  not establish contact/recovery/progress/pacing telemetry in a seeded race.
- No exported-platform or release-package validation was performed.
