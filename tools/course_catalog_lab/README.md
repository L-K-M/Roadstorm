# Course catalog lab

Focused validation for `content/courses/catalog.json` and the committed
`src/course/course_catalog.gd` loader. Standard-library Python and the pinned
Godot engine are the only dependencies. No Git command, export, generated asset,
or shared `.godot/` cache is used.

The catalog lists all six courses in design order: Riviera Run, Alpine
Switchback, Emerald Rally, Canyon Voltage, Metro Sunset and Stormpeak Finale.
(When the lab was written at `47651c5` only four sources existed; the catalog
grew to six on 2026-12-03.)

Run from the checkout root:

```sh
python3 tools/course_catalog_lab/run_validation.py \
  --godot /path/to/Godot --timeout 30
sh tools/course_catalog_lab/run_tests.sh   # Python gate only, no engine
```

In CI (since J41, 2026-12-08) the two halves run separately: `run_tests.sh`
(`run_validation.py --python-only`) in the workflow's standard-library
contract-suites job, and `catalog_lab_entry.gd` as the fast-tier lab
`course_catalog` in `tools/ci/labs.list`. The entry builds the same negative
controls in-engine from the committed catalog and runs the committed loader
in the full project, so it needs no Python stage. `tools/car_catalog_lab` is
wired the same way (`run_tests.sh`, lab `car_catalog`).

`ROADSTORM_GODOT` selects the engine when `--godot` is omitted. The default is
the coordinator's pinned editor under `work/agents/coordinator/toolchain-m01/`.
The runner creates `work/course_catalog_lab/run-*`, copies only the loader, lab,
project settings and actual source files into a disposable stage, and uses
private `HOME`, `TMPDIR`, `XDG_CACHE_HOME`, `XDG_CONFIG_HOME` and
`XDG_DATA_HOME` directories. It refuses an engine whose exact version string
differs from `tools/toolchain/pin/engine.txt`.

The Python gate strictly parses JSON (including duplicate object keys and
nonfinite constants), checks exact catalog and entry fields, current cohort,
source identity, declared order and exact file SHA-256. Godot independently
exercises the committed loader and its strict parser. Both gates run these
negative controls:

- duplicate course ID;
- stale file SHA-256;
- source path traversal;
- missing current entry;
- unknown status;
- release-included provisional content;
- extra and missing entry fields;
- nonfinite number;
- duplicate JSON object key.

Positive checks cover the committed catalog and a reordered valid catalog.
Both preserve declared entry order and provide deterministic lookup by course
ID. A successful run prints `COURSE_CATALOG_LAB_PASS` with check counts.

## Status and release inclusion

Each entry (and each entry of `content/cars/catalog.json`) carries `status`
(`provisional` or `release_ready`) and `release_included` (a boolean). Both
loaders refuse a `provisional` entry that is `release_included`. Nothing else
reads either field, as of `36ff109`:

- the main menu, the local lobby, RaceWorld, EventConfig, the cup catalog and
  the native journey offer and load every catalog entry whatever its status;
- the export presets pack all of `content/`, and neither the export smoke
  inventory (`tools/export_smoke`) nor the release assembler
  (`tools/release_package`) reads the catalogs; their release-inclusion gate
  is the asset registry's `review.release_inclusion`
  (`assets/manifest.json`), a different field;
- labs only exercise the loader rule (this lab, `tools/car_catalog_lab`,
  `race_world_course_selection`, `race_world_car_selection`).

Every entry is `provisional` with `release_included: false`. `provisional` is
accurate: no course or car has passed its milestone gates and nobody has
playtested them. `release_included: false` does not describe what ships: the
GitHub development pre-release `v0.1.0-dev.1` (source `4c1fccf`) contains all
six courses and all twelve cars, under the owner's decisions of 2026-12-07
(`docs/evidence/owner-decisions-20261207.md`: LLM-made content approved for
use, builds published to GitHub Releases as development pre-releases). The
asset registry recorded that approval by setting `release_inclusion: true`
with an owner-approval basis while each review stays pending; the catalogs
were not updated, and their loaders cannot express that state, because
`provisional` plus `release_included` is refused and `release_ready` would
claim acceptance that has not happened.

Recording pre-release inclusion in the catalogs therefore needs a new status
meaning, an owner or coordinator decision. The options are set out in
`docs/evidence/course-catalog-ci-20261208.md` ("Owner decision needed"). Until
then the fields are unchanged, and `catalog_lab_entry.gd` checks that every
entry is still `provisional` and not `release_included`, so a change to those
claims has to touch the lab and its evidence.

## Scope

This is source-catalog evidence only. It does not validate road drivability,
visual quality, final art, mesh generation, gameplay, M7 or release acceptance.
