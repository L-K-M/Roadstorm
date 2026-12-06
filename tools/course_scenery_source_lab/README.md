# Course scenery source lab

Checks for the `roadstorm.course_scenery.v1` recipes and the strict loader
`src/course/course_scenery_source.gd`. No rendering, physics, scene tree or
Git mutation is involved.

```sh
python3 tools/course_scenery_source_lab/run_validation.py \
  [--project DIR] [--godot BIN] [--work-root DIR] [--timeout S] \
  [--lock FILE | --no-lock] [--summary-out FILE] [--keep-scratch]
```

## Stage

When `--project` is the top level of a Git work tree, the runner exports the
committed `HEAD` for only these paths:

- `src/course`
- `content/courses`
- `docs/GAME_DESIGN.md`

It then overlays this job's owned paths from the working tree, so other
agents' uncommitted files are never staged. Any other directory, such as a
frozen snapshot, is copied as is.

A minimal `lab_project.godot` becomes the stage's `project.godot`. `HOME`,
`TMPDIR` and `XDG_*` point at private directories inside the run directory,
which is deleted unless `--keep-scratch` is given.

Each engine call is bounded by `timeout` (default 300 s). By default the
runner waits up to 600 s for the coordinator lock
`work/agents/coordinator/godot-test.lock` when it exists. `--no-lock` skips
the lock; the runner still runs one engine process at a time.

## Steps

1. Run `schemas/course/validate_course_scenery.py` on the staged recipes, then
   the 33-test unittest suite.
2. Check the engine version against `tools/toolchain/pin/engine.txt`, then
   import the stage.
3. Run `validate_course_scenery_source_lab.gd` twice in separate processes.
   Both runs must pass. Their recipe and resolution hashes must match each
   other, and every recipe hash must equal the independent Python hash.
4. Run `failure_probe.gd`. It must exit 3 and report exactly its one
   deliberate failure after a real in-corridor control is refused.

The run prints `COURSE_SCENERY_SOURCE_LAB_PASS` and exits 0. A failed check
exits 1. A missing input or engine exits 2.

## Validator cases

- **`six_course_cohort`:** each recipe parses and resolves, lists three set
  pieces and uses only section-keyed stations. No committed recipe emits a
  warning since the Metro Sunset 0.2.0 reshape, whose tight `07_docks_right`
  now turns about 86 degrees. A control adds a decision point on Metro's
  straight expressway and requires exactly one `decision_geometry_weak`
  warning naming that section. Sign placements are complete. The resolved
  gates and grid are accepted by `CourseProgress.build_progress` on the
  closed frame table.
- **`determinism`:** canonical text and hashes are stable, independent of key
  order, and unaffected by mutating returned copies.
- **`schema_loader_parity`:** the schema's keys, enums, override option keys
  and spectacle kind/mode table equal the loader's constants. The override
  generators are `CourseSceneBaker` option keys.
- **`negative_controls`:** 49 refusals, each checked against its stable code.
  They include:
  - unknown keys at the top level, in records and in generator options;
  - out-of-range fractions, offsets, stations and braking warnings;
  - in-corridor landmarks, including a footprint that reaches another stretch
    of road;
  - an overhead landmark that is too low or off the road;
  - in-corridor spectacles;
  - stale references;
  - backward and too-short ranges;
  - duplicate IDs and set-piece rule violations;
  - conflicting overrides and overlapping zones;
  - sign-policy coverage, order and direction errors;
  - grid and gate errors;
  - strict-text violations;
  - bad inputs.
- **`reshape_and_stale_references`:** renaming a road section produces a
  `stale_reference` refusal that lists all 8 references to it. Scaling the
  road by 5 % with a new revision still resolves, with
  `road_revision_changed`, and the beach anchor moves with its section.

This is recipe-contract and loader evidence only. It is not landmark art,
spectacle runtime, rendering, sightline review, or M5.1 or M7.4 acceptance.
