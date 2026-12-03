# One-car full-Riviera Jolt laboratory evidence

Date: 2026-12-03. Scope: one real Jolt car completing a full Riviera lap through
the committed motor/adapter path. This is not production RaceWorld integration,
eight-car full-race evidence, handling calibration, M1.8/M4.5 acceptance or
release readiness.

## Result

The canonical isolated runner passes 85 checks with zero failures. The car
finishes one complete post-grid lap in 15,507 logical 60 Hz ticks, crosses all
38 ordered gates and reaches 3,607.02704338919 m of post-grid progress. A fresh
world reproduces identical completion, event and pose digests. The separated
negative scenario publishes no events, and the invalid-recipe probe refuses
before creating a world or calling an adapter.

```sh
sh tools/jolt_full_race_lab/run_validation.sh --timeout 600 \
  --capture work/agents/jolt-full-onecar-capture.json
```

Engine: `4.7.2.stable.official.ed1daf0bf`, Jolt Physics.

## Implementation

- One canonical 1.8 x 1.0 x 3.8 m `CharacterBody3D` hull.
- Real Riviera collision baked with 1,024-segment chunks to reduce broadphase
  work while retaining the authored triangle surface.
- One `MotorBodyAdapter.step()` call per logical 60 Hz tick, with four logical
  steps batched per headless physics frame and transform synchronization after
  every step.
- Deterministic lab pure-pursuit controller at 14 m/s target speed and 12 m
  lookahead.
- Explicit frame-table vertical/bank support before each sweep. Support changes
  no forward station, progress, heading or motor state. The 0.90 m hull clearance
  is a laboratory support envelope, not a handling calibration.
- Full-lap completion requires every ordered gate and a valid finish. A
  600-tick no-progress watchdog fails stalled recipes.
- Fresh-world replay requires identical completion, event and pose digests.

## Concrete defects found and corrected

1. The first full-route attempt stopped at 366 m because the hull bottom was
   about 3 mm inside the road collision surface. A direct pose probe identified
   `Collision_road` with an up normal. Raising clearance and adding explicit
   frame-table ground support removed the false floor stop.
2. Clearance 0.56 m then failed the adapter's tick-start overlap guard at 514 m
   on a banked section. Clearance 0.70 m reached 1,869 m; 0.90 m completed the
   lap without a refusal.
3. The initial synchronized eight-car restore loop made full-lap replay
   impractical. Sequential stable-order adapter calls improved throughput, but
   eight-car full laps still sustained only about 13 logical ticks/s. The scope
   was narrowed honestly to one car; the committed eight-car start-span lab
   remains the contact evidence.
4. The invalid-recipe probe called a non-static validator method and failed at
   script load. The pure validator is now static; the probe refuses a seven-car
   recipe with zero worlds and zero adapter calls.

## Measurements

| Measurement | Value |
| --- | ---: |
| Finish tick | 15,507 |
| Ordered gates crossed | 38 |
| Post-grid progress | 3,607.02704338919 m |
| First full-run wall time | about 111 s |
| Replay wall time | about 114 s |
| Negative-control ticks | 300 |
| Checks | 85 |
| Failed checks | 0 |
| Capture bytes | 37,463 |

The capture is `work/agents/jolt-full-onecar-capture.json`.
Its SHA-256 is
`2624b986f16a49ea6427da93b653bee9af93efd3e353279fb4bd4570b54440a9`.

## Input hashes

| Path | SHA-256 |
| --- | --- |
| `tools/jolt_full_race_lab/jolt_full_race_lab.gd` | `9839efe497571bb3bfa5338f53f29344fee5202c63bd71f7ab1d060e3d2912f9` |
| `tools/jolt_full_race_lab/validate_jolt_full_race_lab.gd` | `02896454f10d0db1e0c6e7a523ef77277d0e0a9028a454975f0c28d7e610cdf8` |
| `tools/jolt_full_race_lab/run_validation.sh` | `28baf5207645a6349918b58f94d3c172ed9a1c64c326cca020f34822849cc655` |
| `tools/jolt_full_race_lab/recipe.json` | `1070f7eddd31f0c1a02b38b472e5e61cced2730ff4966c7908e58f826562924b` |
| `tools/jolt_full_race_lab/failure_probe.gd` | `e190a1bad2309f70ef08901b4f788ecc55df28e6e8d873717d4ade84b61663cd` |
| `tools/jolt_full_race_lab/README.md` | `9b57ab64e2507214f0ba0f75a31a61c5eef68ef914828afa17c690129dc9dd12` |

## Limitations

- One car only. Eight-car full-lap performance remains unresolved.
- The 0.90 m support clearance and batched logical steps are laboratory
  mechanics, not production handling or engine-tick evidence.
- No car-car contact occurs in this one-car lab. The separate eight-car
  start-span lab provides real paired-contact evidence, not full-race contacts.
- No production RaceWorld, input, camera, HUD, audio, save, release or central
  manifest code is modified.
- Same-host deterministic replay does not establish cross-platform determinism.
- No human driving, visual/audio review, controller verification, final art or
  release acceptance is claimed.
