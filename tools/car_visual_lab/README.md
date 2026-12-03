# Starter-car visual laboratory

Bounded original-mesh generation and pinned-Godot validation for the M5.2
starter-car visual candidates. This tool never changes handling recipes,
collision shapes, contact proxies, physics or project scenes.

## Files

| File | Role |
| --- | --- |
| `generate.py` | Deterministic standard-library OBJ/MTL/manifest generator |
| `test_generator.py` | Generator regression tests for counts, bounds, hashes, determinism and refusals |
| `lab_project.godot` | Minimal private Godot project used by the runner |
| `obj_contract.gd` | Strict OBJ source parser and missing/corrupt/winding refusal checks |
| `proof_renderer.gd` | Software rasterizer over Godot-imported `ArrayMesh` surfaces |
| `validate_car_visual_lab.gd` | Headless import, geometry, manifest, LOD and proof validation |
| `failure_probe.gd` | Deliberate wrong-expectation control that must exit rc 3 |
| `run_validation.sh` | Frozen-source/private-cache pinned-Godot runner |

## Run

From the repository root:

```sh
python3 -m unittest discover -s tools/car_visual_lab -p 'test_*.py' -v

tools/car_visual_lab/run_validation.sh \
  --godot /path/to/pinned/Godot \
  --project . \
  --work-root work/car_visual_lab \
  --timeout 180 \
  --keep-scratch
```

`--work-root` must resolve under the repository's ignored `work/` tree. The
runner requires the exact engine version `4.7.2.stable.official.ed1daf0bf`. It
uses a private project and private `.godot` cache; it does not mutate Git or the
live checkout cache.

## Checks

The validator checks:

- manifest schema, provenance and explicit pending-review status;
- handling recipe, visual recipe, generator, MTL and OBJ SHA-256 hashes;
- committed dimensions, wheelbase and `-Z`/`+Y` frame against the real handling
  recipes;
- strict OBJ parsing and Godot import of all nine real files;
- finite vertices, finite unit normals, nondegenerate triangles and Godot
  clockwise winding against outward normals;
- imported surface/material names and actual triangle counts;
- XYZ bounds and ground/axle-midpoint origin within 0.01 m;
- four imported tire quadrants with measured axle centers, diameters, outer X
  positions and ground contacts against declared geometry;
- LOD0/LOD1/LOD2 target ranges and strict triangle monotonicity;
- deliberate missing, corrupt and wrong-winding refusals;
- nonblank contact-sheet and turntable PNGs written from imported LOD0 meshes.

The runner also requires the deliberate failure probe to exit 3, rejects engine
error lines, verifies the structured summaries, and confirms byte-identical
regeneration twice and against committed assets.

## Outputs

A successful run prints `CAR_VISUAL_LAB_PASS` and leaves logs, summaries and
proofs under its run directory:

```text
work/car_visual_lab/run.*/summary.json
work/car_visual_lab/run.*/proof/contact_sheet.png
work/car_visual_lab/run.*/proof/proof_manifest.json
work/car_visual_lab/run.*/proof/<car>_turntable_00.png ... _07.png
```

The contact sheet has four columns (`front_three_quarter`, `side`,
`rear_three_quarter`, `top`) and twelve rows in manifest car order. The turntable
uses eight yaw poses around `+Y` with a fixed front-three-quarter camera.

## Limits

- Proof images use a deterministic software rasterizer, fixed directional light,
  ambient shading and four flat colors. They are not an in-engine scene,
  screenshot, performance measurement or visual approval.
- No textures, paints, decals, damage states, detachable parts, collision,
  physics, handling or gameplay integration are created.
- The manifest remains a visual-candidate record with release inclusion false.
- No M5 acceptance is claimed.
