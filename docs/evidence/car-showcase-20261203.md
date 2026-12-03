# Starter-car showcase evidence

Date: 2026-12-03. Scope: standalone presentation-only showcase for the actual
Comet, Slidewinder and Sparrow starter OBJ imports. This is not M5 acceptance,
in-race visual approval or release readiness evidence.

## Implementation

- `scenes/car_showcase.tscn` instantiates the standalone `Node3D` scene.
- `src/presentation/car_showcase.gd` loads all nine committed OBJ resources
  directly, creates three display stands, selects exactly one visible LOD per
  car, rotates each stand on a 24-second deterministic period and renders cyan
  visible-mesh bounds.
- A fixed camera, two directional lights, environment lighting, labels and
  keyboard controls provide framing and visible telemetry. Separate title,
  per-car bounds, LOD/status and control labels have explicit non-overlapping
  regions at 1600x900. The UI reports LOD, visible triangle total, recursive
  scene node count and per-car bounds.
- The scene contains no collision shapes, collision objects, physics bodies,
  handling queries or game-scene dependencies.
- `tools/car_showcase_lab/` contains a private-project pinned-Godot runner,
  headless contract validator, deliberate failure probe, graphical proof
  renderer, telemetry-layout assertion and usage documentation.

## Exact validation command

```sh
tools/car_showcase_lab/run_validation.sh \
  --godot /opt/homebrew/bin/godot \
  --project . \
  --work-root work/car_showcase_lab \
  --timeout 180 \
  --keep-scratch
```

Result:

```text
[car-showcase-lab] engine 4.7.2.stable.official.ed1daf0bf
CAR_SHOWCASE_LAB_PASS run_dir=/Volumes/PaseoData/TrueNAS/paseo-home/workspace/Roadstorm/work/car_showcase_lab/run.4ihKIA
```

`result.json` records 104 checks, 0 failures and deliberate failure-probe exit
3. The graphical renderer also checked four telemetry label rectangles at
1600x900: zero intersections and a 13 px minimum vertical gap. Import, headless
validation and graphical proof logs contain no engine error or warning lines.
The private-cache run did not mutate Git or the checkout's `.godot/` cache.

Additional static checks:

```sh
sh -n tools/car_showcase_lab/run_validation.sh
git diff --check -- src/presentation/car_showcase.gd scenes/car_showcase.tscn tools/car_showcase_lab docs/evidence/car-showcase-20261203.md
```

Both exited 0.

## Measured geometry and scene counts

All bounds below are local mesh bounds in metres from the imported LOD0
ArrayMeshes. Imported float32 coordinates agree with the manifest within its
0.01 m tolerance.

| Car | LOD0 triangles | Bounds min | Bounds max |
| --- | ---: | --- | --- |
| Comet | 2268 | (-0.925, 0, -2.052) | (0.925, 1.25, 2.052) |
| Slidewinder | 2304 | (-0.975, 0, -2.202) | (0.975, 1.3, 2.202) |
| Sparrow | 2268 | (-0.9, 0, -1.952) | (0.9, 1.45, 1.952) |

| Car | LOD0 / LOD1 / LOD2 triangles |
| --- | --- |
| Comet | 2268 / 832 / 284 |
| Slidewinder | 2304 / 868 / 296 |
| Sparrow | 2268 / 832 / 284 |

The instantiated scene has 35 recursive nodes including its four-label UI, and
6840 visible triangles at LOD0. Every car/LOD combination resolves to its corresponding
`res://assets/cars/starter/<car>/<car>_lod<N>.obj` imported resource and has four
surfaces named `body`, `glass`, `tire` and `trim`.

## Proof artifact

- Coordinator copy: `work/car_showcase_lab/proof.png`
- Run copy: `work/car_showcase_lab/run.4ihKIA/proof.png`
- PNG: 1600x900, 179510 bytes
- SHA-256: `161b6f2f708d9182c7120bdd76797f4fcf6f73043f66744204ded99519fdce0e`

The proof is rendered by Godot 4.7.2's graphical Compatibility renderer from the
actual scene at LOD0, four seconds on the turntable, after two rendered frames.
Before saving, the renderer asserts that the title, bounds, LOD/status and
controls fit inside the viewport safe area, do not intersect and have at least
8 px between vertically adjacent rectangles. It is a fixed still, not a
turntable video.

## Review status

- Coordinator review: the corrected proof was inspected. All three imported
  cars are distinct and readable, the display stands are framed cleanly, and
  the four telemetry regions do not overlap. This is a limited static review,
  not in-race visual, performance, accessibility or release approval.

## Limits

- Final in-race visual approval remains open; the supplied still has only the
  limited coordinator review recorded above.
- No handling, collision, contact proxy, physics, game scene or project setting
  was changed.
- Materials are the original four flat OBJ MTL colors. No textures, decals,
  paint variations, damage states or animated parts were added.
- Only the pinned macOS Godot binary and Compatibility renderer were exercised.
  No export, other renderer, other platform, performance, accessibility or
  gameplay validation was performed.
- The proof camera and turntable timing are provisional showcase framing, not a
  claim about in-race camera quality or vehicle readability.
- No M5 acceptance or release inclusion is claimed.
