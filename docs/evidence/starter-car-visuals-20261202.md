# Starter-car visual mesh candidates evidence

Date: 2026-12-02 UTC  
Task: `ca363899-7b2a-4d8e-a9ee-bb433ffb2cd9`  
Scope: M5.2 original visual mesh candidates for Comet, Slidewinder and Sparrow.

This is technical candidate evidence only. It is not visual approval, release
approval or M5 acceptance.

## Implemented artifacts

- Editable original recipes: `assets/cars/starter/{comet,slidewinder,sparrow}/visual_recipe.json`.
- Engine-loadable flat-shaded OBJ LOD0/LOD1/LOD2 files and four-slot MTL files
  under each car directory.
- Asset manifest: `assets/cars/starter/manifest.json`.
- Deterministic standard-library generator and regression tests:
  `tools/car_visual_lab/generate.py`, `tools/car_visual_lab/test_generator.py`.
- Pinned-Godot headless importer/validator, strict OBJ refusal parser, software
  proof renderer, failure probe and frozen-source runner under
  `tools/car_visual_lab/`.

No handling recipes, physics, collision shapes, contact proxies or project
scenes were modified. Git was not mutated.

## Silhouettes and frame

| Car | Authored silhouette | Declared L x W x H | Wheelbase |
| --- | --- | --- | --- |
| Comet | Balanced wedge with a low nose and centred cabin | 4.10 x 1.85 x 1.25 m | 2.55 m |
| Slidewinder | Boxy rally body with a rear wing | 4.40 x 1.95 x 1.30 m | 2.70 m |
| Sparrow | Compact rounded hatch with a tall tapered cabin | 3.90 x 1.80 x 1.45 m | 2.50 m |

All recipes use metres, forward `-Z`, up `+Y`, and origin
`ground_projection_of_axle_midpoint`. Wheel centres are placed at half the
committed wheelbase forward/rear of that origin. The documented bounds
tolerance is 0.01 m. Every imported LOD passed the bounds/origin check; the
largest observed declared-size deviation was 0.004 m from OBJ decimal rounding.

## Actual geometry counts

All targets were met. Counts below are imported Godot triangle counts and
match the manifest and strict source parse.

| Car | LOD0 triangles | LOD1 triangles | LOD2 triangles | LOD0 material triangles |
| --- | ---: | ---: | ---: | --- |
| Comet | 2,268 | 832 | 284 | body 1,016; glass 40; tire 960; trim 252 |
| Slidewinder | 2,304 | 868 | 296 | body 1,028; glass 40; tire 960; trim 276 |
| Sparrow | 2,268 | 832 | 284 | body 1,016; glass 40; tire 960; trim 252 |

Target ranges were 1,500-3,000, 600-1,000 and 150-300 triangles. Each mesh has
four material surfaces: `body`, `glass`, `tire` and `trim`. The manifest records
per-LOD material counts, vertex counts, bounds, byte counts and SHA-256 hashes.

## Exact commands and results

Generator regression tests:

```sh
python3 -m unittest discover -s tools/car_visual_lab -p 'test_*.py' -v
```

Result: 4 tests passed in 0.250 s. The tests cover counts, bounds, hashes,
deterministic recipe/output bytes, distinct silhouettes, the Slidewinder-only
wing and dimension-mismatch refusal.

Regeneration:

```sh
python3 tools/car_visual_lab/generate.py \
  --repo-root . \
  --output assets/cars/starter
```

Result:

```text
Comet: LOD0=2268, LOD1=832, LOD2=284
Slidewinder: LOD0=2304, LOD1=868, LOD2=296
Sparrow: LOD0=2268, LOD1=832, LOD2=284
```

Pinned-Godot lab:

```sh
tools/car_visual_lab/run_validation.sh \
  --godot /opt/homebrew/bin/godot \
  --project . \
  --work-root work/agents/ca363899-7b2a-4d8e-a9ee-bb433ffb2cd9/car-visual-lab \
  --timeout 180 \
  --keep-scratch
```

Result on the final source set:

```text
[car-visual-lab] engine 4.7.2.stable.official.ed1daf0bf
[car-visual-lab] running generator regression tests
[car-visual-lab] regenerating twice
[car-visual-lab] summary checks=369 failed=0 proof_artifacts=4
CAR_VISUAL_LAB_PASS run_dir=/Volumes/PaseoData/TrueNAS/paseo-home/workspace/Roadstorm/work/agents/ca363899-7b2a-4d8e-a9ee-bb433ffb2cd9/car-visual-lab/run.EpJndh
```

The 369 checks comprise 101 checks for each car plus manifest and refusal
checks. They verify real Godot OBJ imports, finite vertices, finite unit
normals, nondegenerate triangles, Godot clockwise winding against outward
normals, material surfaces, counts, bounds, origin, LOD monotonicity, source and
generator hashes, and deliberate missing/corrupt/wrong-winding refusals.

The runner also verified:

- two regenerations were byte-identical;
- regenerated files matched committed assets byte-for-byte;
- the deliberate failure probe exited rc 3 as required;
- no engine `ERROR`, `SCRIPT ERROR`, `FATAL` or parse-error line occurred;
- Python reported `4 tests ... OK`.

Structured summary:
`work/agents/ca363899-7b2a-4d8e-a9ee-bb433ffb2cd9/car-visual-lab/run.EpJndh/summary.json`

## Hashes

| Record | SHA-256 |
| --- | --- |
| Generator `tools/car_visual_lab/generate.py` | `116c74032ec9aab5c2f8030a340638fc64cab5ebeaa64bcfa6d166b5dbc5fc2f` |
| Asset manifest `assets/cars/starter/manifest.json` | `2066830da8ee2a5ff60871c19fb611045bdd127ce227657830a7600513ce284f` |
| Contact sheet PNG | `3a49106fbf8d49540d514fc196e529bf4986ea9e38a71f09055cd424ad3d8e03` |

The asset manifest itself records the handling-recipe, visual-recipe, MTL and
OBJ hashes for every car and LOD. Its `review.technical` field records the
passing 369-check pinned-Godot lab result; `review.visual` remains
`pending_coordinator_review`.

Hosted strict CI exposed 36 OBJ import warnings because the MTL files used `Ka`
ambient terms that Godot ignores in PBR. The generator and all three MTL files
now omit `Ka`; the manifest was regenerated and the four generator tests still
pass. This changes material provenance hashes only, not geometry or the proof
images.

## Proof artifacts

Ignored proof directory:

```text
work/agents/ca363899-7b2a-4d8e-a9ee-bb433ffb2cd9/car-visual-lab/run.EpJndh/proof/
```

- `contact_sheet.png`: four columns (`front_three_quarter`, `side`,
  `rear_three_quarter`, `top`) and three rows in manifest car order.
- `car_balanced_starter_turntable_00.png` through `_07.png`.
- `car_slidewinder_turntable_00.png` through `_07.png`.
- `car_sparrow_turntable_00.png` through `_07.png`.
- `proof_manifest.json`: view/row mapping, frame paths and limitations.

The renderer rasterizes triangles from Godot-imported LOD0 `ArrayMesh`
surfaces. It uses a fixed directional light, ambient shading and the four
recipe colors. It does not render generator-side substitute geometry.

### Coordinator proof review

The coordinator inspected the contact sheet and representative side-profile
turntable frames for all three cars. Comet reads as a low balanced wedge,
Slidewinder as a boxy rally car with a visible rear wing, and Sparrow as a
compact rounded hatch. The three silhouettes and colors are distinguishable,
and no obvious missing surface, gross normal inversion or clipping appears in
the supplied views.

This is a limited static software-proof review. It does not approve final
materials, paints, decals, damage states, animation, in-engine lighting,
split-screen readability, performance or M5 acceptance.

## Limitations

- The contact sheet and turntables are software-rasterized technical proofs,
  not in-engine scene screenshots, performance measurements or visual approval.
- The coordinator review above is limited to the supplied static software proof;
  final in-engine visual review remains open.
- No textures, decals, alternate paints, damage states, detachable parts,
  wheel animation, suspension animation or engine audio are included.
- No collision shapes, contact proxies, handling changes, physics authority or
  scene integration were created.
- The source handling recipes remain provisional. These meshes inherit their
  declared dimensions but do not freeze or validate driving behavior.
- The manifest has `release_inclusion: false`. No M5 acceptance or release
  readiness is claimed.
