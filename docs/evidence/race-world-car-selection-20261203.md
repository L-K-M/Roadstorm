# RaceWorld twelve-car human selection evidence

Date: 2026-12-03. Scope: catalog-driven human-car selection in the kinematic
RaceWorld graybox. This is not handling, final-art, M5/M7, platform, export or
release acceptance.

## Implementation

- The main menu populates a car OptionButton from `CarCatalog` in declared
  launch-roster order. Sparrow is the default, stable car IDs are retained as
  metadata, and catalog failure visibly disables car selection and race entry.
- `FlowScene.selected_car_id` is transient presentation state published with
  the existing course selection. Profile and progression state are unchanged.
- RaceWorld loads the selected entry through `CarCatalog`, validates its exact
  source hash and identity, maps the real handling recipe through the committed
  mappers, and uses that tuning for the human participant.
- The human participant ID and input path remain stable. AI remain on Comet,
  Slidewinder and Sparrow.
- Starter selections reuse their committed LOD0 meshes. Reward cars without
  final meshes receive dimension-matched `BoxMesh` grayboxes labeled
  `DIMENSION GRAYBOX - NOT FINAL ART`; no other car's mesh is reused.
- Ownership records human car ID, display name, source SHA-256, tuning source,
  visual kind, dimensions and graybox label.
- The scene retains one course, one simulation, eight cars, one current camera,
  one HUD and zero physics objects, with clean menu teardown.

## Focused lab

```sh
python3 tools/race_world_car_lab/run_validation.py \
  --output-dir work/agents/race-world-car-coordinator --timeout 240
```

Result: exit 0, `status=pass`, 680 checks, 0 failed, twelve human selections and
six negative controls. Engine: `4.7.2.stable.official.ed1daf0bf`.

The runner uses a disposable source snapshot, private TMPDIR/XDG paths, a
private custom `user://` location, bounded commands and the shared Godot lock.
HOME is inherited unchanged. Source and staged input hashes must match.

Each positive case enters through the real menu, advances 180 additional ticks
through RaceWorld's shared fixed-step path, verifies identity/hash/tuning/visual
properties and returns to the real menu. The baseline tick count is recorded
before the manual loop because one automatic physics tick can occur while the
scene is being attached.

| Car ID | Display name | Visual | Width m | Height m | Length m |
| --- | --- | --- | ---: | ---: | ---: |
| `car.sparrow` | Sparrow | starter LOD0 | 1.80 | 1.45 | 3.90 |
| `car.balanced_starter` | Comet | starter LOD0 | 1.85 | 1.25 | 4.10 |
| `car.slidewinder` | Slidewinder | starter LOD0 | 1.95 | 1.30 | 4.40 |
| `car.trailbox` | Trailbox | dimension graybox | 1.83 | 1.52 | 4.05 |
| `car.longshot` | Longshot | dimension graybox | 1.98 | 1.32 | 4.62 |
| `car.meridian` | Meridian | dimension graybox | 1.92 | 1.28 | 4.78 |
| `car.prism` | Prism | dimension graybox | 1.97 | 1.14 | 4.56 |
| `car.rook` | Rook | dimension graybox | 1.90 | 1.46 | 4.52 |
| `car.sandhammer` | Sandhammer | dimension graybox | 2.02 | 1.38 | 4.72 |
| `car.arrowhead` | Arrowhead | dimension graybox | 2.00 | 1.22 | 4.72 |
| `car.thunderbrick` | Thunderbrick | dimension graybox | 1.96 | 1.72 | 4.36 |
| `car.vortex` | Vortex | dimension graybox | 1.96 | 1.26 | 4.50 |

Every case verified the catalog source SHA-256, parsed source identity, real
recipe braking/drag/yaw/curve coefficients, stable human participant, unchanged
AI starter recipes, selected course, roster, camera, HUD, zero physics objects
and complete teardown.

## Negative controls

All six controls passed in the disposable stage:

1. Unknown car ID: explicit `unknown-id`, no fallback simulation or roster.
2. Missing selection: explicit `missing-selection`.
3. Stale source hash: `CarCatalog stale-hash`.
4. Missing source: `CarCatalog source-missing`.
5. Provisional release inclusion: `CarCatalog release-included`.
6. Invalid menu catalog: empty disabled selector, visible failure reason,
   disabled race entry and no scene change.

## Affected regressions

The worker ran each affected regression in the same private candidate stage:

- Race entry: 29 checks, 0 failed.
- Six-course selection: 272 checks, 0 failed.
- Menu profile: 34 checks, 0 failed.

The coordinator independently reproduced the focused 680-check lab; its summary
is `work/agents/race-world-car-coordinator/summary.json`.

The first stock RaceWorld regression then found that starter human selections
stored `car.sparrow` instead of the legacy `sparrow` recipe key, producing a
fourth recipe bucket. Starter keys are now mapped back to `sparrow`, `comet` and
`slidewinder` while full catalog IDs remain in human-car metadata. The corrected
focused lab passes 680 checks in
`work/agents/race-world-car-coordinator-final/summary.json`, and the stock
RaceWorld runner passes again.

The first stock menu-entry render then found the 660 Logical-pixel panel wider
than the 960-pixel viewport at 150% scale. Reducing the panel minimum to 640
logical pixels keeps it exactly within the viewport; all three menu renders and
the injected hidden-entry control now behave as expected.

## Final input hashes

| Path | SHA-256 |
| --- | --- |
| `src/presentation/race_world.gd` | `e4b6b30aca10a07e163dad9e8ee6d5d116d947d2b634c956b836a288d0873bfc` |
| `src/presentation/flow_scene.gd` | `61becc6611069e239af6242a3ad7387cf89a7beb76592b44fbf8d3648687052f` |
| `src/boot/main_menu.gd` | `00a3824b168dc85dbc7ff8b29c5d1320bd3f8c6cfaaefb37337e5e6064b370c8` |
| `scenes/main_menu.tscn` | `220c3d6e54c016087781370f1d638a4ac34aa6f2c81d9fcaf496dc1442f71764` |
| `tools/race_world_car_lab/run_validation.py` | `f0928a2b76a9ff50f2c1003ba7436fc891f260a6961f6f7cfb3cf3c87f87e655` |
| `tools/race_world_car_lab/validate_car_selection.gd` | `2052f466703423baa3d039e6969c013068b5abf2c98666a1d20ed70e6f6c7f66` |
| `tools/race_world_car_lab/README.md` | `eb16be0f046ab7a5cc36f301a7954168ada4cac825cb616c9e90de6c7e45f4f5` |

## Limitations

- Headless deterministic checks use synthetic menu signals and the existing lab
  driver, not human driving or controller input.
- Reward-car boxes are explicit grayboxes, not final art or visual approval.
- No Jolt bodies, contact behavior, handling calibration, audio, saves, rewards,
  four-player split-screen or release packaging was added or verified.
- The twelve launch recipes remain provisional and release-excluded.
