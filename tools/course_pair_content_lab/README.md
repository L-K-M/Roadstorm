# Emerald/Metro course-pair content lab

Focused source-content validation for the two owned closed-loop recipes,
`emerald_rally` and `metro_sunset`. This directory and the two course JSON files
are the complete owned deliverable. No central scene, project file, RaceWorld,
manifest, art or release artifact is modified.

`generate_sources.py` now writes only `metro_sunset.json`. The reshaped
Emerald Rally 0.2.0 source comes from
[`tools/course_reshape_lab/`](../course_reshape_lab/generate_reshaped_courses.py);
this lab still validates it.

## Run

From the repository root:

```sh
python3 tools/course_pair_content_lab/validate_source.py
python3 tools/course_pair_content_lab/run_validation.py --timeout 120
```

The runner defaults to the coordinator's pinned Godot binary. Override it with
`--godot /path/to/Godot` or `ROADSTORM_GODOT`. It creates a private disposable
source tree and private `TMPDIR`, `XDG_CACHE_HOME`, `XDG_CONFIG_HOME` and
`XDG_DATA_HOME` under `work/course_pair_content_lab/`. It inherits `HOME`
unchanged. Only the project shell, `src/`, `scenes/`, this lab, the two course
recipes and the starter car recipes are copied. No Git command is run.

The runner verifies the exact pinned engine version from
`tools/toolchain/pin/engine.txt`, imports privately, then runs each course
validator twice in separate bounded Godot processes. Each process also repeats
sampling, baking, progress and clearance within itself. The runner requires the
same derived hashes in both independent processes. Logs, exact command argument
vectors, working directories, timeouts, return codes, input hashes and
`summary.json` remain in the printed run directory.

## Checks

The unchanged `validate_source.py` checks exact source keys and types, finite
vectors, the authored 15/19 closed spans, the 9–20 m design width band, +/-12
degree bank band, cohort surfaces, feature metadata, target lengths, topology
distinctness and a bounded dense-sampling layout screen.

`validate_course_pair_content_lab.gd` uses the committed `RoadSourceDocument`,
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
  independent regeneration, and identical hashes across runner processes.

Gates are lab-authored through the existing progress option: start at zero,
then fixed 80 m stations away from the grid approach, with a midpoint inserted
if the final gap would exceed 100 m. The final gate is the exact course end.
This keeps generated checkpoints out of the 31 m closed-grid occupancy zone
without changing any source schema.

## Negative controls

All controls use Emerald Rally, not Alpine Switchback.

| Control | Authoritative check |
| --- | --- |
| Nonclosed geometry | Shared parser parses the mutated open document; cohort closed flag rejects it |
| Duplicate gate stations | Emerald `CourseProgress` returns `duplicate_gate` |
| Invalid cohort surface ID | Shared parser and sampler accept route-local `moon-dust`; cohort allowlist rejects it |
| Missing start grid | Emerald `CourseProgress` with zero rows returns `bad_grid` |

The shared source schema intentionally treats surface IDs as route-local. The
cohort allowlist is an additional content rule, not a claim about that schema.

## Canonical hashes

Godot derived hashes are SHA-256 of `JSON.stringify(value, "", false, true)`,
which sorts dictionary keys and preserves full precision. Scene hashes include
both the baker's stable digest and the canonical full scene dictionary. Source
text is also hashed. Python file hashes are SHA-256 of exact file bytes; the
source gate's canonical document digest uses sorted compact JSON and a trailing
newline. The runner records both input byte hashes and derived hashes.

## Limits

This is source-content evidence, not M7, handling, visual or release acceptance.
It does not drive a car, measure lap pace, prove handling or curvature
suitability, inspect rendered art, check illegal intersections, test runtime
occupancy, or verify platform/controller behavior. Static clearance uses
existing generated scenery bounds, not final authored landmark placement. The
Python nonlocal separation is a coarse layout screen, not an intersection
proof. No final art, export package or release manifest is generated.
