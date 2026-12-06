# Metro Sunset reshape review

Read-only review of `work/agents/metro-reshape/fix.diff` as applied in
`work/agents/metro-integrate/source/`. References are relative to that tree.
No Godot, builds, exports, network, agents, or HOME changes were used. The
coordinator's `project.godot` isolation change was ignored.

## Important findings
None.

## Minor findings
1. **Archive provenance is recorded but not enforced.** The Metro medal and Rush
   entries name archive SHA-256 `3b50dd61c470ebddabd0b533395049be879d4e85fab394217ad25fc1aebd8e78`
   (`content/progression/time_attack_medals.json:11`,
   `content/progression/arcade_rush_references.json:1288`), but
   `src/modes/time_attack_medal_catalog.gd:48-59` does not validate
   `source_archive_sha256`, and `src/modes/arcade_rush_references.gd:22-25`
   validates course/car/engine/drift bindings rather than archive provenance.
   Current strings agree with every measurement record, so this is hardening,
   not a timing defect.

2. **Rush catalog-level provenance remains legacy mixed-catalog metadata.**
   `content/progression/arcade_rush_references.json:2525-2526` still names
   `dac6ba1...` / `52cc31...`, while 60 entries use the earlier reshape source
   and 12 use Metro. Per-entry hashes are correct, and
   `docs/evidence/metro-reshape-20261206.md:185-187` discloses the unchanged
   top-level fields, but they no longer describe the whole catalog.

## Geometry and content contract

- `tools/course_reshape_lab/generate_reshaped_courses.py:295-350` defines a
  primitive-based clockwise loop. The independent pair gate passed with 19
  knots/sections, 3817.847 m length, 39.682 m minimum dense radius, 5.983%
  maximum dense grade, 38.022 m minimum nonlocal separation, 11-20 m widths,
  and -1.571 to +1.833 degree banks
  (`tools/course_pair_content_lab/validate_source.py:154-240`).
- The 19 section IDs are unique and unchanged. All drift-zone references exist
  and their signs match the authored turns
  (`content/courses/drift_zones/metro_sunset.json:5-33`). All 13 scenery section
  references resolve; recipe, road and drift revisions are `0.2.0`
  (`content/courses/scenery/metro_sunset.json:4-8,36-61,224-235`).
- Rhythm compliance is geometric, not tag gaming. The report verifies five broad
  sweepers, both turning sequences, the 280 m acceleration straight, three width
  transitions, two sustained climbs/descents, the interchange crest, and the
  straight grid zone, with zero failures and advisories
  (`docs/evidence/metro-reshape-20261206.md:95-108`). The sequence tag on straight
  `17_skyline_return` is valid under the maximal-run contract because the run
  contains alternating right `16_crane_return` and left `18_start_approach`
  corners (`tools/course_rhythm_lab/README.md:89-101`).
- The four drift zones cover real signed turns. The new crane-return decision
  point is on its right medium corner; docks-right covers the only tight corner
  (`content/courses/scenery/metro_sunset.json:38-61`).

## Hashes, revisions and measurements
- Raw-byte SHA-256 matches all six course catalog and medal entries. Metro is
  revision `0.2.0` with source SHA-256
  `c6d8de2f16613677e8f29fe3e522ce7e66a59be7aa69d1019ecac7933dcad9b3`
  (`content/courses/catalog.json:41-45`,
  `content/progression/time_attack_medals.json:11`).
- All 72 Rush entries bind to the correct raw course and car recipe hashes. The
  12 Metro entries use the new course hash, revision
  `roadstorm.rush.development.metro-reshape-20261206`, and Metro provenance
  (`content/progression/arcade_rush_references.json:1263-1682`).
- Metro's medal median `119790632` equals its five clean flying laps. All Rush
  sector arrays and Rookie/Expert margins match retained measurement logs. The
  78 jobs contain 708 attempts plus 84 warm-ups, all 792 clean with zero
  recoveries, off-corridor ticks, wrong-way ticks or numerical errors.
- Riviera, Alpine, Emerald, Canyon and Stormpeak course files are byte-identical
  to base `85a65be`; only Metro and the two progression files differ.

## Regeneration and check strength

- Deleted `tools/course_pair_content_lab/generate_sources.py` wrote only Metro
  after the Emerald reshape. The replacement writes all five reshaped courses.
  `python3 -I -B tools/course_reshape_lab/generate_reshaped_courses.py --check`
  and `python3 -I -B tools/course_pair_content_lab/validate_source.py` passed.
- No executable or CI input still references the deleted generator. The pair
  runner omits it (`tools/course_pair_content_lab/run_validation.py:170-176`),
  while the cohort still contains Emerald and Metro
  (`tools/course_pair_content_lab/courses.json:4-6`). Historical evidence
  references are not regeneration inputs.
- The rhythm update removes exactly three checks, matching Metro's three
  obsolete failure findings: 228 becomes 225 with no other case count changed.
  The new probe still requires committed Metro to pass, the false-tight-tag copy
  to fail, exactly one deliberate assertion failure, and exit 3
  (`tools/course_rhythm_lab/failure_probe.gd:20-50`).
- The scenery expectation is empty because docks-right now turns about 86
  degrees. The replacement control adds a decision point to the expressway
  straight and requires exactly one `decision_geometry_weak` warning naming it
  (`tools/course_scenery_source_lab/validate_course_scenery_source_lab.gd:154-176`).
- The targeted-turn lab now selects real drift zone `metro.bridge_return` at
  station 2965 m (`tools/riviera_style_lab/validate_targeted_turns.gd:18`). The
  medal validator pins Metro's median/source and uses the course catalog hash
  (`tools/time_attack_race_lab/validate_time_attack_medals.gd:7-34`).

## Evidence accuracy and limits

- The evidence explicitly states that no rendered capture or human visual review
  exists (`docs/evidence/metro-reshape-20261206.md:3-7,313-317`) and that the
  119.8 s Comet reference exceeds the 80-100 s aim in `docs/GAME_DESIGN.md:140`
  (`docs/evidence/metro-reshape-20261206.md:320-321`). It does not overstate either.
- The archive tar is not retained under `work/agents/metro-reshape`, so its hash
  could not be recomputed from archive bytes. This is a verification limit, not
  a demonstrated stale hash: `source-sha.txt`, all 792 attempt/warm-up records,
  the medal entry and all Metro Rush provenance agree on `3b50dd61...`, and the
  evidence discloses the uncommitted overlay provenance
  (`docs/evidence/metro-reshape-20261206.md:153-164`).

VERDICT: No important findings remain; the change is internally consistent, the regenerated data matches the new course bytes, and the rewritten checks remain effective.
