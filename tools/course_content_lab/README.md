# Course content expansion lab

Focused source-content validation for three additional closed-loop recipes:
Alpine Switchback, Canyon Voltage and Stormpeak Finale. This directory and the
three course JSON files are the complete owned deliverable. Riviera and central
scene/project files are not modified.

## Run

From the repository root:

```sh
python3 tools/course_content_lab/validate_source.py
python3 tools/course_content_lab/run_validation.py --timeout 120
```

The runner defaults to the coordinator's pinned Godot binary. Override it with
`--godot /path/to/Godot` or `ROADSTORM_GODOT`. It creates a private disposable
source tree and private cache under `work/course_content_lab/`, copies only the
project shell, source scripts, starter car recipes, the three owned courses and
this lab, verifies the engine version, imports privately, then checks one course
per bounded Godot process. No Git command is run. Logs and `summary.json` remain
in the printed run directory for inspection.

## Checks

`validate_source.py` uses only the Python standard library. It checks exact
source keys, types, finite vectors, one closed span per knot (23, 23 and 27
after the 0.2.0 reshape), unique section IDs, the
9–20 m design width band, +/-12 degree bank band, and the cohort surface
allowlist (`asphalt`, `concrete`, `gravel`). The shared Godot source parser treats
surface IDs as route-local strings; the cohort allowlist is an additional
content rule and rejects `moon-dust` as a negative control.

`validate_course_content_lab.gd` uses the real `RoadSourceDocument`,
`RoadArcSampler`, `RoadTransportFrame`, `CourseSceneBaker`, `CourseProgress` and
`CourseClearance` components. For each recipe it verifies:

- parsed closed source, one section per knot, known surfaces at source and
  sampled frames, and explicit scenery exclusion guidance on the start span;
- deterministic 2 m uniform sampling and closed transport;
- complete scene-description baking without instantiating a scene;
- ordered unique gates at no more than 100 m spacing, one closed progress wrap,
  eight generated on-table start-grid slots and reset anchors;
- all three starter-car grid, anchor, gate and generated-scenery clearance;
- identical canonical frame, scene, progress and clearance hashes after an
  independent regeneration from the same source.

Gates are lab-authored through the existing progress option: start at zero,
then fixed 80 m stations away from the grid approach, with a midpoint inserted
if the final gap would exceed 100 m. The final gate is the exact course end.
This keeps generated checkpoints out of the 31 m closed-grid occupancy zone
without changing any source schema.

Negative controls are distinctive:

| Control | Authoritative check |
| --- | --- |
| Nonclosed geometry | Python cohort gate and explicit Godot closed flag check |
| Duplicate gate stations | Godot `CourseProgress` returns `duplicate_gate` |
| Invalid surface ID | Python/Godot cohort allowlist rejects `moon-dust` |
| Missing start grid | Godot `CourseProgress` with zero rows returns `bad_grid` |

## Canonical hashes

The Python source hash is SHA-256 of UTF-8 JSON with sorted keys, compact
separators, ASCII escaping and one trailing newline. Godot derived hashes use
JSON with sorted keys and full precision; scene hashes include both the baker's
stable digest and the canonical full scene dictionary. Hash values and input
file byte hashes are recorded in the runner summary and evidence document.

## Limits

This is source-content evidence, not M2.7 or M7 acceptance and not final visual
or design approval. It does not drive a car, measure lap pace, prove handling or
curvature suitability, inspect rendered art, check illegal intersections, test
runtime occupancy, or verify platform/controller behavior. Static clearance
uses existing generated scenery bounds, not final authored landmark placement.
No final art, export package or release manifest is generated.
