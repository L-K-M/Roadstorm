# Course content expansion lab

Focused source-content validation for the closed-loop course recipes. The lab
began with Alpine Switchback, Canyon Voltage and Stormpeak Finale; since J41
(2026-12-08) its cohort (`courses.json`) is all six catalog courses, in catalog
order: Riviera Run, Alpine Switchback, Emerald Rally, Canyon Voltage, Metro
Sunset and Stormpeak Finale. The CI lab registry (`tools/ci/labs.list`) runs one
course per engine process as `course_content_<course>` in the extended tier.

## Run

From the repository root:

```sh
python3 tools/course_content_lab/validate_source.py
python3 tools/course_content_lab/run_validation.py --timeout 120
```

`run_tests.sh` runs the standard-library source gate alone (`python3 -I -B
validate_source.py`); the workflow's contract-suites job runs it on every push
and `tools/ci/contracts.list` marks it required.

The runner defaults to the coordinator's pinned Godot binary. Override it with
`--godot /path/to/Godot` or `ROADSTORM_GODOT`. It creates a private disposable
source tree and private cache under `work/course_content_lab/`, copies only the
project shell, source scripts, starter car recipes, the cohort courses and
this lab, verifies the engine version, imports privately, then checks one course
per bounded Godot process. No Git command is run. Logs and `summary.json` remain
in the printed run directory for inspection.

## Checks

`validate_source.py` uses only the Python standard library. It checks exact
source keys, types, finite vectors, one closed span per knot (18 to 27 knots
across the six courses), unique section IDs, finite widths and banks, the
9–20 m design width band, +/-12 degree bank band, and the cohort surface
allowlist (`asphalt`, `concrete`, `gravel`). The finiteness check comes first
because Python's `json` accepts `NaN`, `Infinity` and `-Infinity`, and a NaN
compares false against any band. The shared Godot source parser treats
surface IDs as route-local strings; the cohort allowlist is an additional
content rule and rejects `moon-dust` as a negative control.

`validate_course_content_lab.gd` uses the real `RoadSourceDocument`,
`RoadArcSampler`, `RoadTransportFrame`, `RoadStripBaker`, `CourseSceneBaker`,
`CourseProgress`, `CourseClearance` and `CourseValidator` components. For each
recipe it verifies:

- parsed closed source, one section per knot, known surfaces at source and
  sampled frames, and explicit scenery exclusion guidance on the start span;
- deterministic 2 m uniform sampling and closed transport;
- complete scene-description baking without instantiating a scene;
- ordered unique gates at no more than 100 m spacing, one closed progress wrap,
  eight generated on-table start-grid slots and reset anchors;
- all three starter-car grid, anchor, gate and generated-scenery clearance;
- identical canonical frame, scene, progress and clearance hashes after an
  independent regeneration from the same source;
- every `CourseValidator` contract (stations, seam closure, strip-bake
  integrity, road and overhead clearance for the largest 4.8 x 2.2 x 1.8 m car
  envelope with the 1 m margin, gates, runoff and reset anchors) on the closed
  road strip, with the same gate stations; a fresh strip bake and validation
  of the independently regenerated table must give identical strip-summary
  and validation hashes. The validator also lists seven contracts a frame table
  cannot carry (`CourseValidator.UNCHECKED_CONTRACTS`: self-crossings,
  scenery in driving space, tunnel, bridge and scenery overhead, live anchor
  occupancy, barriers, M2.7 quality gates, open runoff); the lab records only
  that count. Generated-scenery clearance is the `CourseClearance` check
  above; rhythm is `tools/course_rhythm_lab`.

Gates are lab-authored through the existing progress option: start at zero,
then fixed 80 m stations away from the grid approach, with a midpoint inserted
if the final gap would exceed 100 m. The final gate is the exact course end.
This keeps generated checkpoints out of the 31 m closed-grid occupancy zone
without changing any source schema, and it is the policy RaceWorld uses for
races (`RaceWorld._progress_options`). With a uniform 100 m gate spacing instead,
`CourseValidator` refuses Alpine Switchback, Emerald Rally and Metro Sunset
because a gate falls inside the start-grid car span.

Negative controls are distinctive:

| Control | Authoritative check |
| --- | --- |
| Nonclosed geometry | Python source gate (`validate_source.py`) refuses it |
| Duplicate gate stations | Godot `CourseProgress` returns `duplicate_gate` |
| Invalid surface ID | Python source gate's cohort allowlist rejects `moon-dust` |
| Missing start grid | Godot `CourseProgress` with zero rows returns `bad_grid` |
| Gate inside the start grid | Godot `CourseValidator` with a uniform 100 m gate spacing returns `gate_in_grid` |
| NaN bank | Python source gate refuses `bank_deg` as not a finite number |
| NaN width | Python source gate refuses `width_m` as not a finite number |

The Godot lab also lists the nonclosed and invalid-surface controls, but it
only checks that the mutated dictionaries differ from the source; no Godot
parser or validator refuses them there (the shared parser accepts route-local
surface IDs). The Python gate is the one that refuses them. For the committed
courses, the Godot lab's own closed-flag and per-section surface checks apply.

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
