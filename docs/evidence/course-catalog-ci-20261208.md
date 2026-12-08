# Six-course contract coverage in CI and the catalog refresh (J41)

Worked on `git archive` snapshots of `659240a`, then rebased onto `36ff109`
("Render spectacles on the other five courses"). After the round-1 review it
was rebased onto `4a4e8f0` (`424717d`, the CI flake fix that raised
`grip_drift_full` to 3600 s, then the `0.1.0-dev.2` version bump), which
changes no `src/`, catalog or course file. Every result below is on
`4a4e8f0` unless it names an earlier commit. Pinned Godot
4.7.2.stable.official.ed1daf0bf headless on macOS arm64 (shared host), each
scratch tree with its own `config/name`, private `TMPDIR` and `XDG_*`
directories. PLAN T09 ("Six courses validate; required features mapped to
route intervals; deliberately broken fixtures fail"), M2.7 and M9; state
review row J41.

## Summary

- Every catalog course now has the same per-course T09 lab row,
  `course_content_<course>` (extended tier): source parse, closed frame,
  scene bake, gates, grid, reset anchors, starter-car clearance and, new, the
  eight `CourseValidator` contracts on the closed road strip. Before, the
  rows existed for Alpine Switchback, Canyon Voltage and Stormpeak Finale
  only, and `CourseValidator` ran on a real course only for Riviera Run. All
  six courses pass; no course fails a contract.
- The course and car catalog labs are in CI for the first time: their
  in-engine halves as fast-tier rows `course_catalog` and `car_catalog`, their
  standard-library Python gates (`run_tests.sh`) in the contract-suites job.
  The six-course scenery recipe suite `schemas/course/run_tests.sh` and the
  course content source gate (`tools/course_content_lab/run_tests.sh`), which
  no CI job ran, join the contract-suites job too.
- Catalog fields: `status` and `release_included` gate no menu, build or
  release step. The development pre-release `v0.1.0-dev.1` shipped all six
  courses and twelve cars with `release_included: false`. Recording that
  truthfully needs a new status meaning, so it is left to the owner (see
  "Owner decision needed"); the data is unchanged and documented as it is.
- Player-visible "graybox" wording is gone, and the Join / Practice car
  buttons, which named the wrong car for each ID, now match the catalog.
- No gameplay change: the four race trace chains equal the expected `659240a`
  values (spectacle commit `36ff109` recorded them unchanged). They were
  measured on `36ff109` plus the change; every `src/` file is byte-identical
  on `4a4e8f0` plus the change, so they were not rerun.

## Coverage audit, per course

T09 aspects and the CI rows that check them. "fast" runs on every push and
pull request; "ext" is the nightly extended tier (five shards); "suite" is the
standard-library contract-suites job; "-" means no CI row checks it.

Before (`659240a`):

| aspect | Riviera | Alpine | Emerald | Canyon | Metro | Stormpeak |
| --- | --- | --- | --- | --- | --- | --- |
| source, closed frame, gates, grid, anchors | fast `riviera` | ext `course_content` | ext `course_pair_content` | ext `course_content` | ext `course_pair_content` | ext `course_content` |
| scene bake and starter-car clearance | ext `course_scene_baker`, `course_clearance` | ext `course_content` | ext `course_pair_content` | ext `course_content` | ext `course_pair_content` | ext `course_content` |
| `CourseValidator` (seam closure, strip bake, road/overhead clearance, gates, runoff, anchors) | fast `riviera` | - | - | - | - | - |
| road rhythm and tagged features | fast `course_rhythm`, `course_reshape_rhythm` | same | same | same | same | same |
| scenery recipe: loader | fast `course_scenery_source`, `course_reshape_scenery` | same | same | same | same | same |
| scenery recipe: schema suite `schemas/course` | - | - | - | - | - | - |
| road source gate `validate_source.py` (keys, width and bank bands, surface allowlist) | - | - | - | - | - | - |
| catalog entry rules and negative controls | - (implicit loads; ext `race_world_course_selection` refusals) | same | same | same | same | same |
| RaceWorld start, recovery, wrong way | fast `race_start` | same | same | same | same | same |
| RaceWorld build and lap | ext `race_world_course_selection`, `play_check`, `race_world_budget_inventory` | same | same | same | same | same |

After (this change, on `4a4e8f0`):

| aspect | Riviera | Alpine | Emerald | Canyon | Metro | Stormpeak |
| --- | --- | --- | --- | --- | --- | --- |
| source, closed frame, gates, grid, anchors | fast `riviera`, ext `course_content` | ext `course_content` | ext `course_content`, `course_pair_content` | ext `course_content` | ext `course_content`, `course_pair_content` | ext `course_content` |
| scene bake and starter-car clearance | ext `course_content`, `course_scene_baker`, `course_clearance` | ext `course_content` | ext `course_content`, `course_pair_content` | ext `course_content` | ext `course_content`, `course_pair_content` | ext `course_content` |
| `CourseValidator` | fast `riviera`, ext `course_content` | ext `course_content` | ext `course_content` | ext `course_content` | ext `course_content` | ext `course_content` |
| road rhythm and tagged features | unchanged (fast, six courses) | | | | | |
| scenery recipe: loader | unchanged (fast, six courses) | | | | | |
| scenery recipe: schema suite `schemas/course` | suite | suite | suite | suite | suite | suite |
| road source gate `validate_source.py` | suite | suite | suite | suite | suite | suite |
| catalog entry rules and negative controls | fast `course_catalog`, suite | same | same | same | same | same |
| RaceWorld rows | unchanged | | | | | |

The broken-fixture part of T09 is covered as follows:

- `course_content` on Alpine refuses duplicate gate stations
  (`duplicate_gate`), a missing start grid (`bad_grid`) and, new, a gate
  inside the start grid (`gate_in_grid`).
- The Python source gate (`tools/course_content_lab/run_tests.sh`, in the
  contract-suites job since round 1) refuses nonclosed geometry and an
  invalid surface ID on Alpine. `course_content` also lists these two
  controls, but it only checks that the mutated dictionaries differ from
  the source; no Godot parser or validator refuses them, so they are not
  refusals.
- The `course_validator` and `riviera` fixtures (fast) and `course_rhythm`'s
  broken fixtures (fast) cover the rest. `course_rhythm`'s own failure probe
  still runs only through its wrapper, outside CI.

Not changed and still outside these rows: `CourseValidator` lists seven
contracts a frame table cannot carry, for every course (self-crossings,
scenery in driving space, tunnel, bridge and scenery overhead, live anchor
occupancy, barriers, M2.7 quality gates, open runoff). Generated-scenery
clearance (`CourseClearance`) and rhythm (`course_rhythm`) cover parts of
that; self-crossings, authored overhead geometry and barriers have no check,
and only the RaceWorld rows drive a lap.

## What changed

- `tools/course_content_lab`: cohort (`courses.json`) is the six catalog
  courses in catalog order. Each course also bakes the closed road strip and
  runs `CourseValidator` with RaceWorld's gate stations (80 m, midpoint before
  a gap over 100 m), the default largest car envelope (4.8 x 2.2 x 1.8 m) and
  1 m margin; all eight contracts must pass. The repeat bakes a fresh strip
  from the independently regenerated table and validates it again; the
  strip-summary and validation hashes must match. The strip summary holds
  counts and segment metadata, not the mesh vertices or collision faces,
  so the repeat checks those, not full geometry. New negative control on
  Alpine: a uniform 100 m gate spacing is refused with `gate_in_grid`.
  README updated.
- `tools/course_catalog_lab/catalog_lab_entry.gd`,
  `tools/car_catalog_lab/catalog_lab_entry.gd` (new): registry entries that
  run the committed loaders on the committed catalogs and on the runners'
  negative controls, built in-engine, plus a check that every entry is still
  `provisional` and not `release_included`. The car entry stages its
  nonfinite-source control in the lab's private `user://`. The car runner's
  `1e999` overflow control stays Python-only: the engine prints an "Exponent
  too high" warning for it, which `--strict-warnings` would fail.
- `tools/course_content_lab/run_tests.sh` (new): runs the existing
  standard-library source gate `validate_source.py` with `python3 -I -B`.
  That gate already refused nonclosed geometry and invalid surface IDs, but
  no CI job ran it.
- `run_validation.py --python-only` and `run_tests.sh` in both catalog labs:
  the Python gate and its controls without the engine. The course runner
  now creates its `work/` stage only after the Python controls pass, so
  `--python-only` writes nothing.
- `tools/ci/labs.list`: rows `course_catalog`, `car_catalog` (fast, 120 s),
  `course_content_emerald_rally`, `course_content_metro_sunset`,
  `course_content_riviera_run` (extended, 600 s); the "not registered" note
  for the two catalog labs is updated. The workflow's extended-tier comment
  states the new timeout sums and the hosted estimate.
- `.github/workflows/ci.yml` contract-suites job: `schemas/course`,
  `tools/course_catalog_lab`, `tools/car_catalog_lab` and
  `tools/course_content_lab` suites; `tools/ci/contracts.list` lists the four
  as `required`. `tools/ci/tests/run_tests.sh` now requires all eleven
  suites the job runs (before: five, without `tools/car_recipe_schema`,
  which `contracts.list` marks required, and the release package suite), and
  in a new case every `required` suite script in `contracts.list`. A suite
  counts only as a whole line of the job's loop, so a path in a comment no
  longer satisfies the check. The suite list in `tools/ci/README.md` is
  updated.
- The statements that T09 "is not implemented" (`contracts.list`, `ci.sh`
  inventory note, workflow inventory job, `tools/ci/README.md`,
  `docs/SETUP.md`) now say where T09 checks run and that `validate` still
  validates no content.
- Player-visible copy (see "Menu copy").
- Loader doc comments and `tools/course_catalog_lab/README.md` ("Status and
  release inclusion") describe what the catalog fields do and do not gate.

## Run times and timeouts

Registry run on `4a4e8f0` plus this change,
`ci.sh labs --tier fast,extended --registry <the nine new and changed rows>`:

| row | tier | timeout | checks | `ci.sh labs` time |
| --- | --- | --- | --- | --- |
| `course_catalog` (new) | fast | 120 s | 37 | 0 s |
| `car_catalog` (new) | fast | 120 s | 65 | 1 s |
| `ui_flow` (changed) | fast | 120 s | 222 (217 before) | 2 s |
| `course_content_riviera_run` (new) | extended | 600 s | 1970 | 39 s |
| `course_content_alpine_switchback` (changed) | extended | 600 s | 2206 (2192 before) | 42 s |
| `course_content_emerald_rally` (new) | extended | 600 s | 1925 | 32 s |
| `course_content_canyon_voltage` (changed) | extended | 600 s | 2232 (2220 before) | 43 s |
| `course_content_metro_sunset` (new) | extended | 600 s | 2086 | 38 s |
| `course_content_stormpeak_finale` (changed) | extended | 600 s | 2178 (2166 before) | 41 s |

All nine passed with the runner proof (244 s of lab time, 268 s for the
command). The three existing `course_content` rows took 40 to 42 s on base
`4a4e8f0` through `ci.sh labs`. Each `course_content` row gains 12 checks
(strip bake, validator acceptance, eight contracts, strip and validation
repeat hashes); Alpine gains two more for the new negative control. The
first hand-back on `36ff109`, without the strip repeat, took 31 to 43 s per
row.

Direct runs on `659240a` plus this change (one engine process per course,
before the `gate_in_grid` control was added): Riviera 37 s, Alpine 39 s,
Emerald 29 s, Canyon 42 s, Metro 37 s, Stormpeak 43 s. Hosted run
47971110805 (`5abeeb2`) took 84, 88 and 68 s for the existing Alpine, Canyon
and Stormpeak rows. The new rows take the siblings' 600 s: about 7x the
expected hosted time. The catalog rows run in about a second; 120 s is the
fast-tier default.

## Shard split

`ci.sh labs --tier extended --shard k/5 --list`, weights are the sums of
registry timeouts:

| shard | `4a4e8f0` rows | timeout sum | with J41 rows | timeout sum |
| --- | --- | --- | --- | --- |
| 1 | 17 | 9120 s | 17 | 9420 s |
| 2 | 18 | 9000 s | 19 | 9420 s |
| 3 | 19 | 9000 s | 20 | 9420 s |
| 4 | 20 | 9000 s | 21 | 9420 s |
| 5 | 21 | 9060 s | 21 | 9300 s |

Base `4a4e8f0` already includes `grip_drift_full` at 3600 s (`424717d`); it
sits in shard 1 in both trees. The six `course_content` rows land in shards
2 (Alpine, Emerald), 3 (Metro), 4 (Riviera) and 5 (Canyon, Stormpeak).

Adding three 600 s rows re-balances the longest-processing-time split: 81 of
the 95 existing rows change shard. Every row still runs exactly once (CI
self-test cases 125 to 128). On the hosted durations of run 47971110805
(`5abeeb2`, which has all 95 base rows) the shards hold 18 to 45 minutes of
lab time after the change (17 to 43 before), the new rows estimated at 88 s
each. The timeout sums rise from 150 to 152 minutes to 155 to 157 minutes,
well inside the 300-minute job limit.

## Catalog fields: what they gate, and the decision

Every course and car catalog entry carries `status` (`provisional` or
`release_ready`) and `release_included`. On `4a4e8f0` (unchanged since
`36ff109`):

| consumer | reads `status` / `release_included`? |
| --- | --- |
| main menu, local lobby, RaceWorld, EventConfig, cup catalog, native journey | no: every catalog entry is offered and loaded |
| export presets | no: `all_resources` packs `content/` whole |
| export smoke inventory, release assembler | no: their release gate is the asset registry's `review.release_inclusion` |
| `release_gates.json` | no |
| loaders (`CourseCatalog`, `CarCatalog`) and their Python twins | only the rule "a provisional entry cannot be release-included" |
| labs | the catalog labs and `race_world_course_selection` / `race_world_car_selection` exercise that rule |
| docs | evidence of 2026-12-03 calls the entries "provisional and release-excluded" |

All 18 entries are `provisional` with `release_included: false`, and the two
catalog files are byte-identical in `4c1fccf`, the source of the GitHub
development pre-release `v0.1.0-dev.1` (catalog SHA-256 `df8f3f73...` and
`d51eeb56...`). That pre-release ships all six courses and twelve cars (its
release notes say so; its native launch checks load the packed catalog).
`4a4e8f0` prepares `0.1.0-dev.2` with the same catalog bytes; it is not
tagged yet, and when it is published it ships the same entries.

- `provisional` is accurate: no course or car has passed M7, and no human
  has played them.
- `release_included: false` is not what shipped. The owner decisions of
  2026-12-07 approve LLM-made content for use and publish builds to GitHub
  Releases as development pre-releases. The asset registry applied that by
  setting `release_inclusion: true` with an owner-approval basis while each
  review stays pending. The catalogs were not updated and cannot be: their
  loaders refuse `provisional` plus `release_included`, and `release_ready`
  would claim milestone acceptance that the evidence does not show.

Decision taken here: no catalog data or rule changes. The fields are
documented as they are (loader doc comments,
`tools/course_catalog_lab/README.md`), the new catalog lab rows check that
every entry is still `provisional` and not `release_included`, so changing
either claim has to touch the lab and its evidence, and the menu no longer
shows text about them.

## Owner decision needed

Choose how the catalogs record development pre-release inclusion:

1. **Mirror the asset registry (recommended for consistency).** Catalog
   schema v2 adds a per-entry `release_basis` (`null`, or
   `{"kind": "owner_approval", "date": "2026-12-07", "record":
   "docs/evidence/owner-decisions-20261207.md"}`). `release_included: true`
   requires `release_ready` or an owner-approval basis; Python gates also
   require the record file. All 18 entries become `release_included: true`
   on the 2026-12-07 basis and stay `provisional`. Touches both loaders, both
   Python validators, both catalogs, the catalog labs and the two RaceWorld
   refusal labs; the catalog file digests move (no committed file pins them;
   the labs print them).
2. **Keep the data, narrow the meaning.** `release_included` means "cleared
   for a finished, non-pre-release build". Optionally the release assembler
   gets a blocker, allowed only for `DEVELOPMENT_PRERELEASE`, while any
   packed catalog entry is not `release_included`, so the field gates the
   finished release for real.
3. A new `status` value such as `development` that implies pre-release
   inclusion. Smaller than option 1, but it mixes the maturity and inclusion
   axes.

## Menu copy

| where | before | after |
| --- | --- | --- |
| Join / Practice screens, subtitle (`flow_scene.gd`) | "Playable graybox Practice vertical slice - not full M5.3/M5 acceptance" | "Driving Lab Practice. Development build: handling, art and sound are not final." |
| Join / Practice car selection, info | "... The current DriveLab keeps its graybox mesh and handling; ..." (false: since the Practice recipe mapping, DriveLab drives with the selected car's handling) | "Choose a starter car. The Driving Lab drives with its handling and draws it as a plain box." |
| Join / Practice car buttons | "Comet (car.sparrow)", "Slidewinder (car.balanced_starter)", "Sparrow (car.slidewinder)" | "Sparrow (car.sparrow)", "Comet (car.balanced_starter)", "Slidewinder (car.slidewinder)" |
| main menu course status on a good catalog (hidden label) | "Six provisional graybox courses. Not release-included." | empty |
| RaceWorld status for the frame before the menu returns | "MAIN MENU\nRace graybox closed" | "MAIN MENU\nRace closed" |

The car-button names were a bug: `CAR_NAMES` listed the starters in another
order than `CARS`. `ui_flow` gained checks that each starter button names the
catalog display name of the ID it selects and that no visible flow text says
"graybox". On `659240a` code the new lab failed 4 of 222 checks (the three
buttons, and one check that listed both graybox strings); with the fix it
passed 222 of 222 (and 222 of 222 on `36ff109`, against 217 checks before).
Internal names (`RaceGrayboxButton`, `GamePlaceholder`, the DriveLab
`GrayboxMesh` node, comments) are unchanged.

## Moved digests

- Catalog files: none. `content/courses/catalog.json` (`df8f3f73...`) and
  `content/cars/catalog.json` (`d51eeb56...`) are unchanged, so the
  catalogs' `file_sha256` pins, the `catalog_sha256` the labs print and
  `race_world_course_selection`'s marker value do not move. No committed
  file pins either catalog digest (searched the whole tree for both).
- Fast tier, every 64-hex digest each lab prints (the method of
  `work/agents/cv3/compare_hashes.py`) on `4a4e8f0` against `4a4e8f0` plus
  the change: all 127 digests of the 126 common labs are identical;
  `course_catalog` and `car_catalog` are new (each prints its catalog's
  `catalog_sha256`, the unchanged values above).
- `course_content` (three existing rows, both trees through `ci.sh labs`):
  the six existing hashes per course (source document, frame table, scene,
  canonical scene, progress, clearance) are identical. Each row adds two:
  `strip_summary_sha256` (new in round 1) and `validation_sha256`, whose
  values did not move between the first hand-back and round 1, because the
  repeat change does not alter the first bake or validation.

  | course | `strip_summary_sha256` | `validation_sha256` |
  | --- | --- | --- |
  | Riviera (new row) | `a1704681...` | `35c4fd8e...` |
  | Alpine | `41237be6...` | `9c027a15...` |
  | Emerald (new row) | `e1e3f59a...` | `3a946873...` |
  | Canyon | `8cb96f83...` | `bfdb8913...` |
  | Metro (new row) | `deac5139...` | `0e4fef34...` |
  | Stormpeak | `a01da953...` | `9ed853b7...` |
- Source files whose bytes changed and that labs could hash: the two loader
  scripts (doc comments only; the catalog labs' Python runners print
  `loader_sha256`, not pinned), `flow_scene.gd`, `main_menu.gd`,
  `race_world.gd` (one string each). No release package, content hash or
  regeneration pin covers them; the next release archive's digests will
  differ as for any source change.
- Race traces: unchanged (below).

## Checks and results

On `4a4e8f0` plus this change unless noted; pinned Godot 4.7.2, macOS
arm64. Rows marked "round 0" ran on the first hand-back (`36ff109` or
`659240a` plus the change); the files they cover did not change in round 1.

| check | result |
| --- | --- |
| `ci.sh labs --tier fast,extended --registry` (nine new and changed rows) | PASS, 9 of 9, runner proof pass, 244 s of lab time |
| the same three existing `course_content` rows, `ui_flow` and four other fast rows on base `4a4e8f0` | PASS, 8 of 8 |
| `ci.sh labs --tier fast`, base `4a4e8f0` | PASS, 118 of 118, 236 s |
| `ci.sh labs --tier fast`, with the change | PASS, 120 of 120, 238 s |
| printed digests, fast base vs change | 127 of 127 identical in the 126 common labs; only the two new labs added |
| `ci.sh all` (import, validate with the contract inventory and tooling self-test, test) | PASS, 47 of 47 checks, 925 s |
| `tools/ci/tests/run_tests.sh` (inside `ci.sh all`) | PASS, 345 of 345 cases, including "the contract-suites job runs all eleven listed suites" (240), "... every required suite script in contracts.list" (241) and the shard partition cases on the real 98-row registry (125 to 128) |
| `ci.sh labs --tier extended --shard k/5 --list`, both trees | split above |
| the eleven contract suites as the workflow lists them, `python3` 3.15.2 | all PASS; release package suite 70 tests and all seven mutation probes detected (169 s) |
| the ten suites other than the release package, `python3` 3.13.18 | all PASS (hosted runners use 3.12) |
| `tools/course_content_lab/run_tests.sh` mutants | see "Review (round 1)" |
| self-test contract-suites block mutants | see "Review (round 1)" |
| strip-repeat mutant | see "Review (round 1)" |
| `tools/course_catalog_lab/run_validation.py` (Python and Godot), round 0 | `COURSE_CATALOG_LAB_PASS python_checks=12 godot_checks=13 negative_controls=10` |
| `tools/car_catalog_lab/run_validation.py` (Python and Godot), round 0 | `CAR_CATALOG_LAB_PASS python=17 godot=24 entries=12` |
| `ui_flow` with the new checks on `659240a` code, round 0 | FAIL 4 of 222 (the regression), then PASS 222 of 222 with the fix |
| catalog lab mutants (scratch copy of `659240a` plus the change), round 0 | loader without the provisional rule: `course_catalog` FAIL 1 of 37, `car_catalog` FAIL 1 of 65; first car entry set to `release_ready` and included: `car_catalog` FAIL 3 of 65 |

Race traces (`work/agents/cv6/seat_trace_probe.gd`, scratch tree root):

| run | chain |
| --- | --- |
| `solo 5400` | `fe43ed06e2a7a4dec059ebb14b2036391daf9266a56674ec3fcf25f62bc3c164` |
| `solo 3600 jolt` | `5942ca53ac5c66f055401714a0cd1912256d1763afad645666bc4e93ec4adf2c` |
| `local 3600` | `abb5aa62883797a7571a7841ece1caaa6ee9cd9099bbf90c258949f1229465fd` |
| `local 1800 jolt` | `2f48b9cafa5731a2670da9cb149f3cc11409e91b37c36315ac5adcf562aeed13` |

All four equal the expected `659240a` chains. Measured on `36ff109` plus the
change (round 0); `src/` is byte-identical on `4a4e8f0` plus the change.

Engine warnings: the fast runs printed 14 (base) and 13 (change) lab
warning lines, plus one accepted import line each. The only difference is an
`ObjectDB instances were leaked at exit` line in `audio_playback` on base,
and that line moves between labs from run to run. `ui_flow` prints the
game's own "Explicit READY is required before race start." warning in both
trees. `ci.sh all` printed 2 lines, ObjectDB leaks in two untouched tests.
The new labs print no warning. `ci.sh all` was not run on the base tree.

## Review (round 1)

Two independent reviews of the first hand-back (diff SHA-256
`59ab2c6d...`, on `36ff109`), StepFun and DeepSeek, both passed with minor
findings only. Triage:

| finding | from | triage |
| --- | --- | --- |
| The validation repeat reused the same table and strip bake, so it proved validator determinism but not deterministic strip baking. | StepFun, DeepSeek | Applied. The repeat bakes a fresh strip from the independently regenerated table and validates it again; the lab compares the strip-summary hash (new check "deterministic strip bake") and the validation hash. |
| This evidence overstated Alpine's nonclosed and invalid-surface controls: the Godot lab only inspects mutated dictionaries. | StepFun | Applied both ways. The wording is narrowed here and in the lab README. The Python gate that does refuse both, `validate_source.py`, now runs in the contract-suites job as the required `tools/course_content_lab/run_tests.sh`. It is standard-library only, takes under a second, needed no code change, and puts the design bands and surface allowlist of all six courses in CI. |
| The self-test said "eight required suites" while the job runs ten, and did not enforce `tools/car_recipe_schema`, which `contracts.list` marks required. | DeepSeek | Applied. The self-test requires all eleven suites the job now runs and, in a new case, every `required` suite script in `contracts.list`. A suite counts only as a whole line of the job's loop. |

Declined: none. The reviewers' other notes confirmed the change.

Evidence that the new checks can fail:

- Source gate, scratch copy of the change: clean copy rc 0 (six courses,
  both Python controls detected). Metro section 2 set to `moon-dust`: rc 1,
  `metro_sunset: section 2 invalid surface_id`. Canyon set to
  `closed: false`: rc 1, `canyon_voltage: nonclosed geometry in closed-loop
  cohort`. Stormpeak source removed: rc 1, `FileNotFoundError`.
- Self-test: the contract-suites block of the new `run_tests.sh` (its exact
  lines, with a stub logger) against mutated copies of the workflow and
  `contracts.list`. Unmutated: 3 of 3 cases pass.
  `tools/car_recipe_schema/run_tests.sh` removed from the loop: both suite
  cases fail. `tools/course_content_lab/run_tests.sh` turned into a comment:
  both fail. An extra `required` suite row that the job does not run: the
  `contracts.list` case fails. No `required` suite rows: the `contracts.list`
  case fails. The same block from `4a4e8f0` passes the
  `car_recipe_schema` removal.
- Strip repeat: a scratch copy of the lab whose repeat bakes the strip
  with 32 segments per chunk instead of 64, run on Metro Sunset, failed 2 of
  2086 checks: "deterministic strip bake" and "deterministic course
  validation". The real lab cannot be made to fail without nondeterminism
  in `RoadStripBaker`, which this change does not touch.

## Review (round 2)

StepFun and DeepSeek reviewed the rebased and revised change on
`4a4e8f0` (records: `review/implementation/course-catalog-ci-step-20261208.md`,
`review/implementation/course-catalog-ci-deepseek-20261208.md`). Both passed
with minor findings only, the second minor-only round, so review stops here.

- Applied (StepFun): the strip-summary hash covers counts and segment
  metadata, not mesh vertices or collision faces; the wording above says so.
- Declined (StepFun, DeepSeek): the self-test's whole-line rule does not
  accept a quoted suite path. The workflow quotes none, and a quoted path
  would fail the self-test, not pass it.
- Declined (DeepSeek): `run_validation.py --python-only` prints a fixed
  `entries=12` label; the loader validation is the check.
- Deferred (StepFun): `validate_source.py` lets a `bank_deg` of `NaN` through,
  because `abs(NaN) > 12` is false. The Godot lab still refuses a nonfinite
  bank; a finite check and a control are a follow-up.

## Limits

- Hosted runners have not run the new rows; times above are local except
  the cited hosted durations of the three existing `course_content` rows.
- `course_content` proves the source-level contract per course. It does not
  check tunnels, bridges or scenery overhead, self-intersections or a driven
  lap, and it is no M2.7, M7 or release acceptance.
- The catalog fields still say `release_included: false` for content that a
  published development pre-release contains; that needs the owner decision
  above.
- The Join / Practice select screen still shows catalog IDs next to the car
  names and the heading "Select starter identity"; only wrong or stale text
  was changed.
- New shell scripts must be committed executable
  (`tools/course_catalog_lab/run_tests.sh`,
  `tools/car_catalog_lab/run_tests.sh`,
  `tools/course_content_lab/run_tests.sh`); the workflow runs them with
  `bash`, so the mode does not affect CI.
