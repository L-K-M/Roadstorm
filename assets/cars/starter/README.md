# Starter-car visual mesh candidates

Original visual-only candidates for Comet, Slidewinder, Sparrow, Trailbox
and Longshot. These files do not participate in handling, collision, contact
proxies, physics or project scenes. The committed starter and reward-A handling
recipes remain the sole source for declared dimensions and coordinate frame.

## Layout

Each car directory contains:

- `visual_recipe.json`: editable original body-section, cabin, wheel, light,
  material and LOD parameters;
- `<car>_lod0.obj`, `<car>_lod1.obj`, `<car>_lod2.obj`: flat-shaded engine-ready
  visual meshes;
- `<car>.mtl`: four simple original material definitions.

`manifest.json` records source, generator and output SHA-256 hashes, actual
triangle/material counts, bounds, target ranges, provenance and review limits.
The declared bounds tolerance is 0.01 m. All meshes use metres, forward `-Z`, up
`+Y`, and origin `ground_projection_of_axle_midpoint`.

## Regenerate

From the repository root:

```sh
python3 tools/car_visual_lab/generate.py \
  --repo-root . \
  --output assets/cars/starter
```

The generator is deterministic and uses only Python's standard library. It
refuses dimension/frame mismatches and triangle counts outside the authored
target ranges. Visual recipes and mesh/material outputs are original CC0-1.0
candidates; generator code remains under the repository Unlicense.

## Validate and render proof

```sh
tools/car_visual_lab/run_validation.sh \
  --godot /path/to/pinned/Godot \
  --project . \
  --work-root work/car_visual_lab \
  --timeout 180 \
  --keep-scratch
```

The runner verifies Godot `4.7.2.stable.official.ed1daf0bf`, runs generator
regression tests, regenerates twice, compares committed bytes, imports the real
OBJ files in a private project, checks finite vertices/normals, winding,
bounds, counts, hashes, LOD monotonicity, measured axle/contact geometry and
deliberate refusals, then writes a contact sheet and eight-pose turntable
sequences under the ignored work tree. Trailbox and Longshot dimensions link to
`content/cars/rewards_a/`; the three starter outputs remain byte-identical.

See `docs/evidence/starter-car-visuals-20261202.md` for measured results and
limitations. No visual approval or M5 acceptance is claimed.
