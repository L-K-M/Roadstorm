# DeepSeek v4 pro review rounds, six-course CI coverage and catalog (2026-12-08)

## Round 1

Findings (all minor; no important findings).

- MINOR — tools/course_content_lab/validate_course_content_lab.gd:237-240: the
  validation "repeat" hash calls `CourseValidator.validate(table, strip["bake"],
  options)` twice on the same bake object. It proves `CourseValidator.validate`
  is deterministic, but unlike the frame/scene/progress/clearance hashes above
  (which regenerate `_table(document, true)` / `_bake` from source) it does not
  re-bake the strip, so non-determinism inside `RoadStripBaker.bake_closed_strip`
  would not be caught here. Acceptable, weaker guarantee; no change required.
- MINOR — tools/ci/tests/run_tests.sh:2640-2653 vs .github/workflows/ci.yml:767-777:
  the self-test asserts "eight required suites", but the job actually runs ten;
  `tools/car_recipe_schema/run_tests.sh` (a `required` contracts.list entry) and
  `tools/release_package/run_tests.sh` are outside the enforced list. Pre-existing
  imprecision (the old "five" also omitted car_recipe_schema); "required" is now
  slightly misleading but no check is weakened.

Verified correct (no action needed):

- CAR_NAMES fix is right: `flow_scene.gd:18-19` maps car.sparrow->"Sparrow",
  car.balanced_starter->"Comet", car.slidewinder->"Slidewinder", matching
  content/cars/catalog.json display_name for each ID; ui_flow_lab:399-419 now
  checks each button against the catalog name and rejects visible "graybox" text.
- No player-visible "graybox" copy remains in the touched files: main_menu.tscn
  `RaceGrayboxButton` shows "Quick Race"; remaining hits are internal node names,
  comments and a `graybox_label` meta (not a Label). `_course_status` empty on the
  good-catalog path (main_menu.gd:262) and "Race closed" (race_world.gd:3419).
- Catalog data is unchanged: base vs source catalogs byte-identical; SHA-256
  df8f3f73.../d51eeb56... match the evidence, and no committed file pins either
  digest.
- Loader doc comments are truthful: `release_included`/`status` are read only by
  the two loaders and the race_world_*_selection labs (grep confirms); export uses
  all_resources; the "provisional cannot be release-included" rule is the sole gate.
- course_content: `_progress_options` (validate_course_content_lab.gd:105-117) is
  byte-equivalent to RaceWorld._progress_options (race_world.gd:1182-1194); the
  eight CONTRACT_IDS and DEFAULT_CAR_ENVELOPE_M 4.8x2.2x1.8 / 1.0 m margin match
  course_validator.gd. The gate_in_grid negative control asserts ok=false AND
  code_name=="gate_in_grid", so it is not vacuous and fails loudly if the bake or
  validator breaks. Cohort (courses.json) is all six courses in catalog order.
- New catalog lab rows are well-formed for ci.sh (7-field format, empty args,
  marker `^CHECKS_TOTAL=[1-9][0-9]* CHECKS_FAILED=0$` rejects a 0-check pass), and
  shard balancing (longest-processing-time on timeouts, ci.sh:1921-1929) weights
  the three 600 s rows; contract-suites self-test, contracts.list `required`
  entries and the +x run_tests.sh files all match. run_validation.py `--python-only`
  early-returns before staging for course (nothing written) and after the controls
  for car; the car nonfinite-source control (mass_kg->NaN) is staged under user://
  only, never res://.

Evidence is accurate and not overclaiming: catalog digests, check-count deltas
(+11 per course, +13 Alpine, +5 ui_flow = 217->222), "152-154 min" timeout sums and
the explicit Limits / Owner-decision sections all check out against code.

VERDICT: PASS

## Round 2

### Findings

No important findings. The three round-1 items are correctly addressed and
verified by inspection plus a live `awk`+`sed`+`grep` extraction against the
real workflow (no Godot/build/network run).

Minor:

- `tools/ci/tests/run_tests.sh:2642-2643` — the whole-line suite rule
  (`sed -n 's/^[[:space:]]*\([A-Za-z0-9_./-]*\.sh\)[[:space:]]*\\\{0,1\}$/\1/p'`)
  is robust to indentation but not to quoting: it only matches an *unquoted*
  whole-line path. A future quoted `".../run_tests.sh" \` in the loop would
  drop that line and fail the self-test loudly (fail-closed, never a false
  pass). Acceptable for the current format; worth a comment if quoting is ever
  adopted.
- `tools/car_catalog_lab/run_validation.py:118` — the `--python-only` summary
  hardcodes `entries=12` rather than deriving it from the loaded catalog. The
  real check is the loader validation; the literal is only a label, so this is
  cosmetic.
- Evidence `docs/evidence/course-catalog-ci-20261208.md:299-317` — the exact
  shard assignments and "81 of the 95 existing rows change shard" cannot be
  reproduced here (running `ci.sh labs --shard` is out of scope). The
  comment's arithmetic is self-consistent: 9420 s = 157 min, 9300 s = 155 min,
  matching "155 to 157 minutes"; base sums 9000-9120 s = 150-152 min.

### Verified

- Self-test whole-line rule: extracting `_contract_block` from the real
  `ci.yml` contract-suites job yields exactly the 11 loop paths; `grep -qxF`
  matches all 11 `_need_suite` entries and the 5 `required` `.sh` rows from
  `contracts.list` (car_recipe_schema, schemas/course, the two catalog gates,
  course_content). No vacuous pass: an empty `_contract_block`, missing
  `contracts.list`, or no `required` `.sh` rows all set `_missing_suite=yes`
  (fail closed). Case count delta is +1 (193 -> 194 `CASES_RUN` increments),
  consistent with 344 -> 345.
- Suite wiring: `contracts.list` format (`required|path|M|note`) parsed with
  `-F'|' $1=="required" && $2 ~ /\.sh$/`; all three `run_tests.sh` are
  committed `+x`; `tools/course_content_lab/run_tests.sh` runs
  `python3 -I -B validate_source.py`, which is stdlib-only and resolves
  `ROOT` from `__file__` (cwd-independent), and fails closed on nonclosed
  geometry, invalid surface, and undetected controls.
- Lab helper `_strip_and_validate`: the repeat in `_validate_contracts` now
  calls `_strip_and_validate(repeat_table)` (independently regenerated via
  `_table(document, true)`), re-baking the strip and re-validating, and checks
  both `strip_digest == _sha(repeat_strip["bake"].summary())` and the
  validation digest. Constants (`OPTION_CAR_ENVELOPE_M`, `DEFAULT_*`,
  `OPTION_REQUIRED_RUNOFF_AFTER_FINISH_M`, `CONTRACT_IDS`, `gate_in_grid`)
  all exist in the referenced sources. Not weakened; the check is stronger.
- Rebase: `src/` differs between base and source in only the five intended
  files (main_menu, course_catalog, car_catalog, flow_scene, race_world);
  `grip_drift_full` is 3600 s in both base and source; no leftover "eight/five
  required suites" wording in the self-test or README.

VERDICT: PASS
