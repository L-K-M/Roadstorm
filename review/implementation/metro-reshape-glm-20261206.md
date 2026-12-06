# Independent review: Metro Sunset 0.2.0 reshape (work/agents/metro-reshape/fix.diff)

Base 85a65be, applied on c2207bd in work/agents/metro-integrate/source/ (snapshot verified:
c2207bd touches only export_presets.cfg; the coordinator's project.godot rename ignored as
instructed). The environment blocks Python/Godot execution, so I re-derived the checks in a
sandbox against the same files instead of running the labs. Nothing was modified except this
report.

## Verified

1. Geometry and loop validity (content/courses/metro_sunset.json). I re-implemented the pair
   lab's dense screen (tools/course_pair_content_lab/validate_source.py:78-128) and the
   generator's layout math (tools/course_reshape_lab/course_layout.py:89-268) in a sandbox:
   - closed=true, 19 knots / 19 sections, 1:1 spans, unique IDs 01..19, exact loop closure,
     zero tangent kink at every knot (G1), no self-intersections in plan (min nonlocal
     separation 38.0 m, gate 12 m), length 3817.85 m inside the 3700-3900 m band
     (tools/course_pair_content_lab/courses.json:5), max dense grade 0.060 (gate 0.12),
     min dense radius 39.68 m (gate 28 m), widths 11-20 m, banks -1.57..+1.83 deg,
     seam width/bank/surface match.
   - Every committed knot (anchors, both handles, widths, banks) reproduces to the digit from
     the METRO definition in tools/course_reshape_lab/generate_reshaped_courses.py:291-352,
     including the free grade (+0.015918), the solved bridge_return sweep (100 deg), the
     skyline_return (121.75 m) and finish_return (152.07 m) lengths, and the auto-bank rule
     (course_layout.py:78-82; the free-sweep bank stays 0 because _resolved_sweeps at
     course_layout.py:105-110 only overrides a non-zero authored bank). --check must pass.
2. Tags vs geometry, no gaming. Per-span signed turns and windowed radii match the evidence
   table exactly (03 R90/R278, 04 R90/R297, 06 L50/R70, 07 R90/R39.7, 08 L60/R60,
   09 R40/R85, 11 R70/R149, 14 R100/R128, 15 L40/R200, 16 R120/R59, 18 L90/R69). Every
   plan tag verifies under the contract's own thresholds
   (src/course/course_rhythm_contract.gd:172-205): tight 07 (<=47.5), medium 06/09/16/18
   (<=92.5), sweepers 03/04/11/14/15 (<=400, turn >=30), acceleration straight on 02
   (280 m, plus the 460 m straight run into it), sequences docks 06-09 and return 16-18
   (>=2 corners, alternating, verified geometrically). Added profile/descriptive tags all
   check out: width_transition 05/06/08 (3/4/3 m), squeeze 07 (<=12 m), sustained_descent 05
   (12 m, 4%), sustained_climb 10 (22 m, 5%), crest 11 (+6% to -4%, vertical radius ~1830 m
   <= 2000), speed_straight/downtags all on real straights/descents. Dropping "compression"
   from 11 is correct (the curve is convex there). No false plan tags exist, so the pass is
   not tag-gamed; the contract itself fails unsupported plan tags
   (course_rhythm_contract.gd:14-19).
3. Hashes, medals, Rush, provenance. Recomputed SHA-256 of content/courses/metro_sunset.json
   = c6d8de2f...9b3, matching catalog.json:44-45, the medals entry
   (content/progression/time_attack_medals.json, Metro line) and all 12 Metro entries in
   content/progression/arcade_rush_references.json. The old hash ccf66ee... and old median
   118594777 survive only in dated historical evidence docs. Rush diff: exactly the 12 Metro
   entries changed (verified programmatically; the 60 others are byte-identical to base, as
   are all five other courses, their drift zones and scenery recipes). The committed Metro
   Rush sectors match the raw measured candidate byte-for-byte
   (work/agents/metro-reshape/measure/rush_candidate_full.json), and the medal median
   119790632 matches five identical clean laps in
   measure/ta/course.metro_sunset/car.balanced_starter/measurements.json. Revision strings:
   12 metro-reshape-20261206, 48 course-reshape-20261206, 12 dac6ba1 (Riviera, untouched);
   catalog-level source_revision/archive hash unchanged, as the evidence states.
   src/modes/time_attack_medal_catalog.gd:16-22 allowlists the new source with code-owned
   provenance naming 85a65be; source-sha.txt agrees (3b50dd61...).
4. Lab changes. Rhythm expectations now pin Metro to verdict "pass" with zero required
   findings; a regression to fail breaks the verdict equality check
   (tools/course_rhythm_lab/course_rhythm_checks.gd:349-351), so removing the three
   old-failure assertions is not a weakened check. The failure probe still cannot pass
   silently: exit 3 requires exactly one failure, committed Metro passing, and the mutated
   copy failing (tools/course_rhythm_lab/failure_probe.gd:47-49). The scenery lab's empty
   expected-warning list is compensated by a control that injects a decision point on the
   expressway straight and requires exactly one decision_geometry_weak warning naming that
   section (tools/course_scenery_source_lab/validate_course_scenery_source_lab.gd:147-176) -
   the warning path stays able to fail. The drift-zones lab checks each zone's turn_sign
   against the measured heading delta at two spacings; the re-keyed zones (03/08/11/14)
   match the geometry. The medal validator now pins source and provenance prefix per course,
   which is stronger than the previous binary reshaped/not test. run_validation.py's input
   list no longer names the deleted generator.
5. Generator deletion. tools/course_pair_content_lab/generate_sources.py wrote only the
   superseded Metro 0.1.0 (Emerald moved out in ca98b6a). No reference remains in tools/,
   tests/, fixtures/, schemas/, src/ or tools/ci; the pair lab still validates both Emerald
   and Metro (courses.json). Only loss: the 0.1.0 Metro bytes are regenerable from git
   history only - the same pattern the repo already accepted for Emerald 0.1.0.

## Findings

Important: none found.

Minor:

- docs/evidence/metro-reshape-20261206.md:31-36 - the summary row "Turns L/R 4/6" and
  "1/5/4" count whole-lap turn runs (the contiguous right arcs 03+04 form one 180 deg
  turn), while the per-section table lists 7 right-turn sections. Both are defensible and
  internally consistent (alternations 8 reproduce with the circular wrap), but the text
  never says same-direction arcs are merged; a reader cross-checking the two tables sees a
  contradiction. Suggest one clarifying sentence.
- docs/evidence/metro-reshape-20261206.md:104 - "Width transitions ... 3" counts
  tagged-and-verified sections only (05/06/08); 18_start_approach also changes width by
  exactly 2.0 m but is untagged. Matches the contract's counting, but "verified tagged
  instances" would be clearer than "width transitions".
- The 119.8 s Metro reference is outside GAME_DESIGN's 80-100 s authoring band
  (docs/GAME_DESIGN.md:140); disclosed in the evidence (line 320) and pre-existing at
  0.1.0 (118.6 s). Not introduced by this change.
- source_archive_sha256 3b50dd61... cannot be recomputed from the final tree because the
  measurement archive predates the medal/Rush/evidence edits; the evidence says so (line
  322). Internal consistency is verified (source-sha.txt, medals entry, 12 Rush provenance
  strings, loader text). Note the medal validator checks source_revision and provenance
  prefix but not the recorded archive hash - a pre-existing gap, not a weakening here.
- No visual review exists; the scenery recipe stays status "stub" with provisional placements
  and says so in its notes. Disclosed (evidence line 315).
- Pre-existing, disclosed: race_start_lab's unique-AI-finish-tick assertion is stricter than
  production tie ranking; the Metro tie's disappearance is a side effect; listed as open.

## Verdict

No important issues remain. The geometry, hashes, re-measurements, provenance and lab
changes are internally consistent, reproduce from the committed generator, and no changed
check became unable to fail; the remaining caveats (no visual review, lap above the design
band, uncommitted-overlay provenance) are accurately disclosed in the evidence. Approve for
integration; the evidence may be strengthened with the two clarifying sentences above.
