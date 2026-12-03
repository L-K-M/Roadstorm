# Starter-car showcase lab

Pinned-Godot validation of `scenes/car_showcase.tscn`. The scene loads all nine
committed OBJ imports directly and selects one visible LOD per car. It is
presentation-only: stands and floor are meshes, with no collision shapes,
physics bodies, handling code or game-scene dependencies.

## Run

From the repository root:

```sh
tools/car_showcase_lab/run_validation.sh \
  --godot /opt/homebrew/bin/godot \
  --project . \
  --work-root work/car_showcase_lab \
  --timeout 180 \
  --keep-scratch
```

The runner requires Godot `4.7.2.stable.official.ed1daf0bf`, copies frozen
sources into an ignored `work/` directory, imports with a private `.godot`
cache, runs the headless validator and deliberate failure probe, then renders a
graphical PNG. It never mutates Git or the live checkout cache. The work root
must be under the checkout's ignored `work/` tree.

The scene can also be opened directly from an imported Roadstorm project:

```sh
godot --path . res://scenes/car_showcase.tscn
```

That interactive command is not part of the isolated runner and would use the
project's import cache.

## Controls and checks

- `1`, `2`, `3`: select LOD0, LOD1, LOD2; `B`: bounds; `Space`: pause; `R`: reset.
- Turntable period is 24 seconds, with fixed per-stand phase offsets.
- Telemetry separates the title, per-car visible-mesh bounds, LOD/status and
  controls into four labels with explicit vertical spacing.
- Headless checks cover real resource paths, four imported MTL surfaces per
  mesh, finite vertices, manifest triangle counts and bounds, exactly one
  visible LOD per car, strict triangle monotonicity, deterministic rotation,
  bounds toggling, labels and the absence of collision nodes.
- The graphical proof asserts that all four telemetry labels fit inside the
  1600x900 safe area, do not intersect and retain at least 8 px vertical
  spacing.
- `failure_probe.gd` deliberately expects four cars instead of three and must
  exit 3.
- `render_proof.gd` renders the real scene at 1600x900 using the graphical
  Compatibility renderer after two rendered frames at a fixed pose.

## Output

```text
work/car_showcase_lab/run.*/summary.json
work/car_showcase_lab/run.*/result.json
work/car_showcase_lab/run.*/proof.png
work/car_showcase_lab/run.*/proof-layout.json
work/car_showcase_lab/run.*/validator.log
work/car_showcase_lab/run.*/failure-probe.log
```

The latest successful run copies its proof to
`work/car_showcase_lab/proof.png` and records its SHA-256 and telemetry-layout
assertions in `result.json`. See
`docs/evidence/car-showcase-20261203.md` for measured results and limits.

## Limits

The proof is one fixed in-engine still, not visual approval, performance
measurement, M5 acceptance or in-race validation. Materials remain the four
original flat OBJ MTL colors. The lab does not test exports, other renderers,
other platforms, accessibility, performance or gameplay integration.
