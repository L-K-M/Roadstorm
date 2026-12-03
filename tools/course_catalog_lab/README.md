# Course catalog lab

Focused validation for `content/courses/catalog.json` and the committed
`src/course/course_catalog.gd` loader. Standard-library Python and the pinned
Godot engine are the only dependencies. No Git command, export, generated asset,
or shared `.godot/` cache is used.

The checkout at `47651c5` contains **four**, not six, course source recipes.
The catalog therefore contains Riviera Run, Alpine Switchback, Canyon Voltage
and Stormpeak Finale. The two missing six-course targets are not invented.

Run from the checkout root:

```sh
python3 tools/course_catalog_lab/run_validation.py \
  --godot /path/to/Godot --timeout 30
```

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

This is source-catalog evidence only. It does not validate road drivability,
visual quality, final art, mesh generation, gameplay, M7 or release acceptance.
