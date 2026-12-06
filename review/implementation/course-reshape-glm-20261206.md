# Independent review: course reshape (J33/J34) on b6de139

Reviewed `work/agents/course-reshape/fix.diff` as applied in
`work/agents/course-integrate/source/` against pristine d85e97e. Read-only; no
files outside this report were touched. Constraint note: this sandbox denied
every `python3` invocation, so I could not re-run the generator's `--check`;
that item was verified statically (below) plus the worker's own
`logs/final/generator_check.log`.

## Verdict

**No important findings.** The change is internally consistent, the re-measured
data binds to the new course bytes, and each rewritten check still detects what
it is supposed to detect. Findings below are minor or owner-notes.

## 1. Loosened / rewritten checks — none vacuous

- `end_exclusive` (`tools/course_drift_zones_lab/validate_five_courses.gd:48`)
  now asserts `lookup(zone.end_s) != zone` instead of `== null`. This admits an
  adjacent zone at the end station, which is real here: Stormpeak
  `storm_left` (14) and `storm_sweeper` (15) are adjacent sections. It cannot
  pass while hiding overlap: `CourseDriftZones.resolve` refuses any
  `start_s < prior.end_s and end_s > prior.start_s` pair
  (`src/course/course_drift_zones.gd:196-199`, code `OVERLAPPING_ZONES`), so the
  only non-self result at `end_s` is null or the adjacent zone.
- Wrap checks (`validate_five_courses.gd:51-56`) probe the zone midpoint
  instead of `start_s ± length`. Weaker than boundary probing in principle, but
  `lookup` wraps every station through the same `fposmod` path
  (`course_drift_zones.gd:180-190`), and the stated ulp rationale for the
  boundary artifact is plausible. Minor, accepted.
- The Stormpeak `> 64 route gates` check in
  `tools/time_attack_race_lab/validate_time_attack_race.gd:50-53` was replaced
  by `route_size == world.simulation.progress.gates.size()` on **every**
  course — strictly broader than the old single-course check, and equality
  catches truncation. The long-route capability is still exercised
  synthetically: `tools/time_attack_lab/validate_time_attack_session.gd:63-77`
  opens a 65-gate route and requires every gate. Coverage kept.
- `tools/time_attack_race_lab/validate_time_attack_medals.gd:21-23` checks each
  entry's measurement source against expected literals; not vacuous.
- `tools/course_rhythm_lab/expectations.json`: flipping the four courses to
  `pass` with empty `required_findings` is legitimate — the courses changed.
  Detection capability is intact: the lab's own broken-fixture cases
  (`broken_fixture_straight_tagged_tight`, `..._esses`, `_grid_in_bend`) still
  run in `logs/final/rhythm_summary_1.json`, and `failure_probe.gd` moved to
  Metro and still exits on a detected failure
  (`logs/final/rhythm_probe.log`: `CHECKS_FAILED=1`, Metro fail).
- `tools/course_content_lab/README.md` span-count wording is a doc fix;
  `validate_source.py` never hardcoded 12 spans (checks `len(knots) >= 3` and
  sections == knots, `validate_source.py:50-53`).

## 2. `src/modes/time_attack_medal_catalog.gd` — correct

- `for_identity` matches entries on course_id + course_revision +
  `course_source_sha256` (`time_attack_medal_catalog.gd:41-43`) before reading
  a median, so a stale median cannot be served for a changed course: the sha
  binding breaks first and the caller gets `{}` (medals go `pending`, not
  wrong).
- The provenance allowlist (`PROVENANCE_BY_SOURCE`, lines 14-20) refuses
  unknown per-entry sources (lines 46-47) and prevents catalog JSON from
  inventing provenance text — provenance is now code-owned. Negative control
  confirmed in `logs/final/ta_medals_negative.log` (script error at validator
  line 24, as the evidence honestly describes; refusal itself works).
- Runtime caller passes the catalog's `file_sha256` of the loaded course
  (`src/presentation/race_world.gd:359, 1210`), so bindings track catalog
  state, not raw bytes. I verified all six `catalog.json` `file_sha256` values
  equal the actual file bytes (sha256sum), which closes that gap today.
- Minor: `validate_time_attack_medals.gd:19` feeds each entry's *own*
  `course_source_sha256` into `for_identity` — circular, so a self-consistent
  stale sha+median pair would pass the validator (the game side still fails
  safe). Comparing the entry sha to `catalog.json` would remove the gap.
- Minor: `source_archive_sha256` in `time_attack_medals.json` is read by
  neither the loader nor the validator; it is decorative.

## 3. Data consistency — verified

- Catalog revisions/hashes match bytes for all six courses (sha256sum vs
  `content/courses/catalog.json`).
- All 16 drift-zone `section_id`s and all scenery `section_id` /
  `race_layout.grid.section_id` references exist in the new course files;
  scenery `road_revision` fields are `0.2.0` (Metro/Riviera `0.1.0`); Emerald
  grid is on `15_start_return`, which the rhythm log shows as a 241 m
  straight with 0.0° heading change (`logs/rhythm_all.log`).
- All 48 reshaped Arcade Rush entries (12 per course) carry `course_sha256`
  equal to the new catalog hashes; Riviera/Metro entries keep the old hashes,
  which still match their byte-identical files. Per-entry provenance names the
  overlay archive; medal entries name `course-reshape-20261206` + archive sha.
- Riviera and Metro course files are byte-identical to pristine (sha256).
- No stale references remain anywhere to the removed Emerald section IDs
  (`09_cascade_approach`, `10_timber_bridge_entry`) or old drift turn IDs
  (`alpine.traverse`, `canyon.ridge_accelerator`, `stormpeak.tunnel_crest`,
  etc.), outside `docs/evidence/*` history and `work/`.

## 4. Generator determinism and `--check`

- `tools/course_reshape_lab/` is pure stdlib math: no RNG, no clock, no locale,
  no environment reads; output is `json.dumps(indent=2)` of solved floats.
  Closure is asserted with explicit residuals (`course_layout.py:156-172`),
  so under-solving fails loudly rather than silently shifting geometry.
- `--check` regenerates in memory and compares the exact committed text
  (`generate_reshaped_courses.py:312-315`) — a real check, not a digest of
  itself. Committed knot counts (23/23/27/15) match the courses' segment
  counts. Caveat: I could not execute it here (python denied in this review
  sandbox) and `logs/final/generator_check.log` records the per-course records
  but neither the command line nor the exit code. Worth having the owner run
  `python3 -I tools/course_reshape_lab/generate_reshaped_courses.py --check`
  once before merge. Minor.

## 5. Evidence vs logs — spot-checks all matched

- Rhythm: two runs, summary + report byte-identical
  (`logs/final/rhythm_summary_{1,2}.json`, `rhythm_report_{1,2}.txt` share
  sha256; raw logs differ only in noise, and the evidence claims only
  summary/report identity). Before-state: 13 fail / 2 pass verdicts in
  `logs/before/rhythm_summary.json`, matching the "only Riviera passed" table.
- Content labs: 2192/2220/2166, pair 1955/2066 ×2, drift five 348,
  Riviera 49, all-race-worlds 54, all with 0 failures — all found in the
  named logs. Course selection 272 checks / 1 failure, `missing_selection`,
  identical in `course_selection_baseline.log`.
- Scenery resolver gates 41/42/41/37 match `logs/scenery_resolve.log`;
  Stormpeak landmark lab 26 checks 0 failed; `ta_medals.log` ends
  `TIME_ATTACK_MEDAL_RESULT {"failures":[]}`.
- Measurement: 78 jobs, all `rc=0`, 6 `REFERENCE_LAP_VALIDATION_OK` +
  72 `ARCADE_RUSH_CALIBRATION_OK` in `measure/measure_all.out`;
  Alpine median 133998331 present with 12 clean attempts; Riviera 115723963
  and Metro 118594777 reproduced in `measure/ta/...`, matching the committed
  untouched entries. Race-start after-ticks 6280/6498/5643/6353 all present.

## 6. Design conformance — owner notes (not demands)

- Stormpeak is 3961.5 m vs GAME_DESIGN's provisional ~4.3 km
  (`docs/GAME_DESIGN.md:138`); Alpine/Canyon/Emerald now match their
  provisional lengths, and Alpine actually moved *toward* design (4407 →
  3924 m). Evidence discloses the Stormpeak gap.
- "Hardest" is not demonstrated by lap data: the stock Comet reference lap is
  slowest on Alpine (134.0 s) vs Stormpeak (128.4 s). Evidence discloses this;
  the difficulty claim rests on turn/alternation counts only.
- All reference laps exceed the design authoring bands (e.g. Alpine 134.0 s
  vs 85–100 s), as they already did at 0.1.0 — pre-existing, disclosed.
- No visual review of the reshaped roads/scenery exists (disclosed in the
  evidence; the `ObjectDB` leak warnings in landmark logs are exit-time
  noise, not check failures).

## Minor summary

1. `validate_time_attack_medals.gd` trusts the medal entry's own sha
   (circular); compare against `catalog.json`/file bytes to fully close it.
2. `source_archive_sha256` in medals JSON is unverified decoration.
3. Wrap checks probe midpoints only (justified; slightly weaker).
4. `generator_check.log` lacks the command line / exit code; re-run `--check`
   once before merge.
