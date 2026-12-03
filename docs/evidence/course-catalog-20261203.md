# Course source catalog evidence, 2026-12-03

## Scope

Added `content/courses/catalog.json` and the strict committed GDScript loader
`src/course/course_catalog.gd`, with a focused Python/Godot lab under
`tools/course_catalog_lab/`.

This is source-catalog evidence only. It is not M7, gameplay, drivability,
visual, final-art, generated-mesh, central asset manifest, RaceWorld, menu or
release acceptance. No release package was built.

## Cohort

The catalog declares exactly the six current source IDs in design order:

| Course ID | Display name | Revision | Status | Release included |
| --- | --- | --- | --- | --- |
| `course.riviera_run` | Riviera Run | `0.1.0` | provisional | false |
| `course.alpine_switchback` | Alpine Switchback | `0.1.0` | provisional | false |
| `course.emerald_rally` | Emerald Rally | `0.1.0` | provisional | false |
| `course.canyon_voltage` | Canyon Voltage | `0.1.0` | provisional | false |
| `course.metro_sunset` | Metro Sunset | `0.1.0` | provisional | false |
| `course.stormpeak_finale` | Stormpeak Finale | `0.1.0` | provisional | false |

Declared order is preserved. Lookup by ID is deterministic and absent IDs
return an empty dictionary. Reordering a valid catalog preserves that new
order without changing ID lookup.

## Exact source hashes

Hashes are SHA-256 over exact file bytes, not canonicalized JSON.

| Source path | SHA-256 |
| --- | --- |
| `content/courses/riviera_run.json` | `036f23bf8ba8665fd812f7ecdcbc336a5c2206b0088f466c4abc3e7971cc89c3` |
| `content/courses/alpine_switchback.json` | `8f98e704f0a2bc2b7b5871f30405fe71b954bb423d755f57e1b6a40139ea8616` |
| `content/courses/emerald_rally.json` | `ac6c6087bc12fe5bd292659b043a3397925594d0b015c066a016f2f56af18cdc` |
| `content/courses/canyon_voltage.json` | `42fdbc7a6a8658095c80eb756a71156b4b3a919bdf0bbc4d8f6546a244526ff6` |
| `content/courses/metro_sunset.json` | `ccf66ee3286da9f63791bda3380646dfccfe42fa77ed3e398bd87ae1c52d705f` |
| `content/courses/stormpeak_finale.json` | `ddb36a903e564592290abdde98aa5ad3de365e2805ce526f5ec01048bafa70ca` |

Catalog SHA-256:
`d466326d4ab8a368065d3d976588db1b3e19dce528030966eb430c981cf90ec5`.

## Implementation

The Python gate rejects duplicate JSON object keys, nonfinite constants,
nonfinite source values, wrong document or entry fields, duplicate IDs or paths,
unknown status, provisional release inclusion, noncanonical source paths,
stale hashes, missing sources, source identity or revision mismatches, and a
current cohort other than the six declared IDs. Source paths must exactly
match `content/courses/<course-id-slug>.json`; absolute paths, traversal and
alternate spellings are refused.

The GDScript loader independently implements strict JSON tokenization and
recursive parsing, including duplicate-key and nonfinite refusal. It validates
the same catalog contract, checks source file SHA-256, source schema/course ID/
revision and finite source values, and returns stable failure codes. Success
and failure both return dictionaries; failures expose no partial entries.

## Commands and results

Initial inspection used read-only commands including:

```sh
git status --short
git show --stat --oneline 47651c5
git ls-tree -r --name-only 47651c5 content/courses
sha256sum content/courses/*.json
godot --version
python3 --version
```

Python was `3.15.2`. Engine version was exactly
`4.7.2.stable.official.ed1daf0bf`. The final coordinator engine binary SHA-256
was `c7cccbf8fb143e34e02fd6521e09be2c2b974f0d5db080b19071c9c570718ccf`.

Final end-to-end command:

```sh
python3 tools/course_catalog_lab/run_validation.py \
  --godot work/agents/coordinator/toolchain-m01/prefix/editor/Godot.app/Contents/MacOS/Godot \
  --timeout 30 --summary-out work/agents/course-catalog-six-coordinator-summary.json
```

Result:

```text
COURSE_CATALOG_LAB_PASS python_checks=12 godot_checks=13 negative_controls=10
```

The runner created a private `work/course_catalog_lab/run-*/source` with only the
minimal lab project, loader, lab script and then-present course sources. It used
private `TMPDIR`, `XDG_CACHE_HOME`, `XDG_CONFIG_HOME` and
`XDG_DATA_HOME` directories. It never wrote the checkout's `.godot/` cache.

The runner then executed these engine commands against that stage:

```sh
<coordinator-engine> --headless --editor --path <stage> --import
<coordinator-engine> --headless --fixed-fps 60 --path <stage> \
  --script res://tools/course_catalog_lab/validate_loader.gd -- \
  --manifest=<run>/cases.json --result=<run>/loader-result.json
```

Both completed successfully. The import log SHA-256 was
`c16a23d15e4b9d37e989989133245d509f57e71bdec339ea870d24cebe8e0fdd`.
The loader log SHA-256 was
`c18e7ad2c06e881f1af21b957c639aa1b8fcb65977d3b1068be84fa84e0d6560`.
The machine-readable six-entry result is
`work/agents/course-catalog-six-coordinator-summary.json`; its private run
directory is `work/course_catalog_lab/run-11qak1mg`.

## Negative controls

All ten negative controls were rejected by both Python and the committed
GDScript loader with the expected primary code:

| Control | Expected code |
| --- | --- |
| duplicate ID | `duplicate-id` |
| stale hash | `stale-hash` |
| path traversal | `source-path` |
| missing entry | `catalog-cohort` |
| unknown status | `status` |
| release-included provisional | `release-included` |
| extra entry field | `entry-fields` |
| missing entry field | `entry-fields` |
| nonfinite number | `invalid-json` |
| duplicate JSON key | `invalid-json` |

Positive controls covered the committed catalog and a reordered valid catalog.
Godot also checked deterministic repeated loads, known and absent ID lookups,
and order preservation after reordering.

## Limitations

- All six source recipes remain provisional and release-excluded.
- The lab validates catalog structure, source identity and exact source bytes.
  It does not establish road drivability, visual quality or distinct layout.
- No independent checkpoint review was performed. Per task instruction, no
  agents were spawned and Git was not mutated.
- Engine checks ran in a disposable project with private caches, not through
  the repository-wide CI driver. Full CI, export and release checks were not
  run.
